#!/bin/bash
# Kernel/system benchmark suite.
#
# Isolation strategy:
#  * Desktop idle is measured with all normal windows minimized, so the
#    continuously repainting agent TUI cannot bias compositor CPU.
#  * Heavy CPU/disk/memory tests run on a spare VT, where the Cinnamon
#    compositor performs no rendering at all (verified: 0% CPU).
#  * glxgears runs on the visible desktop with all other windows minimized.
#
# Run as the desktop user.  If SUDO_ASKPASS is set, the spare-VT switch is
# used; otherwise heavy tests run with the desktop visible but quiescent.
set -u
LABEL="${1:-unlabeled}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/$LABEL"
WORK="/var/tmp/kbench"
mkdir -p "$OUT" "$WORK"
export DISPLAY=:0

have_eval=0
if command -v gdbus >/dev/null 2>&1; then
    have_eval=1
fi
ev() { gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon \
        --method org.Cinnamon.Eval "$1" >/dev/null 2>&1; }

# Remember which windows we minimized so user-minimized windows stay that way.
WMIN='global.get_window_actors().forEach(a => { let w=a.meta_window; if (w.get_wm_class() != "Cinnamon" && (w.get_window_type() == 0 || w.get_window_type() == 3) && !w.minimized) { w.__bench_min = true; w.minimize(); } });'
WREST='global.get_window_actors().forEach(a => { let w=a.meta_window; if (w.__bench_min) { w.__bench_min = false; w.unminimize(); } });'

ORIG_VT=""; ALT_VT=""
if [ -n "${SUDO_ASKPASS:-}" ] && command -v chvt >/dev/null 2>&1; then
    ORIG_VT=$(sudo -A fgconsole 2>/dev/null) || ORIG_VT=""
    if [ -n "$ORIG_VT" ]; then
        [ "$ORIG_VT" = "2" ] && ALT_VT=3 || ALT_VT=2
    fi
fi

ORIG_WS=""
if [ "$have_eval" = 1 ]; then
    ORIG_WS=$(gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon \
        --method org.Cinnamon.Eval 'global.workspace_manager.get_active_workspace_index()' 2>/dev/null \
        | grep -oE "'[0-9]+'" | tr -d "'")
fi
[ -n "$ORIG_WS" ] || ORIG_WS=0

cleanup() {
    [ -n "$ORIG_VT" ] && sudo -A chvt "$ORIG_VT" 2>/dev/null
    if [ "$have_eval" = 1 ]; then
        ev "$WREST"
        gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon \
            --method org.Cinnamon.Eval "global.workspace_manager.get_workspace_by_index($ORIG_WS).activate(global.get_current_time())" >/dev/null 2>&1
    fi
}
trap cleanup EXIT INT TERM

