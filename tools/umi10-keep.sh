#!/bin/bash
# Kaliyon Ka Chaman (untagged WAV) -> Apple Lossless copy with the info of UMI-10 (Vol 3) and the WAV's own cover (the CD's if it has none). The WAV is left alone.
set -euo pipefail
O=${O:-$HOME/Music/Converted}; L="$HOME/.music-prep"; T="$O/Kaliyon Ka Chaman.m4a"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; mkdir -p "$O"
WAV=$(find "$HOME/Music/Music" "${SRC:-/Volumes/MACINST/New folder}" -type f -iname "*Kaliyo*.wav" ! -name '.*' 2>/dev/null | head -1 || true)
[ -n "$WAV" ] || { echo "STOP: no Kaliyon .wav found"; exit 1; }
[ -d "$L/mutagen" ] || python3 -m pip install -q --disable-pip-version-check --target "$L" mutagen==1.47.0
if command -v afconvert >/dev/null; then afconvert -f m4af -d alac "$WAV" "$W/n.m4a"; else ffmpeg -v error -y -i "$WAV" -c:a alac "$W/n.m4a"; fi
cat > "$W/t.py" <<'PY'
import os, sys
from mutagen.mp4 import MP4, MP4Cover
p, c, wav = sys.argv[1:]; m = MP4(p)
if m.tags is None: m.add_tags()
for k, v in (('\xa9nam', 'Kaliyon Ka Chaman (Remix)'), ('\xa9ART', 'Shashwati'), ('\xa9alb', 'UMI-10 (Vol 3)'), ('aART', 'Harry Anand'), ('\xa9gen', 'Bollywood'), ('\xa9day', '2002')): m[k] = [v]
m['trkn'] = [(1, 10)]
d = open(c, 'rb').read() if os.path.exists(c) else b''
ok = d[:3] == b'\xff\xd8\xff' or d[:4] == b'\x89PNG'
if ok: m['covr'] = [MP4Cover(d, MP4Cover.FORMAT_PNG if d[:4] == b'\x89PNG' else MP4Cover.FORMAT_JPEG)]
m.save(); s = int(m.info.length)
print('from:', os.path.basename(wav))
print('OK  Kaliyon Ka Chaman (Remix) | Shashwati | UMI-10 (Vol 3) | 2002 | %d:%02d' % (s // 60, s % 60))
print('cover: added' if ok else 'cover: NOT DOWNLOADED, everything else is done')
PY
cat > "$W/own.py" <<'PY'
import sys
from mutagen.wave import WAVE
t = WAVE(sys.argv[1]).tags; a = t.getall('APIC') if t else []
if not a: sys.exit(1)
a = max(a, key=lambda x: (x.type == 3, len(x.data))); open(sys.argv[2], 'wb').write(a.data)
PY
if PYTHONPATH="$L" python3 "$W/own.py" "$WAV" "$W/c.jpg"; then echo "cover: your own, from the WAV"
else echo "no cover inside the WAV, getting the CD's"
get() { curl -fsSL -A "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)" --connect-timeout 20 --max-time 90 "$1" -o "$W/c.jpg"; }
get "https://i.discogs.com/wzmb27nCPgzlQfa-VqPDfLJzNTI4Np2K8LQ8kG0BB2M/rs:fit/g:sm/q:90/h:600/w:586/czM6Ly9kaXNjb2dz/LWRhdGFiYXNlLWlt/YWdlcy9SLTEzNTMy/OTA3LTE1NTkzMjMx/MTYtMzkxNy5qcGVn.jpeg" || rm -f "$W/c.jpg"
fi
PYTHONPATH="$L" python3 "$W/t.py" "$W/n.m4a" "$W/c.jpg" "$WAV"
mv -f "$W/n.m4a" "$T"
[ "$(uname)" != Darwin ] || open -a Music "$T"
