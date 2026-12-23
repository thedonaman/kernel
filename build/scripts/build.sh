#!/usr/bin/env bash
# Build Debian kernel packages from this tree. Output lands next to the repo root.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
CFG="$ROOT/build/config-7.4.0-mainline"
KDEB_PKGVERSION="${KDEB_PKGVERSION:-7.4.0-1}"

if [[ ! -f "$ROOT/Makefile" || ! -d "$ROOT/kernel" ]]; then
	echo "error: $ROOT does not look like a Linux source tree" >&2
	exit 1
fi
if [[ ! -f "$CFG" ]]; then
	echo "error: missing $CFG" >&2
	exit 1
fi

cp "$CFG" "$ROOT/.config"
make -C "$ROOT" olddefconfig
make -C "$ROOT" -j"$(nproc)" bindeb-pkg KDEB_PKGVERSION="$KDEB_PKGVERSION"
