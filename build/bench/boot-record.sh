#!/bin/bash
# Append a one-line boot record to the benchmark ledger.  Run after a reboot;
# the label identifies which variant was booted (e.g. moddep, preempt-full).
set -u
LABEL="${1:?usage: boot-record.sh label}"
REPO="/home/aditya/Desktop/kernel/linux-git"
OUT="$REPO/build/bench/results/boot-ledger.tsv"
mkdir -p "$(dirname "$OUT")"

kernel=$(uname -r)
cmdline=$(tr ' ' '\n' < /proc/cmdline | grep -E '^(preempt|zswap|init_on|mitigations)=' | tr '\n' ' ')
modules=$(sed -n 's/^MODULES=//p' /etc/initramfs-tools/initramfs.conf 2>/dev/null)
initramfs_size=$(du -sh /boot/initrd.img-$(uname -r) 2>/dev/null | cut -f1)
analyze=$(systemd-analyze 2>/dev/null | tr '\n' ' ')
firmware=$(systemd-analyze 2>/dev/null | sed -n 's/.*firmware \([0-9.]*s\).*/\1/p')
loader=$(systemd-analyze 2>/dev/null | sed -n 's/.*loader \([0-9.]*s\).*/\1/p')
kernel_t=$(systemd-analyze 2>/dev/null | sed -n 's/.*kernel \([0-9.]*s\).*/\1/p')
user_t=$(systemd-analyze 2>/dev/null | sed -n 's/.*userspace \([0-9.]*s\).*/\1/p')
failed=$(systemctl --failed --no-legend --no-pager 2>/dev/null | wc -l)
warnings=$(journalctl -b --no-pager 2>/dev/null | grep -c 'workqueue:.*hogged CPU')
taint=$(cut -d' ' -f1 /proc/sys/kernel/tainted)

if [ ! -s "$OUT" ]; then
    printf 'date\tlabel\tkernel\tcmdline\tmodules\tinitramfs\tfirmware_s\tloader_s\tkernel_s\tuserspace_s\ttotal\tfailed_units\twq_warnings\ttaint\n' > "$OUT"
fi
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(date -Is)" "$LABEL" "$kernel" "${cmdline:-none}" "${modules:-unset}" \
    "${initramfs_size:-?}" "$firmware" "$loader" "$kernel_t" "$user_t" \
    "$analyze" "$failed" "$warnings" "$taint" >> "$OUT"
tail -1 "$OUT"
