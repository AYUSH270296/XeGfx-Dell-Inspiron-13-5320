#!/bin/bash
# Builds XeGfx.kext on this Mac (Command Line Tools only, no Xcode). Changes nothing outside ~/xegfx-build.
# Usage: bash build-on-mac.sh            -> result in ~/xegfx-build/repo/out/XeGfx.kext
set -euo pipefail
BR=${BR:-inspiron-build-test}
B="$HOME/xegfx-build"; mkdir -p "$B"; cd "$B"
echo "== 1/4 tools"; xcode-select -p; xcrun clang --version | head -1; python3 --version
pega() { u=$1; d=$2; c=$3; shift 3
  if [ "$(git -C "$d" rev-parse HEAD 2>/dev/null)" = "$c" ]; then echo "  ok $(basename "$d")"; return; fi
  rm -rf "$d"; git init -q "$d"; git -C "$d" remote add origin "$u"
  [ $# -gt 0 ] && git -C "$d" sparse-checkout set "$@"
  git -C "$d" fetch -q --depth 1 --filter=blob:none origin "$c"; git -C "$d" checkout -q FETCH_HEAD; echo "  got $(basename "$d")"; }
echo "== 2/4 driver source ($BR)"
if [ -d repo/.git ]; then git -C repo fetch -q --depth 1 origin "$BR" && git -C repo checkout -q -B "$BR" FETCH_HEAD
else git clone -q --depth 1 -b "$BR" https://github.com/AYUSH270296/XeGfx-Dell-Inspiron-13-5320 repo; fi
git -C repo log --oneline -1
echo "== 3/4 pinned sources (first run downloads a few hundred MB)"
S="$B/xe-src"; mkdir -p "$S/linux-firmware"
pega https://github.com/freebsd/drm-kmod.git "$S/drm-kmod" c16de0f9fa84f70b9551f69fde837a7f3a73c0e9
pega https://github.com/freebsd/freebsd-src.git "$S/freebsd" d2145e9b96448da34d3cfede24c509af6d830c92 sys
pega https://github.com/watchthelight-labs/WTLKcAbi.git "$B/kcabi" 99808a2dcd645b971eaa19a65ca9e94682892ddb
if [ ! -f "$S/linux-firmware/adlp_guc_70.bin" ]; then
  FW="$B/fw"; rm -rf "$FW"; git init -q "$FW"; git -C "$FW" remote add origin https://gitlab.com/kernel-firmware/linux-firmware.git
  git -C "$FW" sparse-checkout set --no-cone /i915/tgl_guc_70.bin /i915/tgl_guc_70.1.1.bin /i915/adlp_guc_70.bin /i915/mtl_guc_70.bin /i915/tgl_huc.bin /LICENSES/LICENSE.i915
  git -C "$FW" fetch -q --depth 1 --filter=blob:none origin 69bc1ab24120d05e10f9a223f7ef49a517d0cbf1; git -C "$FW" checkout -q FETCH_HEAD
  cp "$FW"/i915/*.bin "$FW/LICENSES/LICENSE.i915" "$S/linux-firmware/"; echo "  got firmware"
else echo "  ok firmware"; fi
echo "== 4/4 build (low priority, 4 jobs; takes a while)"
export XEGFX_SRC="$S" XEGFX_KCABI="$B/kcabi" XEGFX_JOBS=${XEGFX_JOBS:-4}
export SDKROOT=$(xcrun --sdk macosx --show-sdk-path); echo "  SDK $SDKROOT"
mkdir -p repo/out
nice -n 10 bash repo/build/build_xegfx.sh 2>&1 | tee repo/out/build.log
ls -la repo/out/XeGfx.kext/Contents/MacOS/ && echo "BUILD OK: $B/repo/out/XeGfx.kext"
