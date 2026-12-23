# Build report — 2026-12-14

- Version: `7.4.0-rc6-mainline`
- Source: `v7.4-rc6` tag (commit `292ac9b693fa`), latest mainline at build time
- Toolchain: gcc 13.3.0, binutils 2.42
- Host: Linux Mint 22.2, Intel Core i3-1215U, VirtualBox guest (legacy BIOS boot)

## Packages

| Package | Size | SHA-256 |
|---|---|---|
| `linux-image-7.4.0-rc6-mainline_7.4.0~rc6-6_amd64.deb` | 22 MB | `c5114d394d3e922937302a9e68b99ce0d72fc9ad72e4cdaea99722f225fcc6b7` |
| `linux-headers-7.4.0-rc6-mainline_7.4.0~rc6-6_amd64.deb` | 10 MB | `e32374215203cf8bb03b0b7fd20ddda77f5fdfb523eea649d8a826850b4ad452` |
| `linux-image-7.4.0-rc6-mainline_7.4.0~rc6-4_amd64.deb` | 20 MB | `703771f512410b2bd915397a79ae4dbc3b660a93f72715096c3b1d27a5682589` |
| `linux-headers-7.4.0-rc6-mainline_7.4.0~rc6-4_amd64.deb` | 10 MB | `acc81c60aa45448f239b9a7cbdbae9637042f5c226f1b2d792cb543d8d9a0c9d` |

`-6` is installed; `-5` and `-4` are superseded (the kernel release string is
the same, so only the packages on disk distinguish them).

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

## Verification of 7.4.0~rc6-5 and 7.4.0~rc6-6

`localmodconfig` had also trimmed every HDA codec module, USB audio and the
entire media/V4L2 camera stack.  This was invisible because the VM uses the
ICH AC'97 controller: `snd_hda_intel` existed but had no codec driver to bind.
Switching VirtualBox audio to Intel HD Audio, or attaching a USB headset or
webcam, would have failed silently.  These builds restore those subsystems and
fix the legacy-netfilter split in this 7.4 tree:

| Area | Build | Options |
|---|---|---|
| HDA codecs | rc6-5 | all Realtek ALC, Sigmatel/IDT, Analog, Cirrus, VIA, Conexant, C-Media, CA0132, HDMI/DP |
| USB audio | rc6-5 | `SND_USB_AUDIO` |
| Camera | rc6-5 | `MEDIA_SUPPORT`, `VIDEO_DEV`, `USB_VIDEO_CLASS` (UVC only; no DVB/tuner) |
| Legacy IPv6 tables | rc6-6 | `IP6_NF_IPTABLES_LEGACY`, `IP6_NF_FILTER/MANGLE/RAW/SECURITY/NAT` |
| Legacy ebtables | rc6-6 | `BRIDGE_NF_EBTABLES_LEGACY`, `BRIDGE_EBT_BROUTE/T_FILTER/T_NAT` |

Also included since `-4`: `ZRAM=m` with lz4 default, `X86_NATIVE_CPU=y`, and
the bridge/VXLAN/IPVLAN/MACVLAN plus xtables match/target modules.

Booted successfully: `#5` and `#6 SMP PREEMPT_DYNAMIC`, taint 0, no failed
units, 0 workqueue warnings on the `-6` boot.  `build/bench/verify-build.sh`
passes 33 checks on `-6`: zram creation with lz4, native-CPU build, bridge,
VXLAN, macvlan and IPVLAN inside a network namespace, iptables-legacy,
ip6tables-legacy, ip6tables-nft, ebtables, nft, and every sound/UVC module.

Audio capture was exercised with a 3 s 48 kHz stereo recording: peak 1778
(-25.3 dBFS), RMS 199 (-44.3 dBFS).  The same path recorded digital silence
before VirtualBox audio input was enabled, so the login and capture stack were
never the problem.  No camera is attached to the VM yet; UVC is verified by
module presence, and attaching the host camera through VirtualBox USB should
create `/dev/video0`.

## Performance baseline (2026-12-14)

`build/bench/run.sh` records the baseline used for all optimization decisions;
raw data is in `build/bench/results/`.  Heavy tests run on a spare VT, and
desktop-idle/glxgears run with all normal windows minimized.  This is necessary
because the agent TUI and Firefox repaint continuously through `llvmpipe`
(~2.5 CPU cores), which would otherwise dominate every measurement.  See
`build/bench/README.md` for the method and noise analysis.

