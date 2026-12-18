"""The WhiteoutFlakes engine target of d4_shaders (``D4_TARGET_FLAKES``).

The retail build declares what each game program declares, so the behaviour
check can compare it, and route B's native D3D12 path can run it as it is. The
engine binds by its own per-backend scheme and feeds one vertex record, so the
engine target keeps what each program computes and swaps what it declares
(D4_EXACT_SHADERS_PLAN.md, P18's contract):

* **constants** -- D4's buffers packed by how often they change, b0 the frame's,
  b1 the draw's (the instance's rows last), b2 the pose's (types/cbuffers.slang);
* **vertex input** -- route A's 60-byte record and the bone stream
  (types/streams.slang), each game stream rebuilt as route B's input layout
  gives it, TEXCOORD2 on from the instance's rows; a record the engine builds
  as the game does (the particle's, the trail's) as the game declares it;
* **interpolants** -- the retail layout on D3D; on Vulkan, WebGPU and Metal one
  float4 per game register at ``location = register`` (types/transport.slang);
* **bindings** -- textures and samplers at their game registers, in the
  engine's sets / groups (set 1 the textures, set 2 the samplers), the pixel
  stage shifted as Diablo III's engine target does (tools/d3_flakes.py).

A slot the engine cannot feed or bind on a backend is not built for it, and the
engine draws that surface with route A.
"""

from __future__ import annotations

import re

import d3_flakes as D3F
import d4_shaders_cfg as C

#: the engine target per backend: slangc target and profiles, BLS api folder.
TARGETS = {
    'flakes-d3d12': {'target': 'dxil', 'ext': 'dxil', 'vs': 'vs_6_0', 'ps': 'ps_6_0', 'backend': 'd3d',
                     'api': 'dx_6_0'},
    'flakes-vulkan': {'target': 'spirv', 'ext': 'spv', 'vs': 'glsl_450', 'ps': 'glsl_450', 'backend': 'vulkan',
                      'api': None, 'extra': ['-fvk-use-dx-layout']},
    'flakes-webgpu': {'target': 'wgsl', 'ext': 'wgsl', 'vs': 'sm_6_0', 'ps': 'sm_6_0', 'backend': 'webgpu',
                      'api': 'wgsl_1_0'},
    'flakes-metal': {'target': 'metal', 'ext': 'metal', 'vs': 'sm_6_0', 'ps': 'sm_6_0', 'backend': 'metal',
                     'api': 'metal'},
}

#: the streams route A's record and the bone stream rebuild (types/streams.slang);
#: TEXCOORD2 on are the instance's rows.
RECORD = {('POSITION', 0), ('NORMAL', 0), ('TANGENT', 0), ('COLOR', 0), ('COLOR', 1), ('TEXCOORD', 0),
          ('TEXCOORD', 1), ('BLENDINDICES', 0), ('BLENDWEIGHT', 0), ('SV_VertexID', 0)}
#: SpeedTree's packed streams, read as the game stores them from a stream of their own.
TREE = {('POSITION', 0), ('TEXCOORD', 0), ('TEXCOORD', 1), ('TEXCOORD', 2), ('TEXCOORD', 3)}
#: the highest texture / sampler register each backend's engine layout binds. D3's
#: table, but the pixel stage's textures reach t47 on Vulkan, Metal and WebGPU
#: (binding 59), which the actor and layered programs (t30) and the lit trails
#: (t39) need; D3's programs stop at t19.
MAX_REGISTER = {be: dict(top) for be, top in D3F.MAX_REGISTER.items()}
MAX_REGISTER['vulkan']['ps'] = MAX_REGISTER['metal']['ps'] = MAX_REGISTER['webgpu']['ps'] = 47
#: Vulkan's pixel t28-t47 sit past the vertex stage's storage buffers (48-50).
VULKAN_PS_TOP_TEXTURE = 51

_ROLE = re.compile(r'D4_([TS])_([A-Za-z0-9_]+)')
_DEFAULT = re.compile(r'#define D4_([TS])_([A-Za-z0-9_]+) [ts](\d+)')
_ROLES = []
_DEFAULTS = {}


def roles() -> list:
    """Every texture and sampler role the module declares, as (kind, role)."""
    if not _ROLES:
        found = set()
        for path in C.MODULE_DIR.rglob('*.slang'):
            text = path.read_text('utf-8')
            found |= set(_ROLE.findall(text))
            _DEFAULTS.update({(k, r): int(n) for k, r, n in _DEFAULT.findall(text)})
        _ROLES.extend(sorted((k, r) for k, r in found if r not in ('tex', 'pass')))
    return _ROLES


_WGSL_VAR = re.compile(r'@binding\((\d+)\) @group\((\d+)\) var(?:<[^>]*>)? (\w+)')


