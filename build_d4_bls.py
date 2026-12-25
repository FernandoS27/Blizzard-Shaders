#!/usr/bin/env python3
"""Pack the Diablo IV engine target (tools/d4_flakes.py) into WhiteoutFlakes' bundles.

One bundle per (game bundle, backend), whose permutation i is manifest slot i
(d4_perms/<bundle>.json); a slot that is not ported, not built, or that the
backend cannot run is a null permutation, and the engine draws it with route
A. ``d4_flakes_slots.json`` beside the bundles lists every ported slot: its game
program (the FNV-1a 64 of its DXIL, the census's id), what it reads, and the
backends it is packed for (schema in its ``_schema``).

Metal packs the ``.metallib`` macOS linked beside each ``.metal``
(tools/metal_compile_libs.py). ``--target flakes-metal`` packs it alone, with
``d4_flakes_slots.metal.json``, its bundles' own record; a run without
``.metallib``s takes Metal's slots from that record while they still match, so
bundles linked on macOS (.github/workflows/build-d4-metal-bls.yml) join the
manifest of any host.

Reads:  d4_slang_out/flakes-<api>/<bundle>/slot_<n>.<ext>   (compile_all_d4.py --target flakes)
Writes: bls_out_d4_flakes/shaders/<pixel|vertex>/<dx_6_0|spv_1_3|wgsl_1_0|metal>/<domain>.bls
        bls_out_d4_flakes/d4_flakes_slots.json  (Metal alone: d4_flakes_slots.metal.json)

Usage:
  python build_d4_bls.py [--bundle vs_gbuffer --bundle ps_gbuffer] [--target flakes-metal] [--verify]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent
sys.path.insert(0, str(REPO))
sys.path.insert(0, str(REPO / 'tools'))
import build_d3_bls as D3B                 # noqa: E402
import compile_all_d4 as CA                # noqa: E402
import d4_flakes as F                      # noqa: E402
import d4_shaders_cfg as C                 # noqa: E402

FLAKES_ROOT = REPO / 'bls_out_d4_flakes'
STAGE_DIR = {'vs': 'vertex', 'ps': 'pixel'}
BUNDLES = ['vs_gbuffer', 'ps_gbuffer', 'vs_frame', 'ps_frame', 'cs_frame', 'vs_prepass', 'ps_prepass',
           'vs_forward', 'ps_forward', 'vs_gbuffer_particle', 'ps_gbuffer_particle', 'vs_decal', 'ps_decal']

SCHEMA = (
    'WhiteoutFlakes engine target of d4_shaders (D4_TARGET_FLAKES). bundles[<bundle>]: stage, slot count, '
    'and per target the .bls (relative to this file) whose permutation i is slot i; a null permutation '
    'means route A. slots[]: one per ported slot -- bundle, stage, slot, program (FNV-1a 64 of the game '
    'DXIL, lowercase hex), backends (targets it is packed for), unsupported ({target: reason}), '
    'textures / samplers (the game registers bound, either stage). Vertex slots: bones (reads the bone '
    'stream), instance (reads the instance rows, gInstance), mesh_uvs (vat_rigid: TEXCOORD2/3 are the '
    'mesh\'s uv2/uv3, a stream of their own). Pixel slots: targets (render targets written). A compute '
    'slot (stage cs) is built as a pixel program drawn once per slice of its volume, in <domain>_cs.bls.')

BINDINGS = {
    'd3d': 'CBs b0 D4FrameCB (113 rows), b1 D4DrawCB (531), b2 D4PoseCB (768) per stage; texture tN / '
           'sampler sN at the game register; interpolants as the game declares them',
    'vulkan': 'set 0 CBs (VS b, PS 16+b), set 1 textures (VS t, PS 16+t for t0-t15, 36+(t-16) for '
              't16-t19), set 2 samplers (VS s, PS 16+s); vertex input locations 0-7 (route A record, '
              'then bone indices / weights); interpolant location = game register',
    'webgpu': 'group 0 CBs (VS b, PS 4+b), group 1 textures (VS t, PS 12+t), group 2 samplers (VS s, '
              'PS 12+s); locations as Vulkan',
    'metal': 'per stage: CBs [[buffer(b)]], textures [[texture(t)]] / samplers [[sampler(s)]] at the '
             'game register (0-15); interpolants [[user(D4REG_<register>)]]',
}


def bundle_path(bid: str, api: str) -> Path:
    stage, domain = bid.split('_', 1)
    if stage == 'cs':   # the engine draws a compute slot (d4_flakes.PIXEL_FOR_COMPUTE)
        stage, domain = 'ps', domain + '_cs'
    return FLAKES_ROOT / 'shaders' / STAGE_DIR[stage] / api / ('%s.bls' % domain)


def module_sources() -> list:
    return list(C.MODULE_DIR.rglob('*.slang')) + list(C.MODULE_DIR.rglob('*.slangh'))


def module_mtime() -> float:
    return max(p.stat().st_mtime for p in module_sources() + [REPO / 'tools' / 'd4_flakes.py'])


def module_digest() -> str:
    """The module source's digest, the same on every host."""
    h = hashlib.sha1()
    for name, p in sorted((p.relative_to(C.MODULE_DIR).as_posix(), p) for p in module_sources()):
        h.update(name.encode('utf-8') + p.read_bytes().replace(b'\r\n', b'\n'))
    return h.hexdigest()


