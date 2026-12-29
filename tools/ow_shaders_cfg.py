"""Overwatch's bundles: what each slot is compiled from (ow_shaders/, ow_shaders.json).

A graph is a `struct ... : IOwGraph` of ow_shaders/ow_graphs/*.slang; the lines right above
say what the game has for it:

    // @program <guid> ...    the pixel programs that calculate the same
    // @over                  it is lit, but goes over what is behind it
    // @maps <number> ...     which of the program's maps are M<0>, M<1>..., where it names
                              more than a graph has places for

A file is a bundle, with ENTRIES slots a graph, in their order; null where a graph has no use
for one. ow_shaders.json lists the bundles that are no graph's.

Everything here is read from the sources: there is no slot list to keep.
"""

from __future__ import annotations

import functools
import hashlib
import json
import re
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MODULE_DIR = REPO / 'ow_shaders'
GRAPHS = MODULE_DIR / 'ow_graphs'
SHARED = 'ow_graph'  # What the graphs share; it has none.
PLACES = 13  # WhiteoutFlakes' OwGraphDesc::maps.

#: the slots of a graph (WhiteoutFlakes' OwShaders::Entry).
ENTRIES = {
    'Fill': 'OwTargets psFill(PSInput input) { return OwFillGBuffer<OwOfGraph<%s, 0>>(input); }',
    'Draw': 'float4 psDraw(PSInput input) : SV_Target0 { return OwShade<OwOfGraph<%s, OVER>>(input).color; }',
    'Debug': 'float4 psDebug(PSInput input) : SV_Target0 { return OwShadeDebug<OwOfGraph<%s, OVER>>(input); }',
    # Depth alone, cut where the graph cuts itself.
    'Caster': 'void psCaster(PSInput input) { OwDraw<%s>(input); }',
}

COMMON = ['-matrix-layout-column-major', '-default-downstream-compiler', 'hlsl', 'dxc', '-warnings-disable', '39001']
STAGES = {'vs': 'vertex', 'ps': 'fragment'}
#: the engine target per backend: slangc's flags, the BLS api folder (None: SPIR-V's own version).
#: Direct3D 12 takes Direct3D 11's.
#: No #line for a compiler behind slangc: fxc orders its instructions by the file and the line
#: they come from, so the bytes would change with the folder this is built in.
NO_LINES = ['-line-directive-mode', 'none']
TARGETS = {
    'flakes-d3d11': {'ext': 'dxbc', 'api': 'dx_5_0', 'flags': ['-target', 'dxbc', '-profile', 'sm_5_0'] + NO_LINES},
    'flakes-vulkan': {'ext': 'spv', 'api': None, 'flags': ['-target', 'spirv', '-profile', 'glsl_450']},
    'flakes-webgpu': {'ext': 'wgsl', 'api': 'wgsl_1_0', 'flags': ['-DWGSL_TARGET=1', '-target', 'wgsl']},
    'flakes-metal': {'ext': 'metal', 'api': 'metal',
                     'flags': ['-DMETAL_TARGET=1', '-target', 'metal', '-profile', 'sm_6_0'] + NO_LINES},
}


class Slot:
    def __init__(self, name: str, entry: str, modules: list, source: str | None):
        self.name = name        # For a message.
        self.entry = entry
        self.modules = modules  # What it is compiled from, the first its own file where @p source is None.
        self.source = source


class Graph:
    def __init__(self, name, programs, body, cuts, over, maps):
        self.name = name
        self.programs = programs
        self.lit = 'static const bool kLit = true;' in body
        self.depth = 'static const bool kDepth = true;' in body
        self.cuts = cuts
        self.over = over
        self.maps = maps

    def wanted(self) -> list:
        solid = self.lit and not self.over
        return [solid, True, True, solid and self.cuts]


class Bundle:
    def __init__(self, stage: str, name: str, slots: list, graphs: list):
        self.id = '%s_%s' % (stage, name)
        self.stage = stage
        self.name = name
        self.slots = slots    # None: a null permutation.
        self.graphs = graphs  # Empty for one of ow_shaders.json.

    def digest(self) -> str:
        """Of every source it is compiled from."""
        return digest_of(tuple(sorted({m for s in self.slots if s for m in s.modules})))


def read(path: Path) -> str:
    return path.read_text('utf-8').replace('\r\n', '\n')


def path_of(module: str) -> Path:
    return MODULE_DIR.joinpath(*module.split('.')).with_suffix('.slang')


@functools.lru_cache(None)
def imports(module: str) -> tuple:
    return tuple(re.findall(r'^import ([\w.]+);', read(path_of(module)), re.M))


@functools.lru_cache(None)
def digest_of(modules: tuple) -> str:
    """Of @p modules and all they import, the same on every host."""
    out = list(modules)
    for module in out:
        out += [m for m in imports(module) if m not in out]
    h = hashlib.sha1()
    for module in sorted(out):
        h.update(module.encode('utf-8') + read(path_of(module)).encode('utf-8'))
    return h.hexdigest()