def wgsl_clash(text: str) -> str | None:
    """Two resources at one binding, which WGSL refuses (Vulkan aliases them)."""
    seen = {}
    for b, g, name in _WGSL_VAR.findall(text):
        if (g, b) in seen:
            return '%s and %s share group %s binding %s' % (seen[(g, b)], name, g, b)
        seen[(g, b)] = name
    return None


def role_default(kind: str, role: str) -> int:
    """The register a role takes where a slot does not define it (its source's #define)."""
    roles()
    return _DEFAULTS.get((kind, role), 0)


def is_flakes(target: str) -> bool:
    return target in TARGETS


def backend(target: str) -> str:
    return TARGETS[target]['backend']


def _name(sem: str, idx: int) -> str:
    return 'SV_VERTEXID0' if sem == 'SV_VertexID' else '%s%d' % (sem.upper(), idx)


#: the engine's entry for a retail compute slot: the CLUT, drawn a slice at a time,
#: since no backend's engine layout binds a storage volume.
PIXEL_FOR_COMPUTE = {'build_clut_cs_main': 'build_clut_ps_main'}


def compiled_stage(target: str, stage: str) -> str:
    """The stage a slot compiles as on the target."""
    return 'ps' if is_flakes(target) and stage == 'cs' else stage


def unsupported(slot: dict, spec: C.Spec, target: str, stage: str) -> str | None:
    """Why the slot cannot run on the target's backend, None when it can."""
    m = slot['measured']
    if stage == 'cs' and spec.entry not in PIXEL_FOR_COMPUTE:
        return 'a compute program without a pixel entry'
    stage = compiled_stage(target, stage)
    if stage == 'vs' and not game_streams(slot):
        for row in m['streams']:
            sem, idx = row[0], row[1]
            if tree(slot) and (sem, idx) in TREE:
                continue
            if (sem, idx) in RECORD:
                if sem == 'TEXCOORD' and row[6] != 3:
                    return '%s%d is an integer stream; the record holds floats' % (sem, idx)
                continue
            if sem != 'TEXCOORD':
                return '%s%d: route A has no such stream' % (sem, idx)
    be = backend(target)
    if be == 'd3d':
        return None
    if be in MAX_REGISTER:
        top = MAX_REGISTER[be][stage]
        for r in m['resources']:
            if r[0] in (1, 3, 4, 5) and r[3] > top:
                return '%s%d is past the %s %s layout (0-%d)' % ('s' if r[0] == 1 else 't', r[3], be, stage, top)
    return None


def locations(slot: dict) -> int:
    """The inter-stage variables a slot takes on WebGPU: its registers past SV_Position's
    0, and the front face, counted as one in case the device counts it."""
    t = slot['measured']['transport']
    top = max((r[2] for r in t if not r[0].startswith('SV_')), default=0)
    return top + any(r[0] == 'SV_IsFrontFace' for r in t)


def register_binding(be: str, stage: str, kind: str, reg: int) -> int:
    """D3's binding for a register, with Vulkan's pixel t28-t47 past the storage buffers."""
    if be == 'vulkan' and stage == 'ps' and kind == 'T' and reg >= 28:
        return VULKAN_PS_TOP_TEXTURE + reg - 28
    return D3F.register_binding(be, stage, kind, reg)


def register_transport(slot: dict, be: str) -> list:
    """``D4_IO_*`` for Vulkan / WebGPU / Metal: one float4 per game register at
    ``location = register``, each semantic a swizzle of its register. On WebGPU the
    location is the register less one, as register 0 is always SV_Position."""
    shift = 1 if be == 'webgpu' else 0
    rows = {(r[0], r[1]): r for r in slot['measured']['transport']}
    d, at, n = [], {}, 0
    for sem, idx, interp in slot['measured']['order']['in' if 'outputs' in slot['measured'] else 'out']:
        r = rows[(sem, idx)]
        name = '%s%d' % (sem.upper(), idx)
        if sem.startswith('SV_'):
            d += ['D4_IO_%d=1' % n, 'D4_IO_%d_TYPE=%s' % (n, C._width_type(r)), 'D4_IO_%d_SEM=%s' % (n, sem),
                  'D4_IO_AT_%s=io%d' % (name, n)]
            n += 1
            continue
        reg = r[2]
        if reg not in at:
            at[reg] = n
            # WGSL takes the location from the semantic's index, SPIR-V from vk::location.
            d += ['D4_IO_%d=1' % n, 'D4_IO_%d_TYPE=float4' % n, 'D4_IO_%d_SEM=D4REG%d' % (n, reg - shift),
                  'D4_IO_%d_LOC=%d' % (n, reg - shift)]
            if C.INTERP.get(interp):
                d.append('D4_IO_%d_INTERP=%s' % (n, C.INTERP[interp]))
            n += 1
        lanes = ''.join('xyzw'[k] for k in range(4) if r[3] >> k & 1)
        d.append('D4_IO_AT_%s=io%d.%s' % (name, at[reg], lanes))
    return d


