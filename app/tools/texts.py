#!/usr/bin/env python3
# The app's texts, by their English one: python3 -I tools/texts.py [lang/zh-Hans.strings] lists what a translation still lacks, ready to fill in.
#   --check: only fails, on a text no longer in the app, one repeated, or one whose %@ (what the app puts in it) do not match.
import glob, os, re, sys
def literal(s, i):
    """The Swift or .strings literal at s[i]: its text, with each \\(...) as %@, and where it ends."""
    i += 1; out = []
    while s[i] != '"':
        if s[i] != '\\': out.append(s[i]); i += 1; continue
        if s[i + 1] != '(': out.append({'n': '\n', 't': '\t'}.get(s[i + 1], s[i + 1])); i += 2; continue
        i += 2; depth = 1; out.append('%@')
        while depth:
            if s[i] == '"': i = literal(s, i)[1]; continue
            depth += (s[i] == '(') - (s[i] == ')'); i += 1
    return ''.join(out), i + 1
def app_texts(root):
    r = {}
    for f in sorted(glob.glob(os.path.join(root, 'Sources/*.swift'))):
        s = open(f, encoding='utf-8').read()
        for m in re.finditer(r'(?<!\w)(?:L|Loc|EFIError)\(\s*(?=")', s):
            pt, i = literal(s, m.end()); n = re.compile(r'\s*,\s*(?=")').match(s, i)
            if n: r.setdefault(literal(s, n.end())[0], (os.path.basename(f), pt))
            elif m[0][0] != 'L' or m[0][1] == '(' or s[i:].lstrip()[:1] == ',': sys.exit(f'{f}: the English of "{pt[:60]}" is not a plain literal')
    return r
def translation(f):
    r, twice, s = {}, [], open(f, encoding='utf-8').read()
    for m in re.finditer(r'^(?=")', s, re.M):
        k, i = literal(s, m.end()); v = literal(s, s.index('"', i))[0]
        if k in r: twice.append(k)
        r[k] = v
    return r, twice
def holes(k): return len(re.findall(r'%(?:\d+\$)?@', k))
def fits(k, v):   # %@ in order, or every one numbered, each once
    n = re.findall(r'%(\d+)\$@', v)
    return holes(k) == holes(v) and (not n or sorted(map(int, n)) == list(range(1, holes(k) + 1)))
def quoted(s): return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'
if __name__ == '__main__':
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'); a = [x for x in sys.argv[1:] if x != '--check']
    app = app_texts(root); t, twice = translation(a[0] if a else os.path.join(root, 'lang/zh-Hans.strings'))
    bad = ['not in the app any more: ' + k for k in t if k not in app] + ['repeated: ' + k for k in twice] + ['%@ do not match: ' + k for k, v in t.items() if v and not fits(k, v)]
    miss = [k for k in app if not t.get(k)]
    if '--check' in sys.argv:
        print('\n'.join(bad)) if bad else print(f'{len(app) - len(miss)} of {len(app)} texts translated'); sys.exit(bool(bad))
    print('// Texts of XeGfx Setup still without a translation: fill in the right side.\n// %@ is what the app puts there (a name, a number, a path): keep each one. To change their order, number them: %2$@ ... %1$@.')
    last = ''
    for k in sorted(miss, key=lambda k: app[k][0]):
        if app[k][0] != last: last = app[k][0]; print(f'\n// {last}')
        print(f'{quoted(k)} = "";')