| Metric | Baseline (`#4`, `7.4.0-rc6-mainline`) |
|---|---|
| Desktop idle, all windows minimized | 12-15% total busy, 8-9% Cinnamon |
| `glxgears` (1280x800, llvmpipe) | 810-926 FPS |
| `hackbench -s 100 -l 1000 -g 10` | 1.80 s median |
| `cyclictest` idle | 608 us avg, Max 117-530 ms (host stalls) |
| `cyclictest` under 4-CPU load | 234 us avg, Max 19-28 ms (one 301 ms) |
| `stress-ng --cpu 4 matrixprod` | 7,560 bogo ops/s |
| `stress-ng --vm 2 x 1G` | 142,605 bogo ops/s |
| `stress-ng --vm 2 x 3G` (swap) | 153,839 bogo ops/s, 3.0 GiB swapped out, 0 swapped in, 25.4 s |
| fio 4K random read, QD32 | 28,600 IOPS (114 MiB/s) |
| fio 4K random write, QD32 | 26,300 IOPS (103 MiB/s) |
| fio 1M sequential read | 353 MiB/s |
| fio 1M sequential write | 96-746 MiB/s (host writeback dominates) |
| ioping 4K direct read | 0.18-0.25 ms quiescent, 1.7-2.6 ms under writeback |
| Boot | 11.026 s kernel + 11.387 s userspace = 22.414 s |
| `workqueue: ... hogged CPU` messages | 16-19 per boot/session |

Run-to-run noise on this VirtualBox VDI is large: two identical sequential-write
runs differed by 7.7x, and cyclictest maxima contain 100-500 ms host preemption
outliers while averages stay below 1 ms.  Later keep/revert decisions therefore
use medians of repeated runs and treat sub-20% disk/CPU differences as noise
unless a mechanism explains them.

Observations:

- The earlier concern that Cinnamon idles at ~250% was a measurement artifact:
  the opencode TUI keeps repainting while it is visible.  With all windows
  minimized, Cinnamon idles at ~8%, and on a spare VT it is 0%.  The compositor
  itself is not leaking.
- 3D acceleration is still unavailable guest-side (`llvmpipe`, no DRI3); the
  guest reports SVGA v2 with legacy shader model.  This remains a host-side
  VirtualBox limitation, not a kernel regression.
- Boot spends 2.7 s before `/init`, then 8.7 s inside the initramfs before the
  root filesystem is mounted at 10.6 s.  `dmesg` shows serial module loading
  there (e1000 at 4.8 s, xor/raid6/async_tx at 7.3 s, btrfs at 9.1 s, ext4 at
  10.6 s) even though `crypttab` is empty and the root is plain ext4.  The
  initramfs is 37 MB with `MODULES=most` and includes mdadm/LVM/cryptsetup
  hooks; shrinking this is the first boot-time experiment.
- The workqueue warnings are informational: they come from init-memory freeing
  and runtime work items exceeding the 10 ms "CPU intensive" threshold.  They
  are not I/O errors or failures; any change here will be judged on boot time
  and warning count, not treated as a performance win by itself.

## Optimization experiments (2026-12-14)

Runtime changes were A/B tested back-to-back on the installed `#4` kernel, with
medians of repeated runs.  Scripts and raw data are in `build/bench/`.

### Accepted

**zswap with lz4 instead of disk-only swap.**  The 6 GiB memory-pressure test
was run twice with zswap off and twice with zswap on (`lz4`, 20% pool):

| zswap | stress-ng VM bogo ops/s | pages swapped to disk |
|---|---|---|
| off | 110,515 / 146,175 | 923,815 / 393,216 |
| on | 154,161 / 145,222 | 0 / 0 |

With zswap absorbing the pages, `pswpout` stays at zero; the zswap debug
counters also return to zero when the stress workers exit.  The important
result is that no swap traffic reaches the virtual disk.  Cyclictest during a
6 GiB allocation run improved from 337 us average / 225 ms median max to
237 us / 44 ms.  Enabled at runtime and persisted as
`zswap.enabled=1 zswap.compressor=lz4`.

**ext4 `noatime` on the root filesystem.**  A cold-cache read of the kernel
`drivers/` tree (all atimes aged by two days so `relatime` had to update them)
showed both less writeback and a faster read:

| mount | read time | `pgpgout` pages |
|---|---|---|
| `relatime` | 13.217 s / 13.258 s | 21,488 / 21,716 |
| `noatime` | 11.240 s / 11.658 s | 564 / 556 |

`/etc/fstab` now mounts `/` with `errors=remount-ro,noatime`.

### Rejected

**Block scheduler `none` instead of `mq-deadline`.**  Two rounds of 4K fio on
the 1 GiB test file (IOPS medians):

