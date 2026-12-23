#!/usr/bin/env python3
"""Freeze the Diablo IV permutation SET into ``d4_perms/`` and check it (D0).

A **slot** is one distinct retail program (identical DXIL bytes) inside one
bundle (stage x domain). Every in-scope permutation of every shader that
``d4_shaders.json`` places in a root of that bundle belongs to exactly one
slot. Slots are ordered by their program id.

The game draws every pass of a shader that belongs to no ShaderFX, each in its
own layer. Those after pass 0 are the census's ``later`` rows, and
``d4_shaders.json`` places each by its own name, ``<shader>/pass<n>``: one in
the depth pre-pass's layer in the ``prepass`` domain, one in the G-buffer's in
``gbuffer``, any other in ``forward``.

A particle shader on the G-buffer's layer is the ``gbuffer_particle`` domain's:
its vertex is the record the CPU builds, as a forward particle's is, so its
programs live apart from the meshes' slots.

A shader on a decal layer is the ``decal`` domain's: laid over the lit scene
(layer 3) or over the G-buffer (layer 15), most of them through a box whose
values sit in a buffer of their own (b11).

The programs are read from the install, never stored: Flakes'
``D4ShaderAtlas`` writes a census of them to a scratch folder
(``tools/d4_shader_atlas/atlas.py`` in Flakes), and this tool reads that
census. The manifest holds names, registers and numbers only.

    python tools/d4_perm_manifest.py --census <dir>           # (re)write d4_perms/
    python tools/d4_perm_manifest.py --census <dir> --check   # D0: set bijection, manifest not stale
    python tools/d4_perm_manifest.py --census <dir> --seed    # d4_shaders.json from the atlas's roots.json

``--census`` defaults to ``$D4_CENSUS``.
"""

from __future__ import annotations

import argparse
import collections
import json
import os
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / 'd4_perms'
CONFIG = REPO / 'd4_shaders.json'
GBUFFER = ('actor', 'environment', 'layered')
#: The G-buffer's render layer, and the depth pre-pass's; any other draws forward.
GBUFFER_LAYER = 14
PREPASS_LAYER = 20
#: The decals' layers: over the lit scene, and over the G-buffer.
DECAL_LAYERS = (3, 15)
STAGES = ('vs', 'ps', 'cs')
#: The domains a material of any family draws in.
ANY_MATERIAL = ('forward', 'prepass', 'decal')


def in_scope(domain: str, shader: dict, perm: dict) -> bool:
    """A forward, decal or pre-pass permutation is in scope when a material draws it; any
    other when a G-buffer family's material does, or when it is the frame's."""
    if domain in ANY_MATERIAL:
        return any(perm['materials'].values())
    return shader['frame'] or any(f in GBUFFER for f in perm['materials'])


def materials_of(domain: str, perm: dict) -> int:
    return sum(n for f, n in perm['materials'].items() if domain in ANY_MATERIAL or f in GBUFFER)


def domain_of(shader: dict) -> str:
    return 'frame' if shader['frame'] else 'gbuffer'


def off_gbuffer_domain(layer: int) -> str:
    """The domain of a shader off the G-buffer's meshes, by its layer."""
    return 'decal' if layer in DECAL_LAYERS else 'gbuffer_particle' if layer == GBUFFER_LAYER else 'forward'


def later_domain(row: dict) -> str:
    return {PREPASS_LAYER: 'prepass', GBUFFER_LAYER: 'gbuffer'}.get(row['layer'], off_gbuffer_domain(row['layer']))


DOMAINS = ('gbuffer', 'frame', 'prepass', 'forward', 'gbuffer_particle', 'decal')
#: The domains placed root by root, which the in-scope check leaves out.
PLACED_BY_ROOT = ('forward', 'gbuffer_particle', 'decal')


def passes_of(census: dict):
    """(domain, pass, shader row) for every pass the manifest covers. A shader is also its
    layer's: the forward domain's, the G-buffer particles' or the decals'."""
    for s in census['shaders']:
        yield domain_of(s), 0, s
        if not s['frame']:
            yield off_gbuffer_domain(s['layer']), 0, s
    for s in census['later']:
        yield later_domain(s), s['pass'], s


def params_key(shader: str, pass_: int) -> str:
    """A pass's name in d4_shaders.json and _params.json: the shader's, then /pass<n>
    past pass 0."""
    return shader if not pass_ else '%s/pass%d' % (shader, pass_)


def load_census(d: Path) -> tuple[dict, dict]:
    census = json.loads((d / 'census.json').read_text('utf-8'))
    rows = json.loads((d / 'rows.json').read_text('utf-8')) if (d / 'rows.json').exists() else {}
    return census, rows


