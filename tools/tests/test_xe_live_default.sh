#!/bin/bash
# xe-live, with the plugin's own code: without the file, or with an empty one, the switches that are on by default; with it, its numbers and nothing else; a file that may not be looked at gives none.
set -eu; cd "$(dirname "$0")/../.."; T=$(mktemp -d); trap 'chmod -R u+rwx "$T"; rm -rf "$T"' EXIT; mkdir "$T/d"
sed -n '/^#define NVMTL_XE_LIVE_DEFAULT/,/^unsigned nvmtl_xe_live_second/p' plugin/NVMTLObjects.m > "$T/c.h"; sed -n '/^unsigned nvmtl_xe_live_second/,/^}/p' plugin/NVMTLObjects.m | tail -n +2 >> "$T/c.h"
[ "$(grep -c '"/Library/GPUBundles/nvmtl-xe/xe-live"' "$T/c.h")" = 3 ] || { echo "the code moved: look at the sed lines"; exit 1; }
sed -i '' "s#/Library/GPUBundles/nvmtl-xe/xe-live#$T/d/xe-live#" "$T/c.h"
cat > "$T/t.c" <<'C'
#include <errno.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#define nvlog(...) ((void)0)
static _Atomic int gXeLiveLazy;
#include "c.h"
int main(void) { const unsigned b = nvmtl_xe_live2_raw(); printf("%u %u %u\n", nvmtl_xe_live_raw(), b, nvmtl_xe_live_second()); return 0; }
C
clang -O1 -Wall -Wno-unused-function -I"$T" "$T/t.c" -o "$T/t"
n=0; ve() { r=$("$T/t"); [ "$r" = "$2" ] && { echo "ok $1"; } || { echo "FAIL $1: $r, not $2"; n=1; }; }
ve "no file: the defaults" "1981833728 65306625 65306625"
: > "$T/d/xe-live"; ve "an empty file: the defaults" "1981833728 65306625 65306625"
echo "# nothing here" > "$T/d/xe-live"; ve "no number in it: the defaults" "1981833728 65306625 65306625"
echo 0 > "$T/d/xe-live"; ve "a 0 turns all of them off" "0 0 0"
echo 1981833728 > "$T/d/xe-live"; ve "one number: the second is 0" "1981833728 0 0"
echo "512 32769" > "$T/d/xe-live"; ve "two numbers, as written" "512 32769 32769"
chmod 000 "$T/d"; ve "a file that may not be looked at: none" "0 0 0"
exit $n
