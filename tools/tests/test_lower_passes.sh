#!/bin/bash
# The copies of lowered shaders on disk are named by the text of the passes that make them (build/lower_passes.sh). That is right only
# while the text holds all of them: this fails when the marked part of nvmtl_vk.c, or one of its headers, uses something from outside
# that is not known to leave the result alone. Then the name against changes in and out of the passes. No GPU, nothing compiled.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); P="$HERE/../../plugin"; N="$HERE/../../build/lower_passes.sh"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; R=0
ok() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; R=1; fi; }
cat > "$T/outside.py" <<'P'
import re, sys
d = sys.argv[1]
s = open(d + '/nvmtl_vk.c').read()
span = s[s.index('// <lower-passes>'):s.index('// </lower-passes>')]
for h in ('nvmtl_physical_bounds.h', 'nvmtl_independent_helpers.h', 'nvmtl_readonly_metadata.h'):
    assert '#include "%s"' % h in span, h + ' is not included inside the marks'
    span += open(d + '/' + h).read()
inc = set(re.findall(r'#include "([^"]+)"', span)) - {'nvmtl_physical_bounds.h', 'nvmtl_independent_helpers.h', 'nvmtl_readonly_metadata.h'}
span = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', re.sub(r'//[^\n]*|/\*.*?\*/', '', span, flags=re.S))
used = set(re.findall(r'\b(?:nvmtl|xlate|nvk|pvk|vk|g)_\w+', span))
here = set(re.findall(r'^(?:static|_Static)[^;={]*?\b(\w+)\s*\([^;]*?\)\s*\{', span, flags=re.M)) | set(re.findall(r'_Atomic unsigned long long ([^;]+);', span))
here = {n.strip() for x in here for n in x.split(',')} | set(re.findall(r'#define\s+(\w+)', span)) | set(re.findall(r'typedef struct \w*\s*\{.*?\}\s*(\w+);', span, flags=re.S))
known = {
    'nvmtl_table_ubo',                                               # a mode, in the name of the copy
    'xlate_lower', 'xlate_lower_ex', 'xlate_to_uniform', 'xlate_free', 'nvmtl_xlate_ready',   # the translator, whose build is in the name
    'nvmtl_translator_uuid_tag', 'nvmtl_spvcache_path_digest',       # the name itself
    'nvmtl_cache_read', 'nvmtl_cache_write', 'nvmtl_cache_touch', 'nvmtl_cache_io',           # the file, checked whole when read
}
left = sorted((used - here - known) | inc)
print('uses from outside, not known: ' + ' '.join(left) if left else 'nothing unknown', '(%d names of its own, %d known)' % (len(used & here), len(used & known)))
sys.exit(bool(left))
P
python3 -I "$T/outside.py" "$P"; ok $? "the passes use nothing from outside that could change a module"
copy() { mkdir "$T/$1"; cp "$P/nvmtl_vk.c" "$P/nvmtl_physical_bounds.h" "$P/nvmtl_independent_helpers.h" "$P/nvmtl_readonly_metadata.h" "$T/$1/"; }
WAS=$("$N" "$P"); [ ${#WAS} = 32 ]; ok $? "the passes have a name: $WAS"
copy out; printf '\nstatic int elsewhere;\n' >> "$T/out/nvmtl_vk.c"; [ "$("$N" "$T/out")" = "$WAS" ]; ok $? "a change elsewhere in the plugin keeps the copies"
copy in; sed -i '' 's/w\[i + 3\] == 640) tid/w[i + 3] == 641) tid/' "$T/in/nvmtl_vk.c"; ! cmp -s "$P/nvmtl_vk.c" "$T/in/nvmtl_vk.c" && [ "$("$N" "$T/in")" != "$WAS" ]; ok $? "a change in a pass makes them again"
for h in nvmtl_physical_bounds nvmtl_independent_helpers nvmtl_readonly_metadata; do
    copy "$h"; echo '/* x */' >> "$T/$h/$h.h"; [ "$("$N" "$T/$h")" != "$WAS" ]; ok $? "a change in $h.h makes them again"; done
copy call; sed -i '' 's/^static NSData \*nvmtl_address_shader_g0(const void \*data, size_t len, uint32_t flags, uint32_t \*info) {/&  nvmtl_other_pass(data);/' "$T/call/nvmtl_vk.c"
! python3 -I "$T/outside.py" "$T/call" > /dev/null; ok $? "planted: a pass that lives outside the marks is noticed"
copy mark; sed -i '' '/^\/\/ <\/lower-passes>/d' "$T/mark/nvmtl_vk.c"; ! "$N" "$T/mark" > /dev/null 2>&1; ok $? "planted: a lost mark stops the build"
exit $R
