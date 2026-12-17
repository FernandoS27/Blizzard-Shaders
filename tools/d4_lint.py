#!/usr/bin/env python3
"""Find the numbers the Diablo IV module should name (d4_shaders/, all but types/).

    python tools/d4_lint.py [--files] [--rule R] [--strict] [path ...]

Rules:
  texture    a texture read by its slot number (`tex86`) outside a named alias
  texcoord   an interpolant read by number (`i.texcoord12()`) outside a UV layout (a
             struct named ...Layout or ...Uvs); vertex graphs and nodes, roots and
             interfaces route interpolants by number, so they are not counted
  row        a constant-buffer row read by number (`gActor[59].x`)
  bits       a float written as its bits (`asfloat(0x...)`) outside a named constant
  float      a float literal outside a named constant; 0, 0.5, 1 and 2 are allowed, and
             a textbook formula's coefficients on a line marked `// formula`
  switch     a material switch or option compared with a bare number (`== 1.0`,
             `mat(X) > 0.5` instead of `matOn(X)`); a line that compares a value, not a
             switch, says so in a comment holding `not a switch`

Prints a count per rule (and per file with --files); --strict exits 1 while any is left.
It reads text only, so it takes under a second and needs no compiler.
"""

from __future__ import annotations

import argparse
import collections
import re
import sys
from pathlib import Path

MODULE = Path(__file__).resolve().parent.parent / 'd4_shaders'
ROWS = r'g(?:Static|Other|Actor|Common|Appearance|Lights|MatTex|Frame|Pass)'
RULES = {
    'texture': re.compile(r'\btex\d+\b'),
    'texcoord': re.compile(r'\.texcoord\d+\(|\btexcoord\(\s*\w+\s*,\s*\d+'),
    'row': re.compile(r'\b%s\[\s*\d+\s*\]' % ROWS),
    'bits': re.compile(r'\basfloat\(\s*0x'),
    'float': re.compile(r'(?<![\w.])(\d+\.\d*(?:e[-+]?\d+)?|\.\d+|\d+e[-+]?\d+)f?(?![\w.])'),
    'switch': re.compile(r'(?:==|!=)\s*-?\d+\.\d*(?![\w.])|(?<![\w.])\d+\.\d*\s*(?:==|!=)'
                         r'|\bmat\(\s*\w+\s*\)\s*[<>]=?\s*0\.5\b'),
}
ALLOWED_FLOATS = {0.0, 0.5, 1.0, 2.0}
CONSTANT = re.compile(r'^\s*(?:public\s+)?(?:static\s+const|const\s+static|let)\b|^\s*#define\b')
ALIAS = re.compile(r'\bproperty\b.*\{\s*get\s*\{\s*return\s+tex\d+\s*;')


def blank_comments(t: str) -> str:
    t = re.sub(r'/\*.*?\*/', lambda m: re.sub(r'[^\n]', ' ', m.group()), t, flags=re.S)
    return re.sub(r'//[^\n]*', '', t)


def layouts(code: str) -> list:
    """Line ranges of the structs that are UV layouts (their name says Layout or Uvs)."""
    out = []
    for m in re.finditer(r'\bstruct\s+(\w+)[^;{]*\{', code):
        if not re.search(r'Layout|Uvs', m.group(1)):
            continue
        d, j = 1, m.end()
        while d and j < len(code):
            d += code[j] == '{'
            d -= code[j] == '}'
            j += 1
        out.append((code.count('\n', 0, m.start()), code.count('\n', 0, j)))
    return out


def lint(path: Path, rel: str) -> list:
    text = path.read_text('utf-8')
    raw = text.split('\n')
    code = blank_comments(text)
    vertex_or_root = rel.startswith(('graphs/vertex/', 'nodes/vertex/', 'roots/', 'interfaces/'))
    spans = layouts(code)
    found = []
    for n, line in enumerate(code.split('\n')):
        if not line.strip():
            continue
        constant = bool(CONSTANT.match(line))
        for rule, pat in RULES.items():
            for m in pat.finditer(line):
                if rule == 'switch' and 'not a switch' in raw[n]:
                    continue
                if rule == 'float' and '// formula' in raw[n]:
                    continue
                if rule == 'texture' and ALIAS.search(line):
                    continue
                if rule == 'texcoord' and (vertex_or_root or any(a <= n <= b for a, b in spans)):
                    continue
                if rule in ('bits', 'float') and constant:
                    continue
                if rule == 'float':
                    try:
                        if float(m.group(1).rstrip('f')) in ALLOWED_FLOATS:
                            continue
                    except ValueError:
                        pass
                found.append((rule, n + 1, m.group(0).strip()))
    return found


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('paths', nargs='*')
    ap.add_argument('--files', action='store_true', help='count per file too')
    ap.add_argument('--rule', action='append', choices=sorted(RULES), help='only these rules; list each place')
    ap.add_argument('--strict', action='store_true', help='exit 1 while anything is left')
    ap.add_argument('--module', type=Path, default=MODULE)
    a = ap.parse_args()
    files = []
    for p in a.paths:
        # a path relative to the module, a file or a folder
        q = Path(p) if Path(p).exists() else a.module / p
        files += sorted(q.rglob('*.slang')) if q.is_dir() else [q]
    files = files or sorted(a.module.rglob('*.slang'))
    total, per_file = collections.Counter(), {}
    for f in files:
        rel = f.resolve().relative_to(a.module.resolve()).as_posix()
        if rel.startswith('types/'):
            continue
        hits = [h for h in lint(f, rel) if not a.rule or h[0] in a.rule]
        if hits:
            per_file[rel] = hits
            total.update(r for r, _, _ in hits)
            if a.rule:
                for rule, n, what in hits:
                    print('%s:%d: %s %s' % (rel, n, rule, what))
    if a.files:
        for rel, hits in sorted(per_file.items(), key=lambda kv: -len(kv[1])):
            c = collections.Counter(r for r, _, _ in hits)
            print('%5d  %-48s %s' % (len(hits), rel, ' '.join('%s=%d' % kv for kv in sorted(c.items()))))
    for rule in RULES:
        print('%-9s %5d' % (rule, total[rule]))
    print('%-9s %5d' % ('total', sum(total.values())))
    return 1 if a.strict and total else 0


if __name__ == '__main__':
    sys.exit(main())