| scheduler | randread QD1 | randread QD32 | randwrite QD1 | randwrite QD32 |
|---|---|---|---|---|
| `none` | 3,253 | 29,487 | 11,978 | 24,564 |
| `mq-deadline` | 5,035 | 25,408 | 11,553 | 22,981 |

`none` loses 35% on single-queue random reads, which is the desktop-relevant
case; the QD32 differences are within host noise.  `mq-deadline` remains the
default and was kept.

**Readahead values other than 8192 KB.**  Buffered 1 GiB `dd` and buffered 4K
random reads after dropping caches, medians of two runs:

| read_ahead_kb | dd seconds | buffered randread IOPS |
|---|---|---|
| 128 | 2.33 | 5,395 |
| 512 | 2.34 | 5,857 |
| 1024 | 2.48 | 4,292 |
| 2048 | 2.07 | 5,709 |
| 8192 | 2.39 | 5,131 |

No value separated from the noise band; the existing 8192 KB was kept.

**Transparent Huge Pages `always` instead of `madvise`.**  With zswap enabled,
two alternating rounds:

| THP mode | VM 1 GiB bogo/s | VM 3 GiB bogo/s | cyc avg | cyc median max |
|---|---|---|---|---|
| `madvise` | 104,085 | 121,777 | 250 us | 3.9 ms |
| `always` | 108,717 | 63,929 | 249 us | 35.3 ms |

`always` collapses under memory pressure (2 MiB pages are much harder to
reclaim) and increases scheduling latency; `madvise` was kept.

## Results on 7.4.0-rc6-mainline (`#6`, 2026-12-14)

The full suite was run twice with clean isolation (`results/rc6-6-native/`
and `results/rc6-6-native-run2/`).  The first capture
(`results/rc6-6-native-busy/`) was contaminated: Cinnamon was still painting
at 155% after the windows were minimized (43% system busy, `stress-ng --cpu`
dropped to 4,282 bogo/s, `glxgears` to 682 FPS, fio random read to 24,870
IOPS).  That run is archived, not used for decisions, and `run.sh` now aborts
if Cinnamon remains above 30% after minimizing.

| Metric | Baseline `#4` | rc6-6 run 1 / run 2 |
|---|---|---|
| Desktop idle, windows minimized | 12-15% busy, 8-9% Cinnamon | 4% busy / 4% busy, 5% / 3% Cinnamon |
| `glxgears` (1280x800, llvmpipe) | 810-926 FPS | 1,117 / 1,309 FPS |
| `hackbench -s 100 -l 1000 -g 10` | 1.80 s median | 1.630 / 1.609 s |
| `cyclictest` idle (avg / median max) | 608 us / host outliers 117-530 ms | 947 / 847 us, max 231 / 117 ms |
| `cyclictest` under 4-CPU load (avg / median max) | 234 us / 28.5 ms | 180 / 22 us, max 5.7 / 5.7 ms |
| `stress-ng --cpu 4 matrixprod` | 7,559 bogo/s | 8,099 / 8,075 bogo/s |
| `stress-ng --vm 2 x 1G` | 142.6k bogo/s | 177.4k / 194.7k bogo/s |
| `stress-ng --vm 2 x 3G` (swap pressure) | 153.8k bogo/s, 786,432 pages swapped out | 128.8k / 144.1k bogo/s, 0 pages swapped out |
| fio 4K random read, QD32 | 28,617 IOPS | 39,136 / 39,289 IOPS |
| fio 4K random write, QD32 | 26,293 IOPS | 38,356 / 32,378 IOPS |
| fio 1M sequential read | 344.5 MiB/s | 347.2 / 406.2 MiB/s |
| fio 1M sequential write | 96-746 MiB/s (host writeback) | 335 / 887 MiB/s (host writeback) |
| ioping 4K direct read, suite conditions | 1.69 ms avg | 774 / 866 us avg |
| Boot (recorded on rc6-6 boot) | 11.026 s kernel + 11.387 s userspace | 4.617 s kernel + 2.929 s userspace |
| `workqueue: ... hogged CPU` in benchmark boot | 16-19 | 12 |

`verify-build.sh` and `verify.txt` were captured after the reboot earlier in
the day and show 0 workqueue warnings at that point; the warnings are
transient init-path messages and remain benign.  The disk/CPU ranges above are
still host-VDI dominated in places (sequential write varies by several times
between identical runs, and cyclictest idle maxima are host preemption
stalls), but the repeated clean runs agree on the idle, scheduling-under-load
and random-I/O results.


