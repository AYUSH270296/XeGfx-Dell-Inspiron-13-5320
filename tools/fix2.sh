#!/bin/bash
# Songs the Music app refuses (Opus, Dolby Digital Plus): stereo AAC copies with the same tags, opened in Music.
# bash fix2.sh [song file names]   (default: the two that were missing)
set -euo pipefail
export D="${D:-/Volumes/MACINST/New folder/}" O="${O:-$HOME/Music/Converted/}"; L="$HOME/.music-prep"
[ -d "$D" ] || { echo "STOP: folder not found: $D"; exit 1; }
[ $# -gt 0 ] || set -- "Lonely Driving.m4a" "STRANGER THAN HEAVEN.m4a"
[ -d "$L/mutagen" ] || python3 -m pip install -q --disable-pip-version-check --target "$L" mutagen==1.47.0
[ -d "$L/imageio_ffmpeg" ] || { echo "getting ffmpeg (about 25 MB)"; python3 -m pip install -q --disable-pip-version-check --target "$L" imageio-ffmpeg==0.6.0; }
PYTHONPATH="$L" python3 - "$@" <<'PY'
import os, subprocess as s, sys
from mutagen.mp4 import MP4
from imageio_ffmpeg import get_ffmpeg_exe
d, o = os.environ['D'], os.environ['O']; os.makedirs(o, exist_ok=True)
for n in sys.argv[1:]:
    r = s.run([get_ffmpeg_exe(), '-v', 'error', '-y', '-i', os.path.join(d, n), '-map', '0:a:0', '-ac', '2', '-c:a', 'aac', '-b:a', '256k', '-f', 'ipod', os.path.join(o, n)], capture_output=True, text=True)
    if r.returncode: print('FAILED', n, r.stderr[-300:]); continue
    a, b = MP4(os.path.join(d, n)), MP4(os.path.join(o, n))
    if b.tags is None: b.add_tags()
    b.tags.update(a.tags or {}); b.save()
    if sys.platform == 'darwin': s.run(['open', '-a', 'Music', os.path.join(o, n)])
    print('OK', n, round(b.info.length), 's of', round(a.info.length))
PY
