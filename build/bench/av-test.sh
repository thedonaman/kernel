#!/bin/bash
# Audio input and webcam check for the VirtualBox guest.
#
#   ./av-test.sh [output-dir]
#
# Microphone: records 3 s from the default PipeWire source and reports the
# peak level.  All-zero samples mean the guest capture path works but the host
# gives it no input (VirtualBox Audio Input disabled, or host mic muted).
#
# Webcam: checks for UVC devices.  A webcam must be attached to the guest via
# VirtualBox Devices -> USB; otherwise /dev/video0 will not exist.
set -u
OUT="${1:-/tmp/opencode/av-test}"
mkdir -p "$OUT"
ok()  { printf 'ok    %s\n' "$*"; }
bad() { printf 'FAIL  %s\n' "$*"; }
warn(){ printf 'WARN  %s\n' "$*"; }

echo "== kernel =="
uname -r
echo "cmdline: $(cat /proc/cmdline)"

echo
echo "== microphone =="
arecord -l 2>&1 | sed 's/^/      /'
if arecord -D default -f S16_LE -c2 -r48000 -d3 "$OUT/mic.wav" >/dev/null 2>&1; then
    ok "3 s capture from default source"
else
    bad "capture from default source"
fi
python3 - "$OUT/mic.wav" <<'EOF'
import sys, wave, math, struct, os
f = sys.argv[1]
if not os.path.exists(f):
    print('FAIL  no recording produced'); raise SystemExit(1)
w = wave.open(f, 'rb'); n = w.getnframes()
d = w.readframes(n); s = struct.unpack('<%dh' % (len(d)//2), d)
pk = max(map(abs, s)) if s else 0
rms = math.sqrt(sum(x*x for x in s)/len(s)) if s else 0
print(f'      frames={n} peak={pk} rms={rms:.1f}')
if pk < 32:
    print('WARN  capture is silent: enable "Audio Input" in the VM audio '
          'settings and check the host microphone (guest path is fine)')
else:
    print('ok    microphone signal present')
EOF

echo
echo "== webcam =="
lsusb 2>/dev/null | sed 's/^/      /'
echo
for f in /dev/video*; do [ -e "$f" ] && echo "      $f"; done
if ls /dev/video* >/dev/null 2>&1; then
    ok "video device nodes present"
    if command -v v4l2-ctl >/dev/null 2>&1; then
        v4l2-ctl --list-devices 2>&1 | sed 's/^/      /'
        for f in /dev/video*; do
            echo "      -- $f formats --"
            v4l2-ctl -d "$f" --list-formats-ext 2>&1 | head -12 | sed 's/^/      /'
        done
    else
        warn "v4l2-ctl not installed (apt install v4l-utils for format details)"
    fi
else
    warn "no /dev/video*: attach a host webcam through VirtualBox Devices -> USB"
fi
for m in uvcvideo videodev; do
    if modinfo "$m" >/dev/null 2>&1; then ok "module $m available"; else bad "module $m missing"; fi
done
grep -q '^uvcvideo ' <(lsmod) 2>/dev/null && ok "uvcvideo loaded" || warn "uvcvideo not loaded (needs hardware)"

echo
echo "results saved in $OUT"