def blobs_for(bid: str, target: str, slots: list, records: dict, newest: float) -> list:
    """The bundle's blobs in slot order (None = null), noting each slot's backend."""
    stage = bid.split('_', 1)[0]
    out = []
    for s in slots:
        rec = records.get((bid, s['slot']))
        if rec is None:
            out.append(None)
            continue
        why = F.unsupported(s, C.spec_of(bid, s), target, stage)
        p = CA.out_path(target, bid, s['slot'])
        if why is None:
            if not p.exists():
                why = 'not built (compile failed)' if p.with_suffix('.err').exists() else 'not built'
            elif p.stat().st_mtime < newest:
                raise SystemExit('%s is older than the module source -- recompile' % p)
        if why is None and target == 'flakes-metal':
            lib = p.with_suffix('.metallib')
            if not lib.exists() or lib.stat().st_mtime < p.stat().st_mtime:
                why = 'not linked (tools/metal_compile_libs.py on macOS)'
            else:
                p = lib
        if why is not None:
            rec['unsupported'][target] = why
            out.append(None)
            continue
        out.append(p.read_bytes())
        rec['backends'].append(target)
    return out


METAL_RECORD = FLAKES_ROOT / 'd4_flakes_slots.metal.json'
METAL_SCHEMA = (
    'The flakes-metal bundles beside it, as the macOS run that linked them packed them (build_d4_bls.py). '
    'bundles[<bundle>]: slot count, file, and the digest of the module source it was compiled from. slots[]: '
    'bundle, slot, program, key (digest of the spec the slot was compiled from), and why, where the slot is '
    'null. A run that does not pack Metal takes a slot from here while bundle, slot, program and key match.')


def metal_key(bid: str, slot: dict) -> str | None:
    """Digest of the spec a slot's Metal build is compiled from (None: Metal cannot run it)."""
    stage, spec = bid.split('_', 1)[0], C.spec_of(bid, slot)
    if F.unsupported(slot, spec, 'flakes-metal', stage):
        return None
    spec, extra = F.engine_spec(slot, spec, 'flakes-metal', stage)
    return hashlib.sha1(repr((spec.entry, spec.specialize, spec.defines, extra)).encode('utf-8')).hexdigest()


def write_metal_record(slots: dict, records: dict, files: dict):
    old = json.loads(METAL_RECORD.read_text('utf-8')) if METAL_RECORD.exists() else {'bundles': {}, 'slots': []}
    module = module_digest()
    out = {'_schema': METAL_SCHEMA,
           'bundles': {**old['bundles'], **{b: {'slots': len(ss), 'file': files[b]['flakes-metal'], 'module': module}
                                            for b, ss in slots.items()}},
           'slots': [r for r in old['slots'] if r['bundle'] not in slots]}
    for bid, ss in slots.items():
        for s in ss:
            rec = records.get((bid, s['slot']))
            if rec is None:
                continue
            r = {'bundle': bid, 'slot': s['slot'], 'program': rec['program'], 'key': metal_key(bid, s)}
            if 'flakes-metal' in rec['unsupported']:
                r['why'] = rec['unsupported']['flakes-metal']
            out['slots'].append(r)
    METAL_RECORD.write_text(json.dumps(out, indent=1) + '\n', 'utf-8')
    print('  metal record -> %s' % METAL_RECORD.relative_to(REPO))


