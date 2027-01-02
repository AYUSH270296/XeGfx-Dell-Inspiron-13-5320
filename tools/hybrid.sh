#!/bin/bash
# Adds IntelHybridCores (real P and E cores) to OpenCore, with a backup.   bash hybrid.sh        bash hybrid.sh undo
set -euo pipefail
ESP=${ESP:-/Volumes/ESP}; SUDO=${SUDO-sudo}
[ -d "$ESP/EFI/OC" ] || $SUDO diskutil mount disk0s1
OC="$ESP/EFI/OC"; C="$OC/config.plist"; B="$OC/config-before-hybrid.plist"
[ -f "$C" ] || { echo "STOP: no config.plist in $OC. Nothing changed."; exit 1; }
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
cat > "$W/e.py" <<'PY'
import plistlib, sys
src, dst, what = sys.argv[1:]
c = plistlib.load(open(src, 'rb')); add = c['Kernel']['Add']
name = 'IntelHybridCores.kext'
add[:] = [k for k in add if k['BundlePath'] != name]
if what == 'add':
    if any('CpuTopologyRebuild' in k['BundlePath'] and k.get('Enabled') for k in add): sys.exit('STOP: CpuTopologyRebuild is on. Nothing changed.')
    i = [n for n, k in enumerate(add) if k['BundlePath'] == 'Lilu.kext' and k.get('Enabled')]
    if not i: sys.exit('STOP: Lilu is not enabled in config.plist. Nothing changed.')
    add.insert(i[0] + 1, dict(Arch='x86_64', BundlePath=name, Comment='Real P and E cores', Enabled=True, ExecutablePath='Contents/MacOS/IntelHybridCores', MaxKernel='25.99.99', MinKernel='25.0.0', PlistPath='Contents/Info.plist'))
plistlib.dump(c, open(dst, 'wb'), sort_keys=False)
PY
if [ "${1:-}" = undo ]; then
  python3 "$W/e.py" "$C" "$W/config.plist" remove
  $SUDO cp "$W/config.plist" "$C"; sync; echo "UNDONE: add-on removed from config.plist. Restart."; exit 0
fi
Z=IntelHybridCores-0.5.2-macOS-26.7.3-25G342.zip
curl -fsSL --connect-timeout 30 "https://raw.githubusercontent.com/rodgod-rr/IntelHybridCores/1ed43c8eafe1a5bff82ec8bd3e13c7da4320a4e9/dist/$Z" -o "$W/$Z"
echo "16f5f58c5fb73b6a75628164254f47cdc507a80b4fe3c890f7112ef9dfe6f05f  $W/$Z" | shasum -a 256 -c - >/dev/null || { echo "STOP: download damaged. Nothing changed."; exit 1; }
unzip -q "$W/$Z" -d "$W/k"
python3 "$W/e.py" "$C" "$W/config.plist" add
[ -f "$B" ] || $SUDO cp "$C" "$B"
$SUDO rm -rf "$OC/Kexts/IntelHybridCores.kext"
$SUDO cp -R "$W/k/IntelHybridCores.kext" "$OC/Kexts/"
$SUDO cp "$W/config.plist" "$C"; sync
echo "DONE: add-on installed. Backup: config-before-hybrid.plist"
echo "Graphics driver version: $(cat /Library/XeGfx-G15/VERSAO 2>/dev/null || echo unknown)"
