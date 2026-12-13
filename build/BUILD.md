# Build report — 2026-12-13

- Version: `7.4.0-rc6-mainline`
- Source: `v7.4-rc6` tag (commit `292ac9b693fa`), latest mainline at build time
- Toolchain: gcc 13.3.0, binutils 2.42
- Host: Linux Mint 22.2, Intel Core i3-1215U, VirtualBox guest (legacy BIOS boot)

## Packages

| Package | Size | SHA-256 |
|---|---|---|
| `linux-image-7.4.0-rc6-mainline_7.4.0~rc6-3_amd64.deb` | 18 MB | `a395f4105d10e254a33fe83106ea77c8d08c23e8d6e8a9017e7913addc1dde14` |
| `linux-headers-7.4.0-rc6-mainline_7.4.0~rc6-3_amd64.deb` | 10 MB | `9febdb968cc18c844cd6b9254e4a83cb2429e7b8d1640ae28b1fb2bdf50e823c` |

Installed with `dpkg -i`; initramfs and GRUB were updated automatically. The
previous `7.0.0-44-generic` and `6.14.0-37-generic` kernels remain available
under GRUB's "Advanced options" for rollback.

## Boot verification

Booted successfully on 2026-12-14:

- `uname -r`: `7.4.0-rc6-mainline` (`#3 SMP PREEMPT_DYNAMIC`)
- Kernel taint: `0`
- Working drivers: `vboxguest`, `vmwgfx`, `e1000`, `ahci`, `snd_intel8x0`
- The `vmwgfx ... unsupported hypervisor` warning also appears on the previous
  `7.0.0-44-generic` boot; it is known VirtualBox VMSVGA behavior, not a
  regression from this build.
