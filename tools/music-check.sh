#!/bin/bash
# Covers and lyrics of every song, read only: ~/Music/Music, and the FLAC originals. Timed lyrics are also saved as .lrc files.
set -euo pipefail
LIB=${LIB:-$HOME/Music/Music}; SRC=${SRC:-/Volumes/MACINST/New folder}; REP=${REP:-$HOME/Desktop/music-check.txt}; LRC=${LRC:-$HOME/Music/Timed lyrics}
L="$HOME/.music-prep"; [ -d "$L/mutagen" ] || python3 -m pip install -q --disable-pip-version-check --target "$L" mutagen==1.47.0
PYTHONPATH="$L" python3 - "$LIB" "$SRC" "$REP" "$LRC" <<'PY'
import os, re, sys
from mutagen import File
from mutagen.flac import FLAC
from mutagen.mp4 import MP4
lib, src, rep, lrc = sys.argv[1:]
STAMP = re.compile(r'(?m)^\s*\[\d+:\d+(?:[.:]\d+)?\]')
def pic_ok(d): return d[:4] == b'\x89PNG' or d[:2] == b'\xff\xd8'
def look(f):
    t = f.tags
    if isinstance(f, FLAC):
        return [p.data for p in f.pictures], [v for k in ('lyrics', 'syncedlyrics', 'unsyncedlyrics') for v in (f.get(k) or [])], False
    if t is None: return [], [], False
    if isinstance(f, MP4):
        free = [bytes(v).decode('utf-8', 'replace') for k, x in t.items() if k.startswith('----') and 'lyric' in k.lower() for v in x]
        return [bytes(c) for c in t.get('covr', [])], [str(x) for x in t.get('\xa9lyr', [])] + free, False
    ks = list(t.keys())
    txt = [t[k].text for k in ks if k.startswith('USLT')] + [str(t[k]) for k in ks if k.startswith('TXXX') and 'lyric' in k.lower()]
    return [t[k].data for k in ks if k.startswith('APIC')], txt, any(k.startswith('SYLT') for k in ks)
R = {k: [] for k in ('No cover', 'Cover in a format Music cannot show', 'Timed lyrics', 'Plain lyrics', 'No lyrics', 'Unreadable')}
files = [os.path.join(d, n) for d, _, ns in os.walk(lib) for n in ns if not n.startswith('.') and n.lower().endswith(('.m4a', '.mp3', '.wav', '.aif', '.aiff', '.m4p'))]
if os.path.isdir(src): files += [os.path.join(src, n) for n in os.listdir(src) if n.lower().endswith('.flac') and not n.startswith('.')]
else: print('MACINST folder not found: FLAC originals not checked')
saved = 0; done = set()
for p in sorted(files, key=lambda x: os.path.basename(x).lower()):
    n = os.path.basename(p)
    try: f = File(p); pics, txt, sylt = look(f)
    except Exception: R['Unreadable'].append(n); continue
    if not any(pics): R['No cover'].append(n)
    elif not any(pic_ok(d) for d in pics): R['Cover in a format Music cannot show'].append(n)
    txt = [x.replace('\r\n', '\n').replace('\r', '\n') for x in txt if x.strip()]; timed = [x for x in txt if len(STAMP.findall(x)) >= 3]
    if timed:
        os.makedirs(lrc, exist_ok=True)
        q = os.path.join(lrc, os.path.splitext(n)[0] + '.lrc'); i = 2
        while q in done: q = os.path.join(lrc, '%s (%d).lrc' % (os.path.splitext(n)[0], i)); i += 1
        done.add(q)
        with open(q, 'w', encoding='utf-8') as h: h.write(timed[0])
        saved += 1
    R['Timed lyrics' if timed or sylt else 'Plain lyrics' if txt else 'No lyrics'].append(n)
print('%-38s %d' % ('Songs checked', len(files)))
for k, v in R.items(): print('%-38s %d' % (k, len(v)))
print('%-38s %d' % ('Timed lyrics saved as .lrc', saved))
with open(rep, 'w', encoding='utf-8') as h:
    for k, v in R.items(): h.write('== %s: %d\n%s\n\n' % (k, len(v), '\n'.join('  ' + x for x in v)))
print('Names are in', rep)
PY
