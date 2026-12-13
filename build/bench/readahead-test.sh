#!/bin/bash
# Readahead A/B experiment on the root block device.
# Buffered sequential dd and buffered 4K random reads after dropping caches.
set -u
LABEL="${1:-readahead}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/$LABEL"
RA=/sys/block/sda/queue/read_ahead_kb
FILE=/var/tmp/kbench/fio.dat
mkdir -p "$OUT"
[ -f "$FILE" ] || { echo "missing $FILE"; exit 1; }

ORIG=$(fgconsole)
[ "$ORIG" = "2" ] && ALT=3 || ALT=2
ORIG_RA=$(cat "$RA")
cleanup() {
    chvt "$ORIG" 2>/dev/null
    echo "$ORIG_RA" > "$RA" 2>/dev/null
    chown -R aditya:aditya "$OUT" 2>/dev/null
}
trap cleanup EXIT INT TERM

median() { sort -n | awk '{a[NR]=$1} END{if(NR) print a[int((NR+1)/2)]}'; }

chvt "$ALT" 2>/dev/null
sleep 1
echo "readahead experiment on VT$ALT (original ${ORIG_RA} KB)"

for ra in 128 512 1024 2048 8192; do
    echo "$ra" > "$RA"
    for n in 1 2; do
        sync
        echo 3 > /proc/sys/vm/drop_caches
        /usr/bin/time -f '%e' -o "$OUT/dd_${ra}_${n}.time" \
            dd if="$FILE" of=/dev/null bs=1M status=none 2>/dev/null
        sync
        echo 3 > /proc/sys/vm/drop_caches
        fio --name=ra_${ra}_$n --filename="$FILE" --size=512M --bs=4k \
            --rw=randread --ioengine=libaio --iodepth=1 --direct=0 \
            --invalidate=1 --randrepeat=1 --ramp_time=2 --runtime=8 --time_based \
            --output-format=json --output="$OUT/rand_${ra}_${n}.json" >/dev/null 2>&1
    done
done

echo
echo "read_ahead_kb  dd_1G_seconds  buffered_randread_iops  bw_kib"
for ra in 128 512 1024 2048 8192; do
    t=$(cat "$OUT"/dd_${ra}_*.time | median)
    iops=$(for f in "$OUT"/rand_${ra}_*.json; do
        jq -r '.jobs[0].read.iops // 0' "$f" 2>/dev/null
    done | median)
    bw=$(for f in "$OUT"/rand_${ra}_*.json; do
        jq -r '.jobs[0].read.bw // 0' "$f" 2>/dev/null
    done | median)
    printf '%-13s  %-13s  %-21s  %s\n' "$ra" "$t" "$iops" "$bw"
done
sync
