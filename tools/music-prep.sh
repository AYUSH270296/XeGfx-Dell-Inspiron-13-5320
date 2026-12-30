#!/bin/bash
# Checks the tags of exported songs and makes tagged Apple Lossless copies of the FLAC ones. The originals are only read.
# bash music-prep.sh ["/Volumes/MACINST/New folder"]
set -euo pipefail
SRC=${1:-/Volumes/MACINST/New folder}; OUT=${OUT:-$HOME/Music/Converted}; REP=${REP:-$HOME/Desktop/music-report.txt}
[ -d "$SRC" ] || { echo "STOP: folder not found: $SRC"; exit 1; }
L="$HOME/.music-prep"; [ -d "$L/mutagen" ] || python3 -m pip install -q --disable-pip-version-check --target "$L" mutagen==1.47.0
PYTHONPATH="$L" python3 - "$SRC" "$OUT" "$REP" <<'PY'
import os, re, shutil, subprocess, sys, tempfile
from mutagen import File
from mutagen.flac import FLAC
from mutagen.mp4 import MP4, MP4Cover
src, out, rep = sys.argv[1:]
MP4K = dict(title='\xa9nam', artist='\xa9ART', album='\xa9alb', cover='covr')
ID3K = dict(title='TIT2', artist='TPE1', album='TALB', cover='APIC')
def tags(f):
    if isinstance(f, FLAC):
        return {k: bool(f.pictures if k == 'cover' else f.get(k)) for k in MP4K}
    t = f.tags or {}
    if isinstance(f, MP4): return {k: bool(t.get(v)) for k, v in MP4K.items()}
    return {k: any(str(x).startswith(v) and (k == 'cover' or str(t[x]).strip()) for x in t.keys()) for k, v in ID3K.items()}
def kind(d):
    return 'png' if d[:4] == b'\x89PNG' else 'jpeg' if d[:2] == b'\xff\xd8' else 'webp' if d[8:12] == b'WEBP' else 'other'
def cover(f):   # MP4 takes only JPEG and PNG: anything else is made a JPEG
    for x in sorted(f.pictures, key=lambda x: x.type != 3):
        k = kind(x.data)
        if k in ('png', 'jpeg'): return x.data, k, k
        with tempfile.TemporaryDirectory() as t:
            a, b = t + '/a.' + (k if k != 'other' else 'img'), t + '/b.jpg'
            with open(a, 'wb') as h: h.write(x.data)
            cmd = ['sips', '-s', 'format', 'jpeg', a, '--out', b] if shutil.which('sips') else ['ffmpeg', '-v', 'error', '-i', a, b]
            subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if os.path.exists(b):
                with open(b, 'rb') as h: return h.read(), 'jpeg', k + ' -> jpeg'
    return None, None, 'NONE (%d pictures)' % len(f.pictures)
def convert(p, dst):
    tmp = dst + '.part.m4a'
    cmd = ['afconvert', '-f', 'm4af', '-d', 'alac', p, tmp] if shutil.which('afconvert') else ['ffmpeg', '-v', 'error', '-y', '-i', p, '-vn', '-map_metadata', '-1', '-c:a', 'alac', tmp]
    subprocess.run(cmd, check=True)
    f, m = FLAC(p), MP4(tmp)
    if m.tags is None: m.add_tags()
    for a, b in dict(title='\xa9nam', artist='\xa9ART', album='\xa9alb', albumartist='aART', genre='\xa9gen', date='\xa9day', composer='\xa9wrt', comment='\xa9cmt', lyrics='\xa9lyr').items():
        if f.get(a): m[b] = f[a]
    for a, t, b in (('tracknumber', 'tracktotal', 'trkn'), ('discnumber', 'disctotal', 'disk')):
        try:
            n, _, tot = (f.get(a) or ['0'])[0].partition('/')
            if int(n): m[b] = [(int(n), int(tot or (f.get(t) or ['0'])[0]))]
        except ValueError: pass
    if m.get('\xa9lyr'):   # plain text: Music shows the [mm:ss.xx] stamps of synced lyrics as they are
        l = re.sub(r'(?m)^(\[\d+:\d+(\.\d+)?\][ \t]*)+', '', m['\xa9lyr'][0]); m['\xa9lyr'] = [re.sub(r'(?m)^\[[a-z]+:.*\]\s*\n?', '', l)]
    data, k, how = cover(f)
    if data: m['covr'] = [MP4Cover(data, MP4Cover.FORMAT_PNG if k == 'png' else MP4Cover.FORMAT_JPEG)]
    print('  %-18s %s' % ('cover ' + how, os.path.basename(p)))
    m.save(); os.replace(tmp, dst)
names = sorted(n for n in os.listdir(src) if not n.startswith('.') and os.path.isfile(os.path.join(src, n)))
miss = {k: [] for k in MP4K}; bad, prot, conv, fail, full = [], [], [], [], 0
for n in names:
    p = os.path.join(src, n)
    try: f = File(p)
    except Exception: f = None
    if f is None: bad.append(n); continue
    if isinstance(f, MP4) and str(getattr(f.info, 'codec', '')).startswith('drm'): prot.append(n)
    t = tags(f); full += all(t.values())
    for k in t:
        if not t[k]: miss[k].append(n)
    if isinstance(f, FLAC):
        dst = os.path.join(out, n[:-5] + '.m4a'); os.makedirs(out, exist_ok=True)
        try:
            convert(p, dst)
            conv.append(n)
        except Exception as e: fail.append('%s (%s)' % (n, e))
S = [('Songs checked', names), ('No title', miss['title']), ('No artist', miss['artist']), ('No album', miss['album']), ('No cover', miss['cover']),
     ('Protected', prot), ('Unreadable', bad), ('FLAC converted', conv), ('FLAC failed', fail)]
print('%-16s %d' % ('Complete tags', full))
for a, b in S: print('%-16s %d' % (a, len(b)))
with open(rep, 'w', encoding='utf-8') as h:
    for a, b in S[1:]: h.write('== %s: %d\n%s\n\n' % (a, len(b), '\n'.join('  ' + x for x in b)))
print('Names are in', rep)
PY
