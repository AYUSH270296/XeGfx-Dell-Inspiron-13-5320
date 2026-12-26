#!/bin/sh
set -eu
cd "$(dirname "$0")"
bin=$(mktemp "${TMPDIR:-/tmp}/xifb-hidpi13.XXXXXX")
trap 'unlink "$bin"' EXIT
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror host/xifb_hidpi13_test.cpp -o "$bin"
"$bin"
