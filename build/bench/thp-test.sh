#!/bin/bash
# Transparent Huge Pages A/B: madvise vs always (zswap enabled).
set -u
LABEL="${1:-thp}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/$LABEL"
THP=/sys/kernel/mm/transparent_hugepage/enabled
mkdir -p "$OUT"
ORIG=$(fgconsole)
[ "$ORIG" = "2" ] && ALT=3 || ALT=2
ORIG_THP=$(sed -n 's/.*\[\(.*\)\].*/\1/p' "$THP")
cleanup() {
    chvt "$ORIG" 2>/dev/null
    echo "$ORIG_THP" > "$THP" 2>/dev/null
    chown -R aditya:aditya "$OUT" 2>/dev/null
}
trap cleanup EXIT INT TERM

median() { sort -n | awk '{a[NR]=$1} END{if(NR) print a[int((NR+1)/2)]}'; }

chvt "$ALT" 2>/dev/null
sleep 1
echo "THP experiment on VT$ALT (original $ORIG_THP)"

for round in 1 2; do
    for mode in madvise always; do
        echo "$mode" > "$THP"
        echo "=== round $round: $(cat "$THP") ==="
        stress-ng --vm 2 --vm-bytes 1G --timeout 12s --metrics \
            > "$OUT/vm1g_${mode}_${round}.txt" 2>&1
        stress-ng --vm 2 --vm-bytes 3G --timeout 15s --metrics --oomable \
            > "$OUT/vm3g_${mode}_${round}.txt" 2>&1
        stress-ng --cpu 4 --timeout 22s --quiet >/dev/null 2>&1 &
        local_pid=$!
        sleep 2
        for n in 1 2; do
            cyclictest -q -m -p 80 -t 1 -i 200 -l 50000 \
                > "$OUT/cyc_${mode}_${round}_${n}.txt" 2>&1
        done
        wait "$local_pid" 2>/dev/null
    done
done

echo
echo "mode    vm1g_bogo/s  vm3g_bogo/s  cyc_avg_us  cyc_max_us"
for mode in madvise always; do
    v1=$(for f in "$OUT"/vm1g_${mode}_*.txt; do
        awk '$2=="metrc:" && $4=="vm"{print $9}' "$f"
    done | median)
    v3=$(for f in "$OUT"/vm3g_${mode}_*.txt; do
        awk '$2=="metrc:" && $4=="vm"{print $9}' "$f"
    done | median)
    ca=$(for f in "$OUT"/cyc_${mode}_*.txt; do
        grep -oE 'Avg:[[:space:]]+[0-9]+' "$f" | awk '{print $2}'
    done | median)
    cm=$(for f in "$OUT"/cyc_${mode}_*.txt; do
        grep -oE 'Max:[[:space:]]+[0-9]+' "$f" | awk '{print $2}'
    done | median)
    printf '%-7s %-12s %-12s %-11s %s\n' "$mode" "$v1" "$v3" "$ca" "$cm"
done
sync
