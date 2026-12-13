#!/bin/bash
# ext4 relatime vs noatime experiment using a large source tree.
set -u
LABEL="${1:-atime}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/$LABEL"
DIR="$REPO/drivers"
mkdir -p "$OUT"
ORIG_OPTS=$(findmnt -no OPTIONS /)
ORIG=$(fgconsole)
[ "$ORIG" = "2" ] && ALT=3 || ALT=2
cleanup() {
    chvt "$ORIG" 2>/dev/null
    mount -o remount,relatime / 2>/dev/null
    chown -R aditya:aditya "$OUT" 2>/dev/null
}
trap cleanup EXIT INT TERM

chvt "$ALT" 2>/dev/null
sleep 1

run_one() { # mode round
    local mode=$1 round=$2
    mount -o remount,"$mode" / || return
    find "$DIR" -type f -exec touch -a -d '2 days ago' {} + 2>/dev/null
    sync
    echo 3 > /proc/sys/vm/drop_caches
    local p1 t1 t2 p2
    p1=$(awk '$1=="pgpgout"{print $2}' /proc/vmstat)
    t1=$(date +%s%N)
    find "$DIR" -type f -exec cat {} + >/dev/null 2>/dev/null
    t2=$(date +%s%N)
    sync
    p2=$(awk '$1=="pgpgout"{print $2}' /proc/vmstat)
    local secs
    secs=$(awk -v a="$t1" -v b="$t2" 'BEGIN{printf "%.3f", (b-a)/1e9}')
    echo "$mode round=$round read_s=$secs pgpgout_pages=$((p2-p1)) mount=$(findmnt -no OPTIONS /)" \
        >> "$OUT/results.txt"
    cat "$OUT/results.txt" | tail -1
}

echo "atime experiment: $DIR ($(find "$DIR" -type f | wc -l) files)"
for round in 1 2; do
    run_one relatime "$round"
    run_one noatime "$round"
done
mount -o remount,relatime /
cat "$OUT/results.txt"