def slot_key(slot: Slot, stage: str, target: str) -> str:
    """Of all a slot's build depends on but the compiler."""
    return hashlib.sha1(repr((digest_of(tuple(sorted(slot.modules))), slot.source, slot.entry, stage, COMMON,
                              TARGETS[target]['flags'])).encode('utf-8')).hexdigest()


def blocks(text: str) -> list:
    """Every struct and function at the left margin: (first line, all of it)."""
    out, lines, i = [], text.split('\n'), 0
    while i < len(lines):
        if lines[i] == '{':
            end = next(j for j in range(i, len(lines)) if lines[j] == '}')
            out.append((lines[i - 1], '\n'.join(lines[i - 1:end + 1])))
            i = end
        i += 1
    return out


@functools.lru_cache(None)
def cutting_of(name: str) -> frozenset:
    """The functions of a graph file that cut, and those that call them, with those of the ones it imports."""
    cutting = set()
    for module in imports('ow_graphs.' + name):
        if module.startswith('ow_graphs.'):
            cutting |= cutting_of(module.split('.')[1])
    whole = blocks(read(GRAPHS / (name + '.slang')))
    while True:
        more = {re.match(r'.*?(\w+)(?:<[^(]*>)?\(', head)[1] for head, body in whole
                if '(' in head and not head.startswith('struct') and
                (re.search(r'\bdiscard\b', body) or any(re.search(r'\b%s\b' % c, body) for c in cutting))}
        if more <= cutting:
            return frozenset(cutting)
        cutting |= more


def graphs_of(name: str) -> list:
    text = read(GRAPHS / (name + '.slang'))
    cutting, bodies = cutting_of(name), dict(blocks(text))
    out, programs, over, maps = [], [], False, ()
    for line in text.split('\n'):
        if line.startswith('// @program '):
            programs += re.findall(r'\b[0-9a-f]{16}\b', line)
        elif line == '// @over':
            over = True
        elif line.startswith('// @maps '):
            maps = tuple(int(n) for n in line.split()[2:])
            if len(maps) > PLACES or len(set(maps)) < len(maps):
                raise SystemExit('%s.slang: %s: at most %d, and none twice' % (name, line, PLACES))
        elif m := re.match(r'struct (\w+) : IOwGraph$', line):
            if not programs:
                raise SystemExit('%s.slang: %s says no @program' % (name, m[1]))
            body = bodies[line]
            cuts = re.search(r'\bdiscard\b', body) or any(re.search(r'\b%s\b' % c, body) for c in cutting)
            out.append(Graph(m[1], programs, body, bool(cuts), over, maps))
            programs, over, maps = [], False, ()
        elif line and not line.startswith('//') and (programs or over or maps):
            raise SystemExit('%s.slang: an @ line that no graph follows, before "%s"' % (name, line))
    return out


def graph_bundle(name: str) -> Bundle:
    graphs, slots = graphs_of(name), []
    modules = ['ow_graphs.' + name, 'ow_graphs.' + SHARED, 'ow_inputs', 'ow_point', 'ow_shade']
    for g in graphs:
        for (entry, code), wanted in zip(ENTRIES.items(), g.wanted()):
            source = ''.join('import %s;\n' % m for m in modules) + '\n[shader("fragment")]\n%s\n' % (
                (code % g.name).replace('OVER', str(int(g.over))))
            slots.append(Slot('%s.%s' % (g.name, entry), 'ps' + entry, modules, source) if wanted else None)
    return Bundle('ps', name, slots, graphs)


@functools.lru_cache(None)
def bundles() -> tuple:
    """All of them: the graphs' by name, then ow_shaders.json's."""
    listed = json.loads((REPO / 'ow_shaders.json').read_text('utf-8'))
    out = [graph_bundle(p.stem) for p in sorted(GRAPHS.glob('*.slang')) if p.stem != SHARED]
    seen = {}
    for b in out:
        for g in b.graphs:
            for program in g.programs:
                if program in seen:
                    raise SystemExit('%s is drawn by %s and by %s' % (program, seen[program], g.name))
                seen[program] = g.name
    for name, stages in listed.items():
        if name == '_comment':
            continue
        for stage, entries in stages.items():
            out.append(Bundle(stage, name, [Slot(e, e, [m], None) for m, e in entries], []))
    return tuple(out)


def manifest() -> dict:
    """What WhiteoutFlakes has to know of the bundles, whose files build_ow_bls.py adds."""
    out = {'bundles': {}, 'graphs': [], 'entries': []}
    for b in bundles():
        out['bundles'][b.id] = {'stage': b.stage, 'name': b.name, 'slots': len(b.slots), 'graphs': len(b.graphs),
                                'module': b.digest()}
        out['graphs'] += [{'name': g.name, 'bundle': b.id, 'index': i, 'programs': g.programs, 'lit': g.lit,
                           'depth': g.depth, 'cuts': g.cuts, 'maps': list(g.maps)} for i, g in enumerate(b.graphs)]
        if not b.graphs:
            out['entries'] += [{'entry': s.entry, 'bundle': b.id, 'slot': i} for i, s in enumerate(b.slots)]
    return out
