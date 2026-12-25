#!/bin/bash
# A name for the passes that turn a shader module into its lowered form: the text between the <lower-passes> marks of nvmtl_vk.c and
# the three headers included there. build_plugin.sh gives it to the plugin, which names the copies on disk by it.
# Use: lower_passes.sh <folder of the plugin's sources>
set -euo pipefail
cd "$1"
T=$(sed -n '/^\/\/ <lower-passes>/,/^\/\/ <\/lower-passes>/p' nvmtl_vk.c)
[ "$(grep -cE '^// </?lower-passes>' <<< "$T")" = 2 ] || { echo "the <lower-passes> marks in nvmtl_vk.c are not where they should be" >&2; exit 5; }
{ printf '%s\n' "$T"; cat nvmtl_physical_bounds.h nvmtl_independent_helpers.h nvmtl_readonly_metadata.h; } | shasum -a 256 | cut -c1-32
