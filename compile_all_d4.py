#!/usr/bin/env python3
"""Compile the Diablo IV slots (d4_perms/).

    python compile_all_d4.py --bundle ps_gbuffer [--slot N ...] [--root R] [--jobs 8] [--target T]

Each slot with a translator (tools/d4_shaders_cfg.py) goes slangc -> HLSL ->
dxc -Gis, into d4_slang_out/d3d12/<bundle>/slot_<n>.dxil. Flakes'
d4_retail_shaders_test ``[.d4-slot]`` (WDX_D4_SLOT_DIR=d4_slang_out/d3d12)
checks each against its game program. -Gis because the game's compiler
reassociated under fast math: the source spells the game's float order, and
nothing may move it.

``--target flakes-<api>`` (or ``flakes`` for all) builds the engine target
(tools/d4_flakes.py) into d4_slang_out/flakes-<api>/<bundle>/, with
``_records.json`` beside the bundles: each slot's record, and why a slot the
backend cannot run was left out.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REPO = Path(__file__).resolve().parent
sys.path.insert(0, str(REPO))
sys.path.insert(0, str(REPO / 'tools'))
import compile_all_slang as cas  # noqa: E402
import d4_flakes as F  # noqa: E402
import d4_shaders_cfg as C  # noqa: E402

OUT_ROOT = REPO / 'd4_slang_out'
#: slang's HLSL concatenates a 0 onto every semantic (COLOR1 -> COLOR10); a system value keeps its own.
_X10_SEMANTIC = re.compile(r'(:\s*)(?!SV_)([A-Za-z_]+\d+)0\b(?=\s*[;,)])')


def out_path(target: str, bundle: str, n: int) -> Path:
    ext = F.TARGETS[target]['ext'] if F.is_flakes(target) else 'dxil'
    return OUT_ROOT / target / bundle / ('slot_%d.%s' % (n, ext))


def compile_slot(target: str, bundle: str, slot: dict, spec: C.Spec, extra: list, slangc: str,
                 dxc: str) -> str | None:
    stage = F.compiled_stage(target, bundle.split('_')[0])
    out = out_path(target, bundle, slot['slot'])
    err = out.with_suffix('.err')
    out.parent.mkdir(parents=True, exist_ok=True)
    for f in (out, err):
        if f.exists():
            cas.unlink_retry(f)
    dxil = not F.is_flakes(target) or F.TARGETS[target]['target'] == 'dxil'
    profile = C.STAGE_PROFILE[stage] if dxil else F.TARGETS[target][stage]
    args = [slangc, '-entry', spec.entry]
    for s in spec.specialize:
        args += ['-specialize', s]
    args += ['-D%s' % d for d in spec.defines]
    args += ['-I', str(C.MODULE_DIR), '-profile', profile, '-warnings-disable', '39001'] + extra
    if not dxil:
        p = subprocess.run(args + ['-target', F.TARGETS[target]['target'], '-o', str(out), str(C.MODULE)],
                           capture_output=True, text=True)
        if p.returncode != 0 or not out.exists():
            err.write_text(p.stderr or p.stdout or '(no slangc output)', 'utf-8')
            return 'slangc failed'
        clash = F.wgsl_clash(out.read_text('utf-8')) if F.backend(target) == 'webgpu' else None
        if clash:
            err.write_text(clash + '\n', 'utf-8')
            cas.unlink_retry(out)
            return 'WGSL binding clash'
        return None
    hlsl = out.with_suffix('.hlsl')
    p = subprocess.run(args + ['-target', 'hlsl', '-o', str(hlsl), str(C.MODULE)], capture_output=True, text=True)
    if p.returncode != 0 or not hlsl.exists():
        err.write_text(p.stderr or p.stdout or '(no slangc output)', 'utf-8')
        return 'slangc failed'
    hlsl.write_text(_X10_SEMANTIC.sub(r'\1\2', hlsl.read_text('utf-8')), 'utf-8')
    p = subprocess.run([dxc, '-Gis', '-T', profile, '-E', spec.entry, str(hlsl), '-Fo', str(out)],
                       capture_output=True, text=True)
    if p.returncode != 0:
        err.write_text('dxc failed:\n' + (p.stderr or p.stdout or ''), 'utf-8')
        return 'dxc failed'
    cas.unlink_retry(hlsl)
    return None


def write_records(target: str, records: dict, failed: set):
    """Merge this run's slot records into each bundle's ``_records.json``."""
    for bundle, recs in records.items():
        for r in recs:
            if (bundle, r['slot']) in failed:
                r['why'] = 'failed to compile'
        path = OUT_ROOT / target / bundle / '_records.json'
        path.parent.mkdir(parents=True, exist_ok=True)
        old = {r['slot']: r for r in json.loads(path.read_text('utf-8'))} if path.exists() else {}
        old.update({r['slot']: r for r in recs})
        path.write_text(json.dumps([old[k] for k in sorted(old)], indent=1) + '\n', 'utf-8')


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bundle', action='append', required=True)
    ap.add_argument('--slot', action='append', type=int, default=[])
    ap.add_argument('--root', action='append', default=[])
    ap.add_argument('--jobs', type=int, default=8)
    ap.add_argument('--target', default='d3d12', help='d3d12 (the retail build), flakes-<api>, or flakes')
    a = ap.parse_args()
    targets = list(F.TARGETS) if a.target == 'flakes' else [a.target]
    for t in targets:
        if t != 'd3d12' and not F.is_flakes(t):
            ap.error('unknown target %s' % t)
    slangc = cas.resolve_slangc()
    dxil = any(not F.is_flakes(t) or F.TARGETS[t]['target'] == 'dxil' for t in targets)
    dxc = cas.resolve_dxc(slangc) if dxil else ''
    C.write_material_defaults()
    status = 0
    for target in targets:
        work, skipped, records, cannot = [], 0, {}, 0
        for bundle in a.bundle:
            stage = bundle.split('_')[0]
            for slot in json.loads((C.PERMS / ('%s.json' % bundle)).read_text('utf-8')):
                if a.slot and slot['slot'] not in a.slot:
                    continue
                if a.root and not set(slot['roots']) & set(a.root):
                    continue
                spec = C.spec_of(bundle, slot)
                if spec is None:
                    skipped += 1
                    continue
                extra = []
                if F.is_flakes(target):
                    rec = F.slot_record(bundle, slot)
                    records.setdefault(bundle, []).append(rec)
                    why = F.unsupported(slot, spec, target, stage)
                    if why:
                        rec['why'] = why
                        cannot += 1
                        continue
                    spec, extra = F.engine_spec(slot, spec, target, stage)
                work.append((bundle, slot, spec, extra))
        with ThreadPoolExecutor(max_workers=a.jobs) as ex:
            results = list(ex.map(lambda w: (w, compile_slot(target, w[0], w[1], w[2], w[3], slangc, dxc)), work))
        failed = [(w[0], w[1]['slot'], why) for w, why in results if why]
        for bundle, n, why in failed:
            print('FAIL %s %s slot %d: %s (see %s)' % (target, bundle, n, why,
                                                      out_path(target, bundle, n).with_suffix('.err')))
        if F.is_flakes(target):
            write_records(target, records, {(b, n) for b, n, _ in failed})
            print('%s: %d compiled, %d failed, %d the backend cannot run, %d without a translator'
                  % (target, len(work) - len(failed), len(failed), cannot, skipped))
        else:
            print('%d compiled, %d failed, %d without a translator' % (len(work) - len(failed), len(failed), skipped))
        status |= 1 if failed else 0
    return status


if __name__ == '__main__':
    sys.exit(main())
