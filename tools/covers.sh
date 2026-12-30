#!/bin/bash
# Finds the album cover of songs without one through Apple's public iTunes search, and puts it on the song in the Music app.
set -euo pipefail
one() { # song name in Music | words in its artist, or empty | search | title has to contain | artist has to contain | album has to contain
  local j="$W/r.json" pic u
  curl -fsSL -G --connect-timeout 20 --max-time 60 "https://itunes.apple.com/search" --data-urlencode "term=$3" -d entity=song -d limit=50 -d country="${CC:-US}" -o "$j" || { echo "FAILED $1: no answer from the search"; return; }
  u=$(python3 "$W/pick.py" "$j" "$4" "$5" "$6")
  [ -n "$u" ] || { echo "NOT FOUND $1"; return; }
  pic="$OUT/$1 cover.jpg"; curl -fsSL --max-time 60 "$u" -o "$pic" || { echo "FAILED $1: cover not downloaded"; return; }
  [ "$(uname)" = Darwin ] || { echo "saved $pic"; return; }
  osascript - "$1" "$2" "$pic" <<'AS' || echo "Music did not take it: drag \"$pic\" into the song's Artwork tab"
on run {n, a, p}
	tell application "Music"
		if a is "" then
			set l to (every track of library playlist 1 whose name contains n)
		else
			set l to (every track of library playlist 1 whose name contains n and artist contains a)
		end if
		if (count of l) is 0 then return "NOT IN MUSIC " & n
		set d to (read (POSIX file p) as picture)
		repeat with t in l
			set data of artwork 1 of t to d
		end repeat
		return "OK " & n & ": " & (count of l) & " song(s), covers now: " & (count of artworks of item 1 of l)
	end tell
end run
AS
}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; OUT=${OUT:-$HOME/Desktop}
cat > "$W/pick.py" <<'PY'
import json, sys
f, t, a, l = sys.argv[1:]
for r in json.load(open(f, encoding='utf-8')).get('results', []):
    g = lambda k: str(r.get(k, '')).lower()
    if t.lower() in g('trackName') and a.lower() in g('artistName') and l.lower() in g('collectionName') and r.get('artworkUrl100'):
        sys.stderr.write('  found: %s - %s (%s)\n' % (r.get('artistName'), r.get('collectionName'), r['trackName']))
        print(r['artworkUrl100'].replace('100x100', '1000x1000')); break
PY
one "Palette" "IU" "IU Palette G-DRAGON" "palette" "iu" "palette"
one "Chaleya" "" "Chaleya Jawan Arijit Singh Anirudh" "chaleya" "" "jawan"
