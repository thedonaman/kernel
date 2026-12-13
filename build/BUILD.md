# Build report — 2026-12-14

- Version: `7.4.0-rc6-mainline`
- Source: `v7.4-rc6` tag (commit `292ac9b693fa`), latest mainline at build time
- Toolchain: gcc 13.3.0, binutils 2.42
- Host: Linux Mint 22.2, Intel Core i3-1215U, VirtualBox guest (legacy BIOS boot)

## Packages

| Package | Size | SHA-256 |
|---|---|---|
| `linux-image-7.4.0-rc6-mainline_7.4.0~rc6-4_amd64.deb` | 20 MB | `703771f512410b2bd915397a79ae4dbc3b660a93f72715096c3b1d27a5682589` |
| `linux-headers-7.4.0-rc6-mainline_7.4.0~rc6-4_amd64.deb` | 10 MB | `acc81c60aa45448f239b9a7cbdbae9637042f5c226f1b2d792cb543d8d9a0c9d` |

Installed with `dpkg -i`; initramfs and GRUB were regenerated automatically.
The initial `7.4.0~rc6-3` packages (18 MB / 10 MB) booted successfully, but were
superseded by `-4` to restore userspace-facing features that `localmodconfig`
had trimmed.  The previous `7.0.0-44-generic` and `6.14.0-37-generic` kernels
remain available under GRUB's "Advanced options" for rollback.

## Restoring features trimmed by localmodconfig

`make localmodconfig` keeps only modules loaded on the build host.  That is
adequate for drivers, but it also disables subsystems whose userspace consumers
were not running during the audit.  The following were restored and built in
(`=y`); no driver required by this machine changed:

| Subsystem | Options | Impact when missing |
|---|---|---|
| Firewall | `NF_TABLES`, `NF_CONNTRACK`, `NF_NAT`, `NFT_CT`, `NFT_NAT`, `NFT_COMPAT`, `NFT_REJECT`, `NF_TABLES_INET/IPV4/IPV6`, `NETFILTER_XTABLES` | `nft list ruleset` fails with "Protocol not supported", so ufw cannot program rules |
| SMB/NFS | `CIFS`, `NFS_FS`, `NFS_V4`, `NFS_V4_2` | cifs-utils is installed but SMB shares cannot be mounted |
| Disk encryption | `BLK_DEV_DM`, `DM_CRYPT` | cryptsetup cannot open LUKS volumes |
| Removable media | `EXFAT_FS`, `NTFS3_FS`, `ISO9660_FS`, `UDF_FS` | Kernel-native mounts unavailable; only slow FUSE fallbacks remain |
| Containers | `OVERLAY_FS`, `VETH`, `BRIDGE` | overlayfs and container networking cannot work |
| VPN | `WIREGUARD` | WireGuard interfaces cannot be created (`TUN` for OpenVPN was already present) |
| Input | `INPUT_UINPUT`, `INPUT_JOYDEV` | Input remapping tools and gamepads do not work |

## Host environment fixes

- `casper-md5check.service` was enabled by the live ISO install and failed on
  every boot because `/cdrom` is empty on an installed system.  Disabled it;
  `systemctl --failed` is now clean.
- On the first boot, `/dev/vboxguest` was missing even though the driver had
  registered its input device; reloading `vboxguest` recreated the misc device.
  The node was present after the `-4` reboot, so the issue did not recur.

## Boot verification (7.4.0~rc6-3)

Booted successfully on 2026-12-14:

- `uname -r`: `7.4.0-rc6-mainline` (`#3 SMP PREEMPT_DYNAMIC`)
- Kernel taint: `0`
- Working drivers: `vboxguest`, `vmwgfx`, `e1000`, `ahci`, `snd_intel8x0`
- The `vmwgfx ... unsupported hypervisor` warning also appears on the previous
  `7.0.0-44-generic` boot; it is known VirtualBox VMSVGA behavior, not a
  regression from this build.

## Verification of 7.4.0~rc6-4

Booted successfully on 2026-12-14:

- `uname -r`: `7.4.0-rc6-mainline` (`#4 SMP PREEMPT_DYNAMIC`)
- Kernel taint: `0`; no failed systemd units
- `/dev/vboxguest`, `/dev/vboxuser` and `/dev/uinput` present after boot; the
  missing vboxguest node from the first boot did not recur
- `vboxsf` loads and binds to `vboxguest`

Restored subsystems were exercised, not just checked in the config:

| Test | Result |
|---|---|
| `nft add table/chain/rule` + `nft list` | OK |
| `iptables -L -n`, `iptables -t nat -L -n` (nft backend) | OK |
| overlayfs mount + copy-up | OK |
| exFAT loop mount, write, remount | OK |
| NTFS3 loop mount, write, remount | OK |
| ISO9660 and UDF image mounts | OK |
| LUKS2 format, open, close via dm-crypt | OK |
| veth pair, bridge, WireGuard interface creation | OK |
| CIFS and NFS client registration | OK (`/proc/filesystems`) |
| Network (ping/DNS), audio device, input devices | OK |

Graphics remains `llvmpipe` (software rendering) and the `vmwgfx ... unsupported
hypervisor` warning persists; both match the previous distro kernel and are
VirtualBox VMSVGA behavior.  The `workqueue: ... hogged CPU` warnings during
boot come from init memory freeing and fbdev damage handling on this slow
virtual machine and are benign.