def engine_spec(slot: dict, spec: C.Spec, target: str, stage: str) -> tuple:
    """(the spec a slot compiles to under the engine target, slangc's extra flags)."""
    be = backend(target)
    if stage == 'cs':
        spec, stage = C.Spec(PIXEL_FOR_COMPUTE[spec.entry], spec.specialize, spec.defines), 'ps'
    game = stage == 'vs' and game_streams(slot)
    d = [x for x in spec.defines if game or not x.startswith('D4_IN_')]
    if be != 'd3d' and slot['measured']['transport']:
        d = [x for x in d if not x.startswith('D4_IO_')] + register_transport(slot, be)
    d.append('D4_TARGET_FLAKES=1')
    if be in ('webgpu', 'metal'):
        d.append('D4_FL_PORTABLE=1')    # math/portable.slang
    if game:
        d.append('D4_FL_GAME_STREAMS=1')
        for n, (sem, idx, _) in enumerate(slot['measured']['order']['in']):
            if not sem.startswith('SV_'):
                d.append('D4_IN_%d_LOC=[[vk::location(%d)]]' % (n, n))
    elif stage == 'vs':
        for row in slot['measured']['streams']:
            d.append('D4_FL_%s=%s' % (_name(row[0], row[1]), C._width_type(row)))
        if mesh_uvs(slot):
            d.append('D4_FL_MESH_UVS=%d' % mesh_uvs_location(slot))
        if tree(slot):
            d.append('D4_FL_TREE=%d' % mesh_uvs_location(slot))
    extra =list(TARGETS[target].get('extra', []))
    if be in ('vulkan', 'webgpu'):
        # each role's binding in D3's sets (register_binding: Vulkan's pixel t16-t31
        # skip its storage buffers) at the register the slot gives it, else its default
        bound = {}
        for x in d:
            m = re.match(r'D4_([TS])_(\w+)=[ts](\d+)$', x)
            if m:
                bound[(m.group(1), m.group(2))] = int(m.group(3))
        d.append('D4_VK_BINDINGS=1')
        for kind, role in roles():
            reg = bound.get((kind, role), role_default(kind, role))
            d.append('D4_VK_%s_%s=%d' % (kind, role, register_binding(be, stage, kind, reg)))
        d.append('D4_VK_CB_BASE=%d' % (D3F.SHIFT[be][0] if stage == 'ps' else 0))
    return C.Spec(spec.entry, spec.specialize, d), extra


def game_streams(slot: dict) -> bool:
    """A vertex program of a record the CPU builds as the game does: the particle's and
    the trail's, whose elements the engine feeds in the game's formats."""
    return bool({'particle', 'trail'} & set(slot.get('roots', [])))


def mesh_uvs(slot: dict) -> bool:
    """A vat_rigid vertex program's TEXCOORD2 and 3 are the mesh's uv2 and uv3, not instance
    rows; so are another's that reads them as two lanes (the instance's rows are four)."""
    return 'vat_rigid' in slot.get('roots', []) or any(
        r[0] == 'TEXCOORD' and r[1] in (2, 3) and r[3] == 3 and r[4] for r in slot['measured']['streams'])


def tree(slot: dict) -> bool:
    """A SpeedTree vertex program: POSITION and TEXCOORD0-3 are the game's packed
    streams, five locations from mesh_uvs_location; TEXCOORD8-12 the instance's rows."""
    return 'speedtree' in slot.get('roots', [])


def mesh_uvs_location(slot: dict) -> int:
    """The mesh UVs' (or the tree's) location: after the record (0-5) and the bone
    stream (6-7) where declared."""
    return 8 if any(r[0] == 'BLENDINDICES' for r in slot['measured']['streams']) else 6


def slot_record(bundle: str, slot: dict) -> dict:
    """The engine manifest's description of one slot (its backends filled by the caller)."""
    stage = bundle.split('_', 1)[0]
    m = slot['measured']
    rec = {'bundle': bundle, 'stage': stage, 'slot': slot['slot'], 'program': slot['program']}
    if stage == 'vs' and game_streams(slot):
        rec['game_streams'] = True
    elif stage == 'vs':
        rec['bones'] = any(r[0] == 'BLENDINDICES' for r in m['streams'])
        rec['mesh_uvs'] = mesh_uvs(slot)
        rec['tree'] = tree(slot)
        rec['instance'] = any(r[0] == 'TEXCOORD' and r[1] >= (4 if rec['mesh_uvs'] else 2) for r in m['streams'])
    if m['transport']:
        rec['locations'] = locations(slot)
    if 'cb7' in m['rows']:
        rec['lights'] = True  # CBLights, the light list
    rec['textures'] = sorted({r[3] for r in m['resources'] if r[0] in (3, 4, 5)})
    rec['samplers'] = sorted({r[3] for r in m['resources'] if r[0] == 1})
    if stage != 'vs':
        # A compute slot's engine build draws its output a slice at a time.
        rec['targets'] = 1 if stage == 'cs' else len([r for r in m.get('outputs', []) if r[0] == 'SV_Target'])
    return rec
