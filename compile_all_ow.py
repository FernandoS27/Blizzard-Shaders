#!/usr/bin/env python3
"""Compile the Overwatch slots (ow_shaders/) for WhiteoutFlakes.

    python compile_all_ow.py                            every backend
    python compile_all_ow.py --target flakes-vulkan     one alone
    python compile_all_ow.py --bundle ps_windows        one file's graphs

Each slot of tools/ow_shaders_cfg.py goes through slangc into
ow_slang_out/<target>/<bundle>/slot_<n>.<ext>; build_ow_bls.py packs them. A slot
whose sources have not changed since is left as it is (its .key says so).

The module's files are compiled once each into ow_slang_out/modules/ first, and the
slots import those: reading the sources again for every slot takes four times as long,
and writes the same bytes. A few graphs slangc aborts on that way (error 99999), and
those are compiled from the sources.

Direct3D 11's bytecode comes from fxc, so flakes-d3d11 builds on Windows alone.
Metal is compiled to source on any host, and linked on macOS
(tools/metal_compile_libs.py).
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REPO = Path(__file__).resolve().parent
sys.path.insert(0, str(REPO))
sys.path.insert(0, str(REPO / 'tools'))
import compile_all_slang as cas  # noqa: E402
import ow_shaders_cfg as C  # noqa: E402

OUT_ROOT = REPO / 'ow_slang_out'
MODULES = OUT_ROOT / 'modules'


def out_path(target: str, bundle: str, n: int) -> Path:
    return OUT_ROOT / target / bundle / ('slot_%d.%s' % (n, C.TARGETS[target]['ext']))


def key_path(out: Path) -> Path:
    return out.with_suffix('.key')


def built(out: Path, key: str) -> bool:
    return out.exists() and key_path(out).exists() and key_path(out).read_text('utf-8') == key


def slangc_run(slangc: str, source: Path, modules: Path | None, args: list) -> str | None:
    """What went wrong, or None. Without @p modules it reads the sources."""
    include = ['-I', str(modules)] if modules else []
    p = subprocess.run([slangc, str(source)] + include + ['-I', str(C.MODULE_DIR)] + C.COMMON + args,
                       capture_output=True, text=True, encoding='utf-8', errors='replace')
    if p.returncode != 0 or not Path(args[-1]).exists():
        return (p.stderr or p.stdout or '(no slangc output)')[:3000]
    return None


def defines(target: str) -> list:
    return [f for f in C.TARGETS[target]['flags'] if f.startswith('-D')]


def modules_dir(target: str) -> Path:
    return MODULES / ('_'.join(d[2:].split('=')[0].lower() for d in defines(target)) or 'plain')


def compile_module(target: str, module: str, slangc: str) -> str | None:
    out = modules_dir(target).joinpath(*module.split('.')).with_suffix('.slang-module')
    key = C.digest_of((module,))
    if built(out, key):
        return None
    out.parent.mkdir(parents=True, exist_ok=True)
    for stale in (out, key_path(out)):
        stale.unlink(missing_ok=True)
    why = slangc_run(slangc, C.path_of(module), modules_dir(target), defines(target) + ['-o', str(out)])
    if why is None:
        key_path(out).write_text(key, 'utf-8')
    return why


def compile_modules(target: str, bundles: list, slangc: str, ex: ThreadPoolExecutor) -> bool:
    """Every module @p bundles import, each after those it imports itself."""
    left = {m for b in bundles for s in b.slots if s for m in s.modules}
    more = left
    while more:
        more = {i for m in more for i in C.imports(m)} - left
        left |= more
    while left:
        ready = sorted(m for m in left if not left & set(C.imports(m)))
        for module, why in zip(ready, ex.map(lambda m: compile_module(target, m, slangc), ready)):
            if why:
                print('FAIL %s %s:\n%s' % (target, module, why))
                return False
        left -= set(ready)
    return True


def compile_slot(target: str, bundle: C.Bundle, n: int, slangc: str) -> tuple:
    """(whether it was compiled, what went wrong)."""
    slot, out = bundle.slots[n], out_path(target, bundle.id, n)
    key = C.slot_key(slot, bundle.stage, target)
    if built(out, key):
        return False, None
    for stale in (out, key_path(out), out.with_suffix('.metallib')):
        stale.unlink(missing_ok=True)
    source = C.path_of(slot.modules[0])
    if slot.source is not None:
        source = out.with_suffix('.slang')
        source.write_text(slot.source, 'utf-8', newline='\n')
    args = ['-entry', slot.entry, '-stage', C.STAGES[bundle.stage]] + C.TARGETS[target]['flags'] + ['-o', str(out)]
    why = slangc_run(slangc, source, modules_dir(target), args)
    if why and 'error 99999' in why:
        why = slangc_run(slangc, source, None, args)
    if why:
        return True, why
    if slot.source is not None:
        source.unlink()
    key_path(out).write_text(key, 'utf-8')
    return True, None


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--target', action='append', choices=['flakes'] + list(C.TARGETS),
                    help='flakes (every backend, the default) or some')
    ap.add_argument('--bundle', action='append', default=[], help='e.g. ps_windows, vs_families')
    ap.add_argument('--jobs', type=int, default=8)
    ap.add_argument('--slangc')
    a = ap.parse_args()
    targets = list(C.TARGETS) if not a.target or 'flakes' in a.target else a.target
    if sys.platform != 'win32' and 'flakes-d3d11' in targets:
        print('flakes-d3d11: left out, fxc is on Windows alone')
        targets.remove('flakes-d3d11')
    unknown = set(a.bundle) - {b.id for b in C.bundles()}
    if unknown:
        ap.error('no bundle %s' % ', '.join(sorted(unknown)))
    bundles = [b for b in C.bundles() if not a.bundle or b.id in a.bundle]
    slangc = cas.resolve_slangc(a.slangc)
    status = 0
    for target in targets:
        work = [(b, n) for b in bundles for n, slot in enumerate(b.slots) if slot]
        for b in bundles:
            (OUT_ROOT / target / b.id).mkdir(parents=True, exist_ok=True)
        with ThreadPoolExecutor(max_workers=a.jobs) as ex:
            if not compile_modules(target, bundles, slangc, ex):
                return 1
            results = list(ex.map(lambda w: compile_slot(target, w[0], w[1], slangc), work))
        failed = 0
        for (b, n), (_fresh, why) in zip(work, results):
            if why:
                failed += 1
                print('FAIL %s %s slot %d, %s:\n%s' % (target, b.id, n, b.slots[n].name, why))
        fresh = sum(1 for f, _ in results if f)
        print('%s: %d slots, %d compiled, %d failed' % (target, len(work), fresh - failed, failed), flush=True)
        status |= 1 if failed else 0
    return status


if __name__ == '__main__':
    sys.exit(main())
