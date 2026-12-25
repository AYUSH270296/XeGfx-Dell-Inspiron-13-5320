#!/bin/bash
# Which kernels must run with SIMD groups of 32 (plugin/xg_subgroup.h), on modules made here, cut short and damaged. No GPU.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
"${CC:-/usr/bin/clang}" -O1 -g -Wall -Wextra -fsanitize=address,undefined -I"$HERE/../../plugin" "$HERE/host/xg_subgroup_test.c" -o "$T/t"; "$T/t" "$@"
