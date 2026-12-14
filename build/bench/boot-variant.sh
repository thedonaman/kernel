#!/bin/bash
# Switch boot-time variants safely.  Run as root.
#
#   boot-variant.sh modules most|dep      # initramfs-tools MODULES mode
#   boot-variant.sh preempt lazy|full|voluntary|none
#   boot-variant.sh show
#
# Each change backs up the file once (*.bak-preopt) and rebuilds the initramfs
# or GRUB config as needed.  Reboot for the change to take effect.
set -u

gen_initramfs() {
    chmod 644 /boot/initrd.img-* 2>/dev/null
    update-initramfs -u -k all
    du -sh /boot/initrd.img-$(uname -r)
}

case "${1:-show}" in
modules)
    mode="${2:?usage: boot-variant.sh modules most|dep}"
    f=/etc/initramfs-tools/initramfs.conf
    [ -f "$f.bak-preopt" ] || cp -a "$f" "$f.bak-preopt"
    sed -i "s/^MODULES=.*/MODULES=$mode/" "$f"
    grep '^MODULES=' "$f"
    echo "rebuilding initramfs (this takes a minute)..."
    gen_initramfs
    ;;
preempt)
    mode="${2:?usage: boot-variant.sh preempt lazy|full|voluntary|none}"
    f=/etc/default/grub
    [ -f "$f.bak-preopt" ] || cp -a "$f" "$f.bak-preopt"
    # remove any existing preempt= token, then add the requested one
    sed -i -E 's/ ?preempt=[a-z]+//g' "$f"
    sed -i -E "s/^(GRUB_CMDLINE_LINUX_DEFAULT=\"[^\"]*)\"/\1 preempt=$mode\"/" "$f"
    grep '^GRUB_CMDLINE_LINUX_DEFAULT' "$f"
    update-grub 2>&1 | tail -2
    ;;
show)
    echo "MODULES:      $(sed -n 's/^MODULES=//p' /etc/initramfs-tools/initramfs.conf)"
    echo "cmdline:      $(sed -n 's/^GRUB_CMDLINE_LINUX_DEFAULT=//p' /etc/default/grub)"
    echo "running:      $(cat /proc/cmdline)"
    echo "initrd sizes:"
    du -sh /boot/initrd.img-* 2>/dev/null | sed 's/^/  /'
    ;;
*)
    sed -n '2,10p' "$0"
    exit 1
    ;;
esac