def seed(d: Path) -> None:
    """d4_shaders.json from the atlas's measured roots: the shaders each root holds."""
    census, _ = load_census(d)
    roots = json.loads((d / 'roots.json').read_text('utf-8'))
    frame = {s['name'] for s in census['shaders'] if s['frame']}
    cfg = {'_comment': 'Diablo IV shader bundles: stage x domain. A root is one slang entry; its subfamilies are '
                       'the shaders (SNO names) whose in-scope pass-0 programs it reproduces. Roots were measured '
                       'by tools/d4_shader_atlas/atlas.py in Flakes (shared code); slot counts are distinct '
                       'retail programs, checked by tools/d4_perm_manifest.py --check. Roots under _deferred '
                       'belong to a later milestone. See D4_EXACT_SHADERS_PLAN.md in Flakes.',
           'build': census['build'], 'gbuffer': {}, 'frame': {}, '_deferred': {}}
    for stage in STAGES:
        for root, r in roots.get(stage, {}).items():
            if r['scope'] != 'in':
                cfg['_deferred'].setdefault(r['scope'], {}).setdefault(stage, {})[root] = sorted(r['shaders'])
                continue
            domain = 'frame' if set(r['shaders']) <= frame else 'gbuffer'
            b = cfg[domain].setdefault(stage, {'bls_name': 'd4_%s.bls' % domain, 'slots': 0, 'roots': {}})
            b['roots'][root] = sorted(r['shaders'])
            b['slots'] += len(r['programs'])
    CONFIG.write_text(json.dumps(cfg, indent=1) + '\n', 'utf-8')
    print('wrote', CONFIG)


def build(census: dict, rows: dict, cfg: dict) -> dict:
    """{bundle id: [slot, ...]}: each placed shader's in-scope programs, one slot per program."""
    placed = {}  # (domain, stage, shader) -> root
    for domain in DOMAINS:
        for stage, b in cfg.get(domain, {}).items():
            for root, shaders in b['roots'].items():
                for name in shaders:
                    placed[(domain, stage, name)] = root
    progs = census['programs']
    by = collections.defaultdict(lambda: collections.defaultdict(list))  # bid -> program -> rows
    for domain, pass_, s in passes_of(census):
        for q, p in enumerate(s['perms']):
            if not in_scope(domain, s, p):
                continue
            for k, stage in enumerate(STAGES):
                h = p['programs'][k]
                root = placed.get((domain, stage, params_key(s['name'], pass_)))
                if not h or root is None:
                    continue
                row = {'shader': s['name'], 'perm': q, 'flags': p['flags'],
                       'materials': materials_of(domain, p),
                       'textures': p['slots'][k] if k < 2 else []}
                if pass_:
                    row['pass'] = pass_
                if domain == 'decal' and stage == 'ps':
                    # The texture slot each UV set of the decal's buffer is for, and the
                    # engine's sampler at each s-register.
                    row['uvs'], row['samplers'] = p.get('uvs', []), p.get('samplers', [])
                by['%s_%s' % (stage, domain)][h].append((root, row))
    out = {}
    for bid in sorted(by):
        slots = []
        for h in sorted(by[bid]):
            members = by[bid][h]
            g = progs[h]
            r = dict(rows.get(h, {}))
            order = r.pop('_order', {})
            slots.append({
                'slot': len(slots),
                'roots': sorted({r for r, _ in members}),
                'program': h,
                # The first row names the slot's parameters and translator: a pass 0 where there is one.
                'retail': sorted((row for _, row in members),
                                 key=lambda r: (r.get('pass', 0), r['shader'], r['perm'])),
                'measured': {
                    'transport': g['osg'] if bid.startswith('vs') else g['isg'],
                    'streams' if bid.startswith('vs') else 'outputs': g['isg'] if bid.startswith('vs') else g['osg'],
                    'resources': g['resources'],
                    'rows': r,
                    'order': order,
                    'features': g['features'],
                },
            })
        out[bid] = slots
    return out


def params_of(census: dict, manifest: dict) -> dict:
    """{shader: {'scalars': [...], 'vectors': [...]}}: the names of the values each
    placed shader's pass reads, in CBCommon order (scalars from float 40, vectors
    from row 36)."""
    placed = {params_key(r['shader'], r.get('pass', 0)) for slots in manifest.values() for s in slots
              for r in s['retail']}
    return {params_key(s['name'], pass_): {'scalars': [v[0] for v in s.get('scalars', [])],
                                           'vectors': [v[0] for v in s.get('vectors', [])]}
            for _, pass_, s in passes_of(census) if params_key(s['name'], pass_) in placed}


