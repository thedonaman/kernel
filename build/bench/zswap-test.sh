#!/bin/bash
# zswap A/B experiment.  Runs as root from the desktop VT; switches to a spare
# VT for the measurements and restores everything on exit.
set -u
LABEL="${1:?usage: zswap-test.sh label}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/$LABEL"
Z=/sys/module/zswap/parameters
mkdir -p "$OUT"

ORIG=$(fgconsole)
[ "$ORIG" = "2" ] && ALT=3 || ALT=2
cleanup() {
    chvt "$ORIG" 2>/dev/null
    echo N > "$Z/enabled" 2>/dev/null
    echo lzo > "$Z/compressor" 2>/dev/null
    chown -R aditya:aditya "$OUT" 2>/dev/null
}
trap cleanup EXIT INT TERM

zstats() {
    if [ -d /sys/kernel/debug/zswap ]; then
        grep . /sys/kernel/debug/zswap/* > "$OUT/$1.zswap.txt" 2>/dev/null
    fi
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

chvt "$ALT" 2>/dev/null
sleep 1
echo "zswap experiment on VT$ALT (desktop VT$ORIG)"

echo N > "$Z/enabled"
echo lzo > "$Z/compressor"
echo "off: enabled=$(cat "$Z/enabled") compressor=$(cat "$Z/compressor")"
pressure off1
pressure off2
latency off

echo lz4 > "$Z/compressor"
echo 1 > "$Z/enabled"
echo "on: enabled=$(cat "$Z/enabled") compressor=$(cat "$Z/compressor")"
pressure on1
pressure on2
latency on

sync
