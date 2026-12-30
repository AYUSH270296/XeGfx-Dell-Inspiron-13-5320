#!/bin/bash
# An untagged WAV: lists the releases Apple's search knows, takes the info and cover of the one picked, makes an Apple Lossless copy with them.
# bash kaliyon.sh ["search words"]
set -euo pipefail
NAME=${NAME:-Kaliyon}; Q=${1:-Kaliyon Ka Chaman UMI 10}; O=${O:-$HOME/Music/Converted}; L="$HOME/.music-prep"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; mkdir -p "$O"
WAV=$(find "$HOME/Music/Music" "${SRC:-/Volumes/MACINST/New folder}" -type f -iname "*$NAME*.wav" ! -name '.*' 2>/dev/null | head -1 || true)
[ -n "$WAV" ] || { echo "STOP: no $NAME .wav found"; exit 1; }
[ -d "$L/mutagen" ] || python3 -m pip install -q --disable-pip-version-check --target "$L" mutagen==1.47.0
n=0; for c in IN US; do for t in "$Q" "Kaliyon Ka Chaman"; do n=$((n+1))
  curl -fsSL -G --connect-timeout 20 --max-time 60 "https://itunes.apple.com/search" --data-urlencode "term=$t" -d entity=song -d limit=100 -d country=$c -o "$W/$n.json" || echo "  (one search gave no answer)"; done; done
cat > "$W/t.py" <<'PY'
import glob, json, os, sys
from mutagen import File
w, wav, step = sys.argv[1:4]; dur = File(wav).info.length
if step == 'list':
    seen, r = set(), []
    for f in sorted(glob.glob(w + '/*.json')):
        for x in json.load(open(f, encoding='utf-8')).get('results', []):
            if 'kaliyo' in x.get('trackName', '').lower().replace(' ', '') and x.get('trackId') not in seen: seen.add(x['trackId']); r.append(x)
    umi = lambda x: any(k in x.get('collectionName', '').lower().replace('-', '').replace(' ', '').replace('.', '') for k in ('umi10', 'umg10'))
    r.sort(key=lambda x: (not umi(x), abs(x.get('trackTimeMillis', 0) / 1000 - dur))); r = r[:12]
    json.dump(r, open(w + '/list', 'w'))
    print('Your file: %d:%02d  %s' % (dur // 60, dur % 60, os.path.basename(wav)))
    for i, x in enumerate(r, 1):
        s = x.get('trackTimeMillis', 0) // 1000
        print('%2d) %d:%02d  %s | %s | %s (%s)%s' % (i, s // 60, s % 60, x['trackName'], x.get('artistName', ''), x.get('collectionName', ''), x.get('releaseDate', '')[:4], '  <- same length' if abs(s - dur) < 3 else ''))
    sys.exit(0 if r else 3)
x = json.load(open(w + '/list'))[int(sys.argv[4]) - 1]
if step == 'art': print(x['artworkUrl100'].replace('100x100', '1000x1000')); sys.exit()
from mutagen.mp4 import MP4, MP4Cover
m = MP4(sys.argv[5])
if m.tags is None: m.add_tags()
for k, v in (('\xa9nam', x['trackName']), ('\xa9ART', x.get('artistName')), ('\xa9alb', x.get('collectionName')), ('aART', x.get('collectionArtistName')), ('\xa9gen', x.get('primaryGenreName')), ('\xa9day', x.get('releaseDate', '')[:4])):
    if v: m[k] = [v]
m['trkn'] = [(x.get('trackNumber', 0), x.get('trackCount', 0))]; m['disk'] = [(x.get('discNumber', 0), x.get('discCount', 0))]
d = open(w + '/c.jpg', 'rb').read(); m['covr'] = [MP4Cover(d, MP4Cover.FORMAT_PNG if d[:4] == b'\x89PNG' else MP4Cover.FORMAT_JPEG)]
m.save(); print('OK', x['trackName'], '|', x.get('artistName'), '|', x.get('collectionName'))
PY
P() { PYTHONPATH="$L" python3 "$W/t.py" "$W" "$WAV" "$@"; }
P list || { echo "NOT FOUND in Apple's search"; exit 1; }
read -r -p "Type the number of the right one (or just Return to stop): " k; case "$k" in ''|*[!0-9]*|0) echo "stopped, nothing changed"; exit;; esac
U=$(P art "$k"); curl -fsSL --max-time 60 "$U" -o "$W/c.jpg"
T="$O/Kaliyon Ka Chaman.m4a"
if command -v afconvert >/dev/null; then afconvert -f m4af -d alac "$WAV" "$T"; else ffmpeg -v error -y -i "$WAV" -c:a alac "$T"; fi
P tag "$k" "$T"; [ "$(uname)" != Darwin ] || open -a Music "$T"