def write(manifest: dict, params: dict) -> None:
    OUT.mkdir(exist_ok=True)
    for old in OUT.glob('*.json'):
        old.unlink()
    index = {'hash': {}, 'slots': {}}
    for bid, slots in manifest.items():
        (OUT / ('%s.json' % bid)).write_text(json.dumps(slots, indent=1) + '\n', 'utf-8')
        for s in slots:
            for r in s['retail']:
                key = '%s/%d' % (params_key(r['shader'], r.get('pass', 0)), r['perm'])
                index['hash'][key] = index['hash'].get(key, []) + [[bid, s['slot']]]
            index['slots']['%s/%d' % (bid, s['slot'])] = sorted({r['shader'] for r in s['retail']})
    (OUT / '_index.json').write_text(json.dumps(index, indent=1, sort_keys=True) + '\n', 'utf-8')
    (OUT / '_params.json').write_text(json.dumps(params, indent=1, sort_keys=True) + '\n', 'utf-8')


def check(census: dict, manifest: dict, cfg: dict) -> list:
    problems = []
    if cfg.get('build') != census['build']:
        problems.append('d4_shaders.json is for build %s, the census for %s' % (cfg.get('build'), census['build']))
    names = {(d, params_key(s['name'], p)) for d, p, s in passes_of(census)}
    deferred = {(stage, n) for scope in cfg.get('_deferred', {}).values()
                for stage, roots in scope.items() for shaders in roots.values() for n in shaders}
    seen = collections.Counter()
    for domain in DOMAINS:
        for stage, b in cfg.get(domain, {}).items():
            for root, shaders in b['roots'].items():
                for n in shaders:
                    seen[(domain, stage, n)] += 1
                    if (domain, n) not in names:
                        problems.append('%s %s root %s: no %s shader %r in the census' % (domain, stage, root, domain, n))
            bid = '%s_%s' % (stage, domain)
            got = len(manifest.get(bid, []))
            if got != b['slots']:
                problems.append('%s: %d slots, d4_shaders.json says %d' % (bid, got, b['slots']))
    problems += ['%s %s %s: placed in %d roots' % (d, stage, n, k) for (d, stage, n), k in seen.items() if k > 1]
    # Every in-scope program of every pass is placed or deferred. The domains placed root
    # by root (D4_VFX_PLAN.md in Flakes) are exempt; a G-buffer shader placed among the
    # particles is placed.
    for domain, pass_, s in passes_of(census):
        if domain in PLACED_BY_ROOT:
            continue
        name = params_key(s['name'], pass_)
        for p in s['perms']:
            if not in_scope(domain, s, p):
                continue
            for k, stage in enumerate(STAGES):
                if (p['programs'][k] and (domain, stage, name) not in seen
                        and (domain != 'gbuffer' or ('gbuffer_particle', stage, name) not in seen)
                        and (stage, name) not in deferred):
                    problems.append('%s %s %s: in scope, placed nowhere' % (domain, stage, name))
                    break
    for bid, slots in manifest.items():
        for s in slots:
            if len(s['roots']) != 1:
                problems.append('%s slot %d: one program spans roots %s -- regroup' % (bid, s['slot'], s['roots']))
    # The manifest on disk is this build's.
    for bid, slots in manifest.items():
        path = OUT / ('%s.json' % bid)
        if not path.exists() or json.loads(path.read_text('utf-8')) != json.loads(json.dumps(slots)):
            problems.append('d4_perms/%s.json is stale: rewrite it' % bid)
    on_disk = {p.stem for p in OUT.glob('*.json') if not p.stem.startswith('_')}
    problems += ['d4_perms/%s.json: no such bundle' % b for b in sorted(on_disk - set(manifest))]
    return problems


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--census', type=Path, default=os.environ.get('D4_CENSUS'))
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--seed', action='store_true')
    a = ap.parse_args()
    if not a.census:
        ap.error('no census: pass --census <dir> or set D4_CENSUS')
    if a.seed:
        seed(a.census)
    census, rows = load_census(a.census)
    cfg = json.loads(CONFIG.read_text('utf-8'))
    manifest = build(census, rows, cfg)
    if a.check:
        problems = check(census, manifest, cfg)
        for p in problems[:50]:
            print('FAIL', p)
        n = sum(len(v) for v in manifest.values())
        print('%s: %d bundles, %d slots' % ('D0 FAILED' if problems else 'D0 ok', len(manifest), n))
        return 1 if problems else 0
    write(manifest, params_of(census, manifest))
    for bid, slots in manifest.items():
        print('%-12s %4d slots' % (bid, len(slots)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
