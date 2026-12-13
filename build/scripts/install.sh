#!/usr/bin/env bash
# Install the locally built kernel packages (keeps the old kernel for rollback).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT/.."

shopt -s nullglob
debs=(linux-image-7.4.0-rc6-mainline*.deb linux-headers-7.4.0-rc6-mainline*.deb)

if (( ${#debs[@]} == 0 )); then
	echo "error: no packages found; run build/scripts/build.sh first" >&2
	exit 1
fi

sudo dpkg -i "${debs[@]}"
sudo update-grub

echo
echo "Installed. Reboot and pick '7.4.0-rc6-mainline' in GRUB (Advanced options)."