def carry_metal_record(slots: dict, records: dict, files: dict):
    """Metal's slots from its bundles' own record, for a run that does not pack Metal."""
    if not METAL_RECORD.exists():
        return
    old = json.loads(METAL_RECORD.read_text('utf-8'))
    have = {(r['bundle'], r['slot']): r for r in old['slots']}
    module, edited = module_digest(), []
    for bid, ss in slots.items():
        b = old['bundles'].get(bid)
        if b is None or b['slots'] != len(ss) or not (FLAKES_ROOT / b['file']).exists():
            continue
        files[bid]['flakes-metal'] = b['file']
        live = 0
        for s in ss:
            rec, r = records.get((bid, s['slot'])), have.get((bid, s['slot']))
            if rec is None:
                continue
            if r is None or r['program'] != rec['program'] or r['key'] != metal_key(bid, s):
                rec['unsupported']['flakes-metal'] = 'stale Metal build (relink on macOS)'
            elif 'why' in r:
                rec['unsupported']['flakes-metal'] = r['why']
            else:
                rec['backends'].append('flakes-metal')
                live += 1
        edited += [bid] if b['module'] != module else []
        print('  %-13s %-10s <- %s  (%d/%d slots)' % ('flakes-metal', bid, METAL_RECORD.relative_to(REPO),
                                                      live, len(ss)))
    if edited:
        # The key covers a slot's spec, not the source: a changed constant layout would go unseen.
        print('WARNING: the module source changed since macOS linked the Metal bundles of %s' % ', '.join(edited))


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bundle', action='append', default=[])
    ap.add_argument('--target', default='flakes', choices=['flakes', 'flakes-metal'],
                    help='flakes (every backend, and the manifest), or Metal alone, with its record')
    ap.add_argument('--verify', action='store_true', help='read every written bundle back')
    a = ap.parse_args(argv)
    bids = a.bundle or BUNDLES
    linked = any((CA.OUT_ROOT / 'flakes-metal').glob('*/slot_*.metallib'))
    if a.target == 'flakes-metal' and not linked:
        ap.error('no .metallib under %s (tools/metal_compile_libs.py on macOS)' % (CA.OUT_ROOT / 'flakes-metal'))
    targets = [t for t in F.TARGETS if (linked if t == 'flakes-metal' else a.target == 'flakes')]
    newest = module_mtime()
    slots = {bid: json.loads((C.PERMS / ('%s.json' % bid)).read_text('utf-8')) for bid in bids}
    records = {}
    for bid in bids:
        for s in slots[bid]:
            if C.spec_of(bid, s) is not None:
                records[(bid, s['slot'])] = dict(F.slot_record(bid, s), backends=[], unsupported={})
    files = {bid: {} for bid in bids}
    problems = []
    for target in targets:
        for bid in bids:
            blobs = blobs_for(bid, target, slots[bid], records, newest)
            api = F.TARGETS[target]['api'] or D3B._spirv_api(blobs)
            out = bundle_path(bid, api)
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(D3B.flakes_pack(target, blobs))
            files[bid][target] = out.relative_to(FLAKES_ROOT).as_posix()
            print('  %-13s %-10s -> %s  (%d/%d slots)' % (target, bid, out.relative_to(REPO),
                                                         sum(1 for b in blobs if b), len(blobs)))
            if a.verify:
                if target == 'flakes-metal':
                    back = D3B.metal_read_back(out)
                else:
                    back = D3B.flakes_read_back(out, F.TARGETS[target]['backend'] == 'd3d')
                if len(back) != len(blobs):
                    problems.append('%s %s: %d slots read back, %d written' % (target, bid, len(back), len(blobs)))
                problems += ['%s %s slot %d: bytes read back differ' % (target, bid, i)
                             for i, (x, y) in enumerate(zip(blobs, back)) if x != y]
    if linked:
        write_metal_record(slots, records, files)
    if a.target == 'flakes-metal':
        # A run for Metal's sake fails on a slot it could not pack, after saving the rest.
        problems += ['flakes-metal %s slot %d: %s' % (bid, n, why) for (bid, n), rec in records.items()
                     for why in [rec['unsupported'].get('flakes-metal', '')] if why.startswith('not ')]
        for p in problems:
            print('FAIL', p)
        return 1 if problems else 0
    if not linked:
        carry_metal_record(slots, records, files)
    for rec in records.values():
        if 'flakes-metal' not in rec['backends']:
            rec['unsupported'].setdefault('flakes-metal', 'not linked (tools/metal_compile_libs.py on macOS)')
    bundles = {bid: {'stage': bid.split('_', 1)[0], 'slots': len(slots[bid]), 'files': files[bid]} for bid in bids}
    ported = list(records.values())
    path = FLAKES_ROOT / 'd4_flakes_slots.json'
    # A run over some bundles keeps the other bundles' entries from the last run.
    if path.exists():
        last = json.loads(path.read_text('utf-8'))
        bundles = {**{b: e for b, e in last['bundles'].items() if b not in bids}, **bundles}
        ported += [s for s in last['slots'] if s['bundle'] not in bids]
    manifest = {
        '_schema': SCHEMA,
        'bindings': BINDINGS,
        'bundles': {b: bundles[b] for b in sorted(bundles)},
        'slots': sorted(ported, key=lambda s: (s['bundle'], s['slot'])),
    }
    path.write_text(json.dumps(manifest, indent=1) + '\n', 'utf-8')
    print('  manifest -> %s  (%d ported slots)' % (path.relative_to(REPO), len(records)))
    for p in problems:
        print('FAIL', p)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
