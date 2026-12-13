#!/bin/bash
# I/O scheduler A/B experiment: none vs mq-deadline.
# Runs as root, switches to a spare VT for the measurements.
set -u
LABEL="${1:-sched}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/$LABEL"
SCHED=/sys/block/sda/queue/scheduler
FILE=/var/tmp/kbench/fio.dat
mkdir -p "$OUT"
[ -f "$FILE" ] || { echo "missing $FILE"; exit 1; }

ORIG=$(fgconsole)
[ "$ORIG" = "2" ] && ALT=3 || ALT=2
ORIG_SCHED=$(sed -n 's/.*\[\(.*\)\].*/\1/p' "$SCHED")
cleanup() {
    chvt "$ORIG" 2>/dev/null
    echo "$ORIG_SCHED" > "$SCHED" 2>/dev/null
    chown -R aditya:aditya "$OUT" 2>/dev/null
}
trap cleanup EXIT INT TERM

median() { sort -n | awk '{a[NR]=$1} END{if(NR) print a[int((NR+1)/2)]}'; }

run_one() { # sched workload iodepth
    local s=$1 wl=$2 qd=$3 n f
    for n in 1 2; do
        f="$OUT/${s}_${wl}_qd${qd}_${n}.json"
        fio --name="${s}_${wl}_qd${qd}_$n" --filename="$FILE" --size=512M \
            --bs=4k --rw="$wl" --ioengine=libaio --iodepth="$qd" --direct=1 \
            --randrepeat=1 --ramp_time=2 --runtime=10 --time_based \
            --output-format=json --output="$f" >/dev/null 2>&1
    done
}

chvt "$ALT" 2>/dev/null
sleep 1
echo "scheduler experiment on VT$ALT (original $ORIG_SCHED)"

for s in none mq-deadline; do
    echo "$s" > "$SCHED"
    echo "=== $s: $(cat "$SCHED") ==="
    run_one "$s" randread 1
    run_one "$s" randread 32
    run_one "$s" randwrite 1
    run_one "$s" randwrite 32
done

echo
echo "scheduler  workload  qd   iops(median)   bw_kib(median)"
for s in none mq-deadline; do
    for wl in randread randwrite; do
        case "$wl" in randread) dirn=read ;; *) dirn=write ;; esac
        for qd in 1 32; do
            vals=$(for f in "$OUT"/${s}_${wl}_qd${qd}_*.json; do
                jq -r ".jobs[0].${dirn}.iops // 0" "$f" 2>/dev/null
            done | median)
            bw=$(for f in "$OUT"/${s}_${wl}_qd${qd}_*.json; do
                jq -r ".jobs[0].${dirn}.bw // 0" "$f" 2>/dev/null
            done | median)
            printf '%-10s %-9s %-3s  %-14s %s\n' "$s" "$wl" "$qd" "$vals" "$bw"
        done
    done
done
sync