echo "=== state ===" > "$OUT/system.txt"
{
    date
    uname -a
    echo
    systemd-analyze 2>/dev/null
    echo
    echo "workqueue hogged warnings: $(journalctl -b -k --no-pager 2>/dev/null | grep -c 'hogged CPU')"
    echo
    cat /proc/cmdline
    echo
    free -h
    swapon --show
    echo
    for f in swappiness vfs_cache_pressure min_free_kbytes watermark_scale_factor \
             dirty_ratio dirty_background_ratio dirty_expire_centisecs \
             dirty_writeback_centisecs; do
        printf 'vm.%-30s %s\n' "$f" "$(cat /proc/sys/vm/$f)"
    done
    cat /sys/kernel/mm/transparent_hugepage/enabled
    cat /sys/kernel/mm/transparent_hugepage/defrag
    cat /proc/pressure/memory
    echo
    echo "scheduler: $(cat /sys/block/sda/queue/scheduler)"
    echo "read_ahead_kb: $(cat /sys/block/sda/queue/read_ahead_kb)"
    echo "nr_requests: $(cat /sys/block/sda/queue/nr_requests)"
    echo "sched_autogroup_enabled: $(cat /proc/sys/kernel/sched_autogroup_enabled)"
    findmnt -no SOURCE,FSTYPE,OPTIONS /
    echo
    cat /sys/module/workqueue/parameters/cpu_intensive_thresh_us
    cat /sys/module/workqueue/parameters/cpu_intensive_warning_thresh
    cat /sys/module/workqueue/parameters/power_efficient
    for f in /sys/module/zswap/parameters/*; do printf '%s=%s\n' "$(basename "$f")" "$(cat "$f")"; done
    echo
    lsmod
} >> "$OUT/system.txt" 2>&1

# --- window inventory ----------------------------------------------------------
if [ "$have_eval" = 1 ]; then
    gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon \
        --method org.Cinnamon.Eval 'JSON.stringify(global.get_window_actors().map(a => { let w=a.meta_window; return {title:w.get_title(), cls:w.get_wm_class(), ws:(w.get_workspace()?w.get_workspace().index():-1), sticky:(w.is_on_all_workspaces?w.is_on_all_workspaces():false), min:w.minimized, type:w.get_window_type()}; }))' \
        > "$OUT/windows.txt" 2>&1
    # Hide every normal window, including the agent TUI.
    ev "$WMIN"
    sleep 4
    # Refuse to record an idle number if the desktop is still painting: the
    # TUI through llvmpipe can hold Cinnamon near 200%, which would also skew
    # the CPU and graphics results that follow.
    CIN=$(pgrep -x cinnamon | head -1)
    HZ_SEC=$(getconf CLK_TCK)
    a=$(awk '{print $14+$15}' "/proc/$CIN/stat" 2>/dev/null || echo 0)
    sleep 2
    b=$(awk '{print $14+$15}' "/proc/$CIN/stat" 2>/dev/null || echo 0)
    PRE=$(( (b-a) * 100 / HZ_SEC / 2 ))
    if [ "$PRE" -gt 30 ]; then
        echo "ERROR: Cinnamon still at ${PRE}% after minimizing; desktop is busy. Aborting." >&2
        exit 2
    fi
    echo "pre-idle cinnamon ${PRE}% (windows minimized)"
fi

# --- desktop idle (compositor active, no client damage) -----------------------
HZ_SEC=$(getconf CLK_TCK)
cpu_delta() {
    local p=$1 s=$2 a b
    a=$(awk '{print $14+$15}' "/proc/$p/stat" 2>/dev/null) || { echo 0; return; }
    sleep "$s"
    b=$(awk '{print $14+$15}' "/proc/$p/stat" 2>/dev/null) || { echo 0; return; }
    echo $(( (b - a) * 100 / HZ_SEC / s ))
}
CIN=$(pgrep -x cinnamon | head -1)
read -r _ u n s i w irq sirq st _ < /proc/stat
T1=$((u+n+s+i+w+irq+sirq+st)); I1=$((i+w))
CIN_BEFORE=$(awk '{print $14+$15}' "/proc/$CIN/stat" 2>/dev/null || echo 0)
sleep 10
read -r _ u n s i w irq sirq st _ < /proc/stat
T2=$((u+n+s+i+w+irq+sirq+st)); I2=$((i+w))
CIN_AFTER=$(awk '{print $14+$15}' "/proc/$CIN/stat" 2>/dev/null || echo 0)
SYS_BUSY=$(( (T2-T1 - (I2-I1)) * 100 / (T2-T1) ))
CIN_PCT=$(( (CIN_AFTER-CIN_BEFORE) * 100 / HZ_SEC / 10 ))
{
    echo "idle_system_busy_percent=$SYS_BUSY"
    echo "idle_cinnamon_process_percent=$CIN_PCT"
    echo "windows_minimized_for_idle=$([ "$have_eval" = 1 ] && echo yes || echo no)"
} > "$OUT/idle.txt"

# --- graphics on the visible desktop, other windows minimized -----------------
timeout 16 glxgears -info > "$OUT/glxgears.txt" 2>&1
glxinfo -B > "$OUT/glxinfo.txt" 2>&1

# --- heavy tests: hide the desktop on a spare VT ------------------------------
if [ -n "$ORIG_VT" ]; then
    sudo -A chvt "$ALT_VT" 2>/dev/null && echo "heavy tests on VT$ALT_VT (desktop VT$ORIG_VT)"
    sleep 1
else
    echo "WARNING: no SUDO_ASKPASS/chvt; desktop remains visible (compositor quiescent)"
fi

sync
sleep 2
FILE="$WORK/fio.dat"
SEQ="$WORK/seqwrite.dat"
[ -f "$FILE" ] || fio --name=prep --filename="$FILE" --size=1G --bs=1M --rw=write \
    --ioengine=libaio --iodepth=8 --direct=1 --output-format=json --output="$OUT/fio_prep.json" >/dev/null 2>&1

for n in 1 2; do
    fio --name=seqread$n --filename="$FILE" --size=1G --bs=1M --rw=read \
        --ioengine=libaio --iodepth=8 --direct=1 --randrepeat=1 \
        --output-format=json --output="$OUT/fio_seqread$n.json" >/dev/null 2>&1
done
for n in 1 2 3; do
    fio --name=randread$n --filename="$FILE" --size=512M --bs=4k --rw=randread \
        --ioengine=libaio --iodepth=32 --direct=1 --randrepeat=1 --ramp_time=3 \
        --runtime=15 --time_based \
        --output-format=json --output="$OUT/fio_randread$n.json" >/dev/null 2>&1
done
for n in 1 2 3; do
    fio --name=randwrite$n --filename="$FILE" --size=512M --bs=4k --rw=randwrite \
        --ioengine=libaio --iodepth=32 --direct=1 --randrepeat=1 --ramp_time=3 \
        --runtime=15 --time_based \
        --output-format=json --output="$OUT/fio_randwrite$n.json" >/dev/null 2>&1
done
for n in 1 2; do
    fio --name=seqwrite$n --filename="$SEQ" --size=512M --bs=1M --rw=write \
        --ioengine=libaio --iodepth=8 --direct=1 \
        --output-format=json --output="$OUT/fio_seqwrite$n.json" >/dev/null 2>&1
done
for n in 1 2 3; do
    ioping -c 20 -s 4k -D "$WORK" > "$OUT/ioping$n.txt" 2>&1
done

# --- CPU ----------------------------------------------------------------------
: > "$OUT/hackbench.txt"
for n in 1 2 3 4 5; do
    hackbench -s 100 -l 1000 -g 10 2>/dev/null | grep -oE 'Time: [0-9.]+' | awk '{print $2}' >> "$OUT/hackbench.txt"
done
stress-ng --cpu 4 --cpu-method matrixprod --timeout 20s --metrics \
    > "$OUT/stress_cpu.txt" 2>&1
for n in 1 2 3; do
    cyclictest -q -m -p 80 -t 1 -i 200 -l 50000 > "$OUT/cyclictest_idle$n.txt" 2>&1
done
stress-ng --cpu 4 --timeout 40s --quiet >/dev/null 2>&1 &
SLOAD=$!
sleep 3
for n in 1 2 3; do
    cyclictest -q -m -p 80 -t 1 -i 200 -l 50000 > "$OUT/cyclictest_load$n.txt" 2>&1
done
wait "$SLOAD" 2>/dev/null

# --- memory -------------------------------------------------------------------
stress-ng --vm 2 --vm-bytes 1G --timeout 20s --metrics \
    > "$OUT/stress_vm.txt" 2>&1
grep -E '^(pswpin|pswpout)' /proc/vmstat > "$OUT/swap_before.txt"
stress-ng --vm 2 --vm-bytes 3G --timeout 25s --metrics --oomable \
    > "$OUT/stress_vm_pressure.txt" 2>&1
grep -E '^(pswpin|pswpout)' /proc/vmstat > "$OUT/swap_after.txt"

# --- summaries ----------------------------------------------------------------
median() { sort -n | awk '{a[NR]=$1} END{if (NR) print a[int((NR+1)/2)]}'; }
fio_med() { # prefix field
    local p=$1 field=$2 file
    for file in "$OUT"/fio_${p}*.json; do
        jq -r ".jobs[0].${field} // 0" "$file" 2>/dev/null
    done | median
}
cyc_med() { # idle|load stat
    local p=$1 stat=$2 file
    for file in "$OUT"/cyclictest_${p}[123].txt; do
        grep -oE "${stat}:[[:space:]]+[0-9]+" "$file" | awk '{print $2}'
    done | median
}
{
    echo "label=$LABEL"
    cat "$OUT/idle.txt"
    echo "hackbench_median=$(sort -n "$OUT/hackbench.txt" | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')"
    echo "cyclictest_idle_avg_us=$(cyc_med idle Avg)"
    echo "cyclictest_idle_max_us=$(cyc_med idle Max)"
    echo "cyclictest_load_avg_us=$(cyc_med load Avg)"
    echo "cyclictest_load_max_us=$(cyc_med load Max)"
    echo "stress_cpu_bogo_ops=$(awk '$2=="metrc:" && $4=="cpu"{print $5}' "$OUT/stress_cpu.txt")"
    echo "stress_cpu_bogo_ops_s=$(awk '$2=="metrc:" && $4=="cpu"{print $9}' "$OUT/stress_cpu.txt")"
    echo "stress_vm_bogo_ops=$(awk '$2=="metrc:" && $4=="vm"{print $5}' "$OUT/stress_vm.txt")"
    echo "stress_vm_bogo_ops_s=$(awk '$2=="metrc:" && $4=="vm"{print $9}' "$OUT/stress_vm.txt")"
    echo "stress_vm_pressure_bogo_ops=$(awk '$2=="metrc:" && $4=="vm"{print $5}' "$OUT/stress_vm_pressure.txt")"
    echo "stress_vm_pressure_bogo_ops_s=$(awk '$2=="metrc:" && $4=="vm"{print $9}' "$OUT/stress_vm_pressure.txt")"
    echo "swapin_pages=$(awk 'NR==FNR{b[$1]=$2;next} $1=="pswpin"{print $2-b[$1]}' "$OUT/swap_before.txt" "$OUT/swap_after.txt")"
    echo "swapout_pages=$(awk 'NR==FNR{b[$1]=$2;next} $1=="pswpout"{print $2-b[$1]}' "$OUT/swap_before.txt" "$OUT/swap_after.txt")"
    for j in seqread randread randwrite seqwrite; do
        echo "fio_${j}_read_iops=$(fio_med "$j" read.iops)"
        echo "fio_${j}_read_bw_kib=$(fio_med "$j" read.bw)"
        echo "fio_${j}_write_iops=$(fio_med "$j" write.iops)"
        echo "fio_${j}_write_bw_kib=$(fio_med "$j" write.bw)"
    done
    echo "ioping_avg_us=$(for f in "$OUT"/ioping[123].txt; do
        grep 'min/avg' "$f" | awk -F'= ' '{print $2}' | awk -F' / ' '{print $2}' | awk '{print $1}'
    done | median)"
    echo "glxgears_fps=$(grep -oE '= [0-9.]+ FPS' "$OUT/glxgears.txt" | tail -1 | awk '{print $2}')"
    echo "boot_kernel_s=$(systemd-analyze 2>/dev/null | grep -oE '[0-9.]+s \(kernel\)' | awk '{print $1}' | tr -d s)"
    echo "boot_userspace_s=$(systemd-analyze 2>/dev/null | grep -oE '[0-9.]+s \(userspace\)' | awk '{print $1}' | tr -d s)"
    echo "workqueue_hogged=$(journalctl -b -k --no-pager 2>/dev/null | grep -c 'hogged CPU')"
} > "$OUT/summary.txt"
cat "$OUT/summary.txt"
