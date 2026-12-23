#!/bin/bash
# ZRAM swap vs zswap+swapfile A/B.  Run as root on the desktop VT; switches to
# a spare VT for the measurements and restores the original configuration.
#
# A: /swapfile with zswap (lz4) in front        (current 7.4.0~rc6-4 setup)
# B: zram0 (lz4, disksize 2G) as the only swap, zswap disabled
#
# Both configurations get the same 3 GiB-per-worker stress-ng run twice and a
# latency run under the same pressure, so throughput, disk swap traffic and
# scheduling latency can be compared directly.
set -u
LABEL="${1:?usage: zram-test.sh label}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/$LABEL"
Z=/sys/module/zswap/parameters
mkdir -p "$OUT"

command -v zramctl >/dev/null || { echo "zramctl missing (util-linux)"; exit 1; }
# util-linux 2.40 resets a zram device by hot-removing it, so start from a
# freshly loaded module with exactly one device.
rmmod zram 2>/dev/null || true
modprobe zram num_devices=1 || { echo "modprobe zram failed"; exit 1; }
[ -b /dev/zram0 ] || { echo "no /dev/zram0"; exit 1; }

ORIG=$(fgconsole)
[ "$ORIG" = "2" ] && ALT=3 || ALT=2
ORIG_SWAP=$(swapon --show=NAME --noheadings | tr '\n' ' ')
cleanup() {
    chvt "$ORIG" 2>/dev/null
    swapoff /dev/zram0 2>/dev/null
    zramctl --reset /dev/zram0 2>/dev/null
    rmmod zram 2>/dev/null || true
    echo lz4 > "$Z/compressor" 2>/dev/null
    echo 1 > "$Z/enabled" 2>/dev/null
    swapon /swapfile 2>/dev/null
    chown -R aditya:aditya "$OUT" 2>/dev/null
}
trap cleanup EXIT INT TERM

zstats() {
    [ -d /sys/kernel/debug/zswap ] && grep . /sys/kernel/debug/zswap/* \
        > "$OUT/$1.zswap.txt" 2>/dev/null
}
vmstat_pages() { grep -E '^(pswpin|pswpout)' /proc/vmstat; }

pressure() { # tag
    local tag=$1
    sync; sleep 1
    vmstat_pages > "$OUT/$tag.vmstat.before"
    stress-ng --vm 2 --vm-bytes 3G --timeout 20s --metrics --oomable \
        > "$OUT/$tag.stress.txt" 2>&1
    vmstat_pages > "$OUT/$tag.vmstat.after"
    zstats "$tag"
}

latency() { # tag
    local tag=$1 n
    stress-ng --vm 2 --vm-bytes 3G --timeout 36s --quiet >/dev/null 2>&1 &
    local spid=$!
    sleep 3
    for n in 1 2 3; do
        cyclictest -q -m -p 80 -t 1 -i 200 -l 50000 > "$OUT/cyc_${tag}$n.txt" 2>&1
    done
    wait "$spid" 2>/dev/null
}

setup_a() {
    swapoff /dev/zram0 2>/dev/null
    zramctl --reset /dev/zram0 2>/dev/null
    echo lz4 > "$Z/compressor"
    echo 1 > "$Z/enabled"
    swapon /swapfile 2>/dev/null
    swapon --show
}

setup_b() {
    swapoff /swapfile 2>/dev/null
    echo 0 > "$Z/enabled"
    rmmod zram 2>/dev/null || true
    modprobe zram num_devices=1
    zramctl --find --size 2G --algorithm lz4
    swapon /dev/zram0 --priority 100
    swapon --show
}

chvt "$ALT" 2>/dev/null
sleep 1
echo "zram experiment on VT$ALT (desktop VT$ORIG, original swap: $ORIG_SWAP)"

echo "=== A: zswap lz4 + /swapfile ==="
setup_a
pressure a1
pressure a2
latency a

echo "=== B: zram0 lz4 only ==="
setup_b
pressure b1
pressure b2
latency b

echo
echo "config  vm_bogo/s(median)  pswpout_pages  cyc_avg_us  cyc_max_us"
for c in a b; do
    v=$(for f in "$OUT"/${c}[12].stress.txt; do
        awk '$2=="metrc:" && $4=="vm"{print $9}' "$f"
    done | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')
    p=$(awk 'NR==FNR{b[$1]=$2;next} $1=="pswpout"{print $2-b[$1]}' \
        "$OUT/${c}1.vmstat.before" "$OUT/${c}1.vmstat.after")
    ca=$(for f in "$OUT"/cyc_${c}[123].txt; do
        grep -oE 'Avg:[[:space:]]+[0-9]+' "$f" | awk '{print $2}'
    done | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')
    cm=$(for f in "$OUT"/cyc_${c}[123].txt; do
        grep -oE 'Max:[[:space:]]+[0-9]+' "$f" | awk '{print $2}'
    done | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')
    printf '%-7s %-17s %-14s %-11s %s\n' "$c" "$v" "$p" "$ca" "$cm"
done
echo
echo "zram stats (B):"
cat /sys/block/zram0/mm_stat 2>/dev/null
sync
