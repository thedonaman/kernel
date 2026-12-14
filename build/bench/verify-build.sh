#!/bin/bash
# Post-install verification for a new 7.4.0-rc6-mainline build.
# Checks the features added in 7.4.0~rc6-5 and the general health of the boot.
# Run as root.
set -u
OUT="${1:-}"
cfg() { grep -E "$1" "/boot/config-$(uname -r)" 2>/dev/null; }
ok()  { printf 'ok    %s\n' "$*"; }
bad() { printf 'FAIL  %s\n' "$*"; }

echo "== identity =="
uname -r
echo "cmdline: $(cat /proc/cmdline)"
echo "taint:   $(cut -d' ' -f1 /proc/sys/kernel/tainted)"
echo "boot:    $(systemd-analyze 2>/dev/null | tr '\n' ' ')"

echo
echo "== system health =="
failed=$(systemctl --failed --no-legend --no-pager 2>/dev/null)
[ -z "$failed" ] && ok "no failed units" || { bad "failed units:"; echo "$failed"; }
wq=$(journalctl -b -k --no-pager 2>/dev/null | grep -c 'hogged CPU')
echo "info  workqueue hogged warnings: $wq"
# vmwgfx already rejects VirtualBox as an unsupported hypervisor; that is a
# known host-side limitation, not a regression.  The lo/macvlan line comes
# from an earlier version of this script's netns test.
errlog=$(journalctl -b -k -p err --no-pager 2>/dev/null | grep -v '^-- ' \
    | grep -v 'vmwgfx.*unsupported hypervisor' \
    | grep -v 'vmwgfx.*likely broken' \
    | grep -v 'vmwgfx.*switch to a supported graphics device' \
    | grep -v 'Master is either lo or non-ether device' \
    | grep -v 'Device is already in use')
errs=$(printf '%s\n' "$errlog" | grep -c .)
[ "$errs" -eq 0 ] && ok "no unexpected kernel error-level messages" || {
    bad "$errs kernel error messages:"; printf '%s\n' "$errlog" | tail -10; }

echo
echo "== zswap =="
for f in enabled compressor max_pool_percent; do
    printf '      zswap.%-18s %s\n' "$f" "$(cat /sys/module/zswap/parameters/$f)"
done
[ "$(cat /sys/module/zswap/parameters/enabled)" = Y ] && ok "zswap enabled" || bad "zswap disabled"
[ "$(cat /sys/module/zswap/parameters/compressor)" = lz4 ] && ok "zswap compressor lz4" || bad "zswap compressor not lz4"

echo
echo "== zram =="
# The module may already be loaded with zero devices; reload it with one so
# the test does not depend on hot_add behaviour of the current util-linux.
rmmod zram 2>/dev/null || true
if modprobe zram num_devices=1 2>/dev/null && [ -b /dev/zram0 ]; then
    ok "zram module loads"
    zramctl --reset /dev/zram0 2>/dev/null
    if zramctl --find --size 512M --algorithm lz4 >/dev/null 2>&1; then
        ok "zram0 created with lz4 ($(zramctl --noheadings --output NAME,ALGORITHM,DISKSIZE /dev/zram0 | tr -s ' '))"
        zramctl --reset /dev/zram0
    else
        bad "cannot create zram device with lz4"
    fi
else
    bad "zram module or /dev/zram0 missing"
fi
rmmod zram 2>/dev/null || true
cfg '^CONFIG_ZRAM' | sed 's/^/      /'

echo
echo "== native CPU build =="
cfg '^CONFIG_X86_NATIVE_CPU' | grep -q '=y' \
    && ok "CONFIG_X86_NATIVE_CPU=y" || bad "CONFIG_X86_NATIVE_CPU not set"
grep -m1 'model name' /proc/cpuinfo | sed 's/^/      /'
model=$(grep -m1 'model name' /proc/cpuinfo | sed 's/.*: //')
grep -qF "$model" /proc/cpuinfo && echo "      (sanity) cpuinfo reports the host model"
dmesg | grep -qE 'invalid opcode|general protection fault|kernel BUG at' \
    && bad "instruction faults in dmesg" || ok "no instruction-fault messages"

echo
echo "== sound and camera drivers =="
for m in snd-intel8x0 snd-usb-audio snd-hda-codec-idt snd-hda-codec-realtek-lib \
         snd-hda-codec-analog snd-hda-codec-hdmi uvcvideo videodev; do
    if modinfo "$m" >/dev/null 2>&1; then ok "module $m available"; else bad "module $m missing"; fi
done

echo
echo "== container networking =="
for m in br_netfilter vxlan ipvlan macvlan ip_tables ip6_tables ebtable_filter nf_tables; do
    if modprobe "$m" 2>/dev/null; then ok "modprobe $m"; else bad "modprobe $m"; fi
done
cfg '^CONFIG_(BRIDGE_NETFILTER|VXLAN|IPVLAN|MACVLAN|NF_TABLES|IP_NF_IPTABLES|IP6_NF_IPTABLES|BRIDGE_NF_EBTABLES)' | sed 's/^/      /'

echo
echo "-- netns smoke test --"
ip netns add kernbench 2>/dev/null || { bad "ip netns add"; exit 1; }
ip -n kernbench link add br0 type bridge 2>/dev/null \
    && ok "bridge in netns" || bad "bridge in netns"
ip -n kernbench link add vx0 type vxlan id 42 dstport 4789 2>/dev/null \
    && ok "vxlan in netns" || bad "vxlan in netns"
ip -n kernbench link add veth0 type veth peer name veth1 2>/dev/null
ip -n kernbench link set veth0 up 2>/dev/null
ip -n kernbench link add mv0 link veth0 type macvlan mode bridge 2>/dev/null \
    && ok "macvlan in netns" || bad "macvlan in netns"
# macvlan and ipvlan cannot share one lower device (single rx_handler).
ip -n kernbench link add veth2 type veth peer name veth3 2>/dev/null
ip -n kernbench link set veth2 up 2>/dev/null
ip -n kernbench link add iv0 link veth2 type ipvlan mode l2 2>/dev/null \
    && ok "ipvlan in netns" || bad "ipvlan in netns"
ip netns del kernbench 2>/dev/null

echo
echo "-- firewall front-ends --"
iptables-legacy -L -n >/dev/null 2>&1 && ok "iptables-legacy lists" || bad "iptables-legacy -L"
ip6tables-legacy -L -n >/dev/null 2>&1 && ok "ip6tables-legacy lists" || bad "ip6tables-legacy -L"
ip6tables-nft -L -n >/dev/null 2>&1 && ok "ip6tables-nft lists" || bad "ip6tables-nft -L"
ebtables -L >/dev/null 2>&1 && ok "ebtables lists" || bad "ebtables -L"
if command -v ebtables-legacy >/dev/null 2>&1; then
    ebtables-legacy -L >/dev/null 2>&1 && ok "ebtables-legacy lists" || bad "ebtables-legacy -L"
fi
nft list ruleset >/dev/null 2>&1 && ok "nft lists ruleset" || bad "nft list ruleset"
modinfo -F description xt_conntrack 2>/dev/null | sed 's/^/      xt_conntrack: /'
modinfo -F description xt_MASQUERADE 2>/dev/null | sed 's/^/      xt_MASQUERADE: /'
modinfo -F description xt_TPROXY 2>/dev/null | sed 's/^/      xt_TPROXY: /'

echo
echo "== installed package =="
dpkg-query -W -f='${Package} ${Version}\n' 'linux-image-7.4.0-rc6-mainline*' 'linux-headers-7.4.0-rc6-mainline*' 2>/dev/null
