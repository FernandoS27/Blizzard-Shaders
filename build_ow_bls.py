#!/usr/bin/env python3
"""Pack the Overwatch slots into WhiteoutFlakes' bundles.

One bundle per (tools/ow_shaders_cfg.py's bundle, backend), whose permutation i is its
slot i. ``ow_flakes_slots.json`` beside the bundles says what they hold: which game
programs each graph draws for, and where each entry of ow_shaders.json is (schema in its
``_schema``). WhiteoutFlakes' scripts/gen-ow-slots.py stages both.

A slot compiled from other sources than there are now is refused: compile_all_ow.py
first.

Metal packs the ``.metallib`` macOS linked beside each ``.metal``
(tools/metal_compile_libs.py). ``--target flakes-metal`` packs it alone, with
``ow_flakes_slots.metal.json``, its bundles' own record. Every other run lists the Metal
bundles of that record that were compiled from the same sources, so those linked on
macOS (.github/workflows/build-ow-metal-bls.yml) join the manifest of any host.

Reads:  ow_slang_out/flakes-<api>/<bundle>/slot_<n>.<ext>   (compile_all_ow.py)
Writes: bls_out_ow_flakes/shaders/<pixel|vertex>/<dx_5_0|spv_1_x|wgsl_1_0|metal>/<name>.bls
        bls_out_ow_flakes/ow_flakes_slots.json  (Metal alone: ow_flakes_slots.metal.json)

Usage:
  python build_ow_bls.py [--target flakes-metal] [--verify]
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent
sys.path.insert(0, str(REPO))
sys.path.insert(0, str(REPO / 'tools'))
import build_d3_bls as D3B                 # noqa: E402
import compile_all_ow as CA                # noqa: E402
import ow_shaders_cfg as C                 # noqa: E402

FLAKES_ROOT = REPO / 'bls_out_ow_flakes'
METAL_RECORD = FLAKES_ROOT / 'ow_flakes_slots.metal.json'
STAGE_DIR = {'vs': 'vertex', 'ps': 'pixel'}

SCHEMA = (
    'WhiteoutFlakes engine target of ow_shaders. bundles[<bundle>]: stage, name, slot count, how many graphs it '
    'holds (4 slots each: into the G-buffer, into the scene, a debug view, a shadow caster; 0 for a bundle of '
    'ow_shaders.json), the digest of the sources it was compiled from, and per target the .bls (relative to this '
    'file) whose permutation i is slot i. graphs[]: name, bundle, index in it, the game\'s pixel programs it draws '
    'for, whether it is lit, asks for the scene\'s depth and cuts holes, and which of the program\'s maps it reads '
    '(empty: each at its own place). entries[]: the slots of ow_shaders.json, by entry.')
METAL_SCHEMA = (
    'The flakes-metal bundles beside it, as the macOS run that linked them packed them (build_ow_bls.py). '
    'bundles[<bundle>]: the file, and the digest of the sources it was compiled from.')


def blobs_for(target: str, bundle: C.Bundle, problems: list) -> list:
    """The bundle's blobs in slot order (None = null)."""
    out = []
    for n, slot in enumerate(bundle.slots):
        if slot is None:
            out.append(None)
            continue
        p, why = CA.out_path(target, bundle.id, n), None
        if not CA.built(p, C.slot_key(slot, bundle.stage, target)):
            why = 'older than its sources' if p.exists() else 'not built'
        elif target == 'flakes-metal':
            p = p.with_suffix('.metallib')
            why = None if p.exists() else 'not linked (tools/metal_compile_libs.py on macOS)'
        if why:
            problems.append('%s %s slot %d, %s: %s' % (target, bundle.id, n, slot.name, why))
        out.append(None if why else p.read_bytes())
    return out


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--target', default='flakes', choices=['flakes', 'flakes-metal'],
                    help='flakes (every backend but Metal, and the manifest), or Metal alone, with its record')
    ap.add_argument('--verify', action='store_true', help='read every written bundle back')
    a = ap.parse_args(argv)
    metal = a.target == 'flakes-metal'
    targets = [t for t in C.TARGETS if (t == 'flakes-metal') == metal]
    problems, files = [], {b.id: {} for b in C.bundles()}
    packed = {(t, b.id): blobs_for(t, b, problems) for t in targets for b in C.bundles()}
    if problems:
        # Half a pack would draw the wrong things, so none is written.
        for p in problems[:20]:
            print('FAIL', p)
        print('%d slots are missing; nothing written. python compile_all_ow.py' % len(problems))
        return 1
    for target in targets:
        blobs = [packed[target, b.id] for b in C.bundles()]
        api = C.TARGETS[target]['api'] or D3B._spirv_api([x for bs in blobs for x in bs])
        size = 0
        for stage in STAGE_DIR.values():   # A bundle that is no more would be staged on.
            shutil.rmtree(FLAKES_ROOT / 'shaders' / stage / api, ignore_errors=True)
        for bundle, bs in zip(C.bundles(), blobs):
            out = FLAKES_ROOT / 'shaders' / STAGE_DIR[bundle.stage] / api / ('%s.bls' % bundle.name)
            out.parent.mkdir(parents=True, exist_ok=True)
            data = bytes(D3B.flakes_pack(target, bs))
            out.write_bytes(data)
            size += len(data)
            files[bundle.id][target] = out.relative_to(FLAKES_ROOT).as_posix()
            if a.verify:
                back = D3B.metal_read_back(out) if metal else D3B.flakes_read_back(out, target == 'flakes-d3d11')
                if list(map(bytes, (x or b'' for x in back))) != [x or b'' for x in bs]:
                    problems.append('%s %s: read back otherwise than written' % (target, bundle.id))
        print('  %-13s %d bundles, %d slots, %.1f MB' % (target, len(blobs), sum(1 for bs in blobs for x in bs if x),
                                                        size / 1e6))
    manifest = C.manifest()
    if metal:
        record = {'_schema': METAL_SCHEMA,
                  'bundles': {b: {'file': f['flakes-metal'], 'module': manifest['bundles'][b]['module']}
                              for b, f in files.items()}}
        METAL_RECORD.write_text(json.dumps(record, indent=1) + '\n', 'utf-8')
        print('  metal record -> %s' % METAL_RECORD.relative_to(REPO))
    else:
        if METAL_RECORD.exists():
            linked = json.loads(METAL_RECORD.read_text('utf-8'))['bundles']
            for b, entry in manifest['bundles'].items():
                if linked.get(b, {}).get('module') == entry['module']:
                    files[b]['flakes-metal'] = linked[b]['file']
        have = sum(1 for f in files.values() if 'flakes-metal' in f)
        if have < len(files):
            print('  flakes-metal: %d of %d bundles are linked from these sources (build-ow-metal-bls.yml)'
                  % (have, len(files)))
        for b, entry in manifest['bundles'].items():
            entry['files'] = files[b]
        path = FLAKES_ROOT / 'ow_flakes_slots.json'
        path.write_text(json.dumps({'_schema': SCHEMA, **manifest}, indent=1) + '\n', 'utf-8')
        print('  manifest -> %s  (%d graphs)' % (path.relative_to(REPO), len(manifest['graphs'])))
    for p in problems:
        print('FAIL', p)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
