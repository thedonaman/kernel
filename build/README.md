# Linux 7.4-rc6 mainline build

Fork of [torvalds/linux](https://github.com/torvalds/linux) with a build
workspace for a Linux Mint 22.2 VirtualBox guest.

- Base tag: `v7.4-rc6` (2026-12-06, latest mainline at build time)
- Branch: `build/7.4.0-rc6`
- Machine: Intel Core i3-1215U, VirtualBox guest
- Config: running Ubuntu 7.0 config trimmed with `localmodconfig` (84 modules)
- Package type: Debian packages via `make bindeb-pkg`

## Build

Dependencies (Debian/Ubuntu):

```sh
sudo apt install build-essential bison flex gawk libssl-dev libelf-dev libdw-dev \
	libncurses-dev debhelper bc cpio rsync zstd
```

Then, from the repository root:

```sh
./build/scripts/build.sh
```

The `.deb` files are written next to the repository root.

## Install / roll back

```sh
./build/scripts/install.sh
```

The previous kernel stays installed; pick it from GRUB's "Advanced options" to
roll back, or remove this kernel with:

```sh
sudo apt purge 'linux-*-7.4.0-rc6-mainline'
```

## Config notes

- `localmodconfig` keeps only the drivers this VM uses; `vboxguest`, `vboxsf`,
  `vmwgfx`, e1000, AC'97/HDA audio and USB storage stay enabled.
- Debug info (DWARF/BTF) is disabled to keep build time and size down.
- Module signing uses a locally generated key (Canonical cert paths cleared).
- `CONFIG_LOCALVERSION="-mainline"` makes the release `7.4.0-rc6-mainline`.
