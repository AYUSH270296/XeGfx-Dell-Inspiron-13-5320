#!/bin/bash
# Apple-style OpenCore menu (OpenCanopy) and OpenCore as the first firmware boot entry.
# Changes only EFI/OC on the EFI partition. Backup: config-before-picker.plist. Undo: bash pretty-boot.sh undo
set -euo pipefail
OCVER=1.0.8; RES=c97da35bc2e0f3905c70a99c9e0ff22435cbf0a7
ESP=${ESP:-/Volumes/ESP}; SUDO=${SUDO-sudo}
[ -d "$ESP/EFI/OC" ] || $SUDO diskutil mount disk0s1
OC="$ESP/EFI/OC"; C="$OC/config.plist"
[ -f "$C" ] || { echo "STOP: $C not found, nothing changed"; exit 1; }
if [ "${1:-}" = undo ]; then
  $SUDO cp "$OC/config-before-picker.plist" "$C" && echo "UNDONE: the old menu is back"; exit; fi
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
echo "== 1/4 OpenCore $OCVER"
K=
for v in DEBUG RELEASE; do   # OpenCanopy has to be of the same kind as the installed OpenCore
  curl -fL --progress-bar -o "$W/oc.zip" "https://github.com/acidanthera/OpenCorePkg/releases/download/$OCVER/OpenCore-$OCVER-$v.zip"
  rm -rf "$W/oc"; unzip -q "$W/oc.zip" X64/EFI/OC/Drivers/OpenCanopy.efi X64/EFI/OC/OpenCore.efi 'Utilities/ocvalidate/*' -d "$W/oc"
  if cmp -s "$W/oc/X64/EFI/OC/OpenCore.efi" "$OC/OpenCore.efi"; then K=$v; break; fi
done
[ -n "$K" ] || { echo "STOP: the installed OpenCore is neither official $OCVER build, nothing changed"; shasum "$OC/OpenCore.efi"; exit 1; }
echo "  installed: $K"
echo "== 2/4 artwork"
git init -q "$W/res"; git -C "$W/res" remote add origin https://github.com/acidanthera/OcBinaryData.git
git -C "$W/res" sparse-checkout set Resources/Image Resources/Font Resources/Label
git -C "$W/res" fetch -q --depth 1 --filter=blob:none origin "$RES"; git -C "$W/res" checkout -q FETCH_HEAD
[ -f "$W/res/Resources/Image/Acidanthera/GoldenGate/Cursor.icns" ] || { echo "STOP: artwork incomplete, nothing changed"; exit 1; }
echo "== 3/4 new config"
python3 - "$C" "$W/config.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as f: p = plistlib.load(f)
if not p['Kernel']['Quirks']['DisableIoMapper']: sys.exit('STOP: DisableIoMapper is off: not the working config, nothing changed')
b = p['Misc']['Boot']
b.update(PickerMode='External', PickerVariant='Acidanthera\\GoldenGate', PickerAttributes=b['PickerAttributes'] | 0x91,
         ShowPicker=True, Timeout=5, HideAuxiliary=True, LauncherOption='Full', LauncherPath='Default')
d = p['UEFI']['Drivers']
if not any(x['Path'] == 'OpenCanopy.efi' for x in d):
    n = dict(d[0]); n.update(Path='OpenCanopy.efi', Enabled=True, Arguments='', Comment='', LoadEarly=False); d.append(n)
for x in d:
    if x['Path'] == 'OpenCanopy.efi': x['Enabled'] = True
v = p['NVRAM']['Add']['7C436110-AB2A-4BBB-A880-FE41995C9F82']
v['boot-args'] = ' '.join(a for a in v['boot-args'].split() if a != '-v')
with open(sys.argv[2], 'wb') as f: plistlib.dump(p, f, sort_keys=False)
PY
V="$W/oc/Utilities/ocvalidate/ocvalidate"; [ "$(uname)" = Darwin ] || V="$V.linux"; chmod +x "$V"
"$V" "$W/config.plist" | tail -3; "$V" "$W/config.plist" >/dev/null || { echo "STOP: the new config is not valid, nothing changed"; exit 1; }
echo "== 4/4 copy"
$SUDO cp "$C" "$OC/config-before-picker.plist"
$SUDO mkdir -p "$OC/Resources"
$SUDO cp -R "$W/res/Resources/Image" "$W/res/Resources/Font" "$W/res/Resources/Label" "$OC/Resources/"
$SUDO cp "$W/oc/X64/EFI/OC/Drivers/OpenCanopy.efi" "$OC/Drivers/"
cmp "$W/oc/X64/EFI/OC/Drivers/OpenCanopy.efi" "$OC/Drivers/OpenCanopy.efi"
$SUDO cp "$W/config.plist" "$C"; cmp "$W/config.plist" "$C"; sync
echo "PICKER OK: restart to see it. Undo: bash ~/pretty-boot.sh undo"
