#!/usr/bin/env python3
"""The Diablo IV slot -> compile-spec mapper.

A slot's spec is what ``compile_all_d4.py`` hands slangc: the root entry, its
specialization (the shader's graph and the template's policies) and the
defines that carry the slot's measured declarations -- its interpolant layout,
its texture registers and where its material's values sit (see the comments of
d4_shaders/types/). Translators are keyed by shader (SNO) name, as D3's are by
subfamily; a policy is read from what the program declares and reads, never
from a name.
"""

from __future__ import annotations

import json
import os
import re
import time
from dataclasses import dataclass, field
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MODULE_DIR = REPO / 'd4_shaders'
MODULE = MODULE_DIR / 'd4_shaders.slang'
PERMS = REPO / 'd4_perms'

#: A material texture slot id -> the role a graph samples it as (types/textures.slang).
TEXTURE_ROLES = {
    1: 'albedo', 3: 'normal', 17: 'worldDye', 40: 'blueNoise', 62: 'roughness', 63: 'metal', 81: 'ao',
    109: 'worldDyeMask',
}
# Ids whose meaning changes from shader to shader (11 is Remesh's normal map and blenddir's second
# albedo) keep a neutral role; the graph says what it reads there.
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (11, 19, 47, 86, 89, 104, 108, 112, 116, 120, 144, 151, 154, 155,
                                                156, 157, 159, 231) if i not in TEXTURE_ROLES})
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (12, 13, 48, 97, 113) if i not in TEXTURE_ROLES})
# The character programs' (actor_opaque).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (46, 49, 54, 56, 87, 88, 94, 106, 145, 160, 161, 201, 212, 213, 214,
                                                218, 219, 220) if i not in TEXTURE_ROLES})

#: dxc's interpolation names -> the HLSL modifier (linear is the default).
INTERP = {'linear': '', 'nointerpolation': 'nointerpolation', 'noperspective': 'noperspective',
          'linearCentroid': 'centroid', 'linearSample': 'sample',
          'noperspectiveCentroid': 'noperspective centroid', 'noperspectiveSample': 'noperspective sample'}

STAGE_PROFILE = {'ps': 'ps_6_0', 'vs': 'vs_6_0', 'cs': 'cs_6_0'}


@dataclass
class Spec:
    entry: str
    specialize: list
    defines: list = field(default_factory=list)


TRANSLATORS: dict = {}


def translator(*shaders):
    def wrap(fn):
        for s in shaders:
            assert s not in TRANSLATORS, s
            TRANSLATORS[s] = fn
        return fn
    return wrap


def reads(slot: dict, cb: str, row: int) -> bool:
    return row in slot['measured']['rows'].get(cb, [])


def declares(slot: dict, semantic: str) -> bool:
    return any(t[0] == semantic for t in slot['measured']['transport'])


def alpha_test(slot: dict) -> str:
    """The pass's alpha test is compiled in where the program reads CBCommon's reference."""
    return 'AlphaTestGreater' if reads(slot, 'cb1', 71) else 'AlphaTestOff'


def facing(slot: dict) -> str:
    """CBAppearance's flags read: two-sided draws turn back faces; the face read
    alone: always turned; neither: never."""
    if reads(slot, 'cb2', 10):
        return 'FacingTwoSided'
    return 'FacingAlways' if declares(slot, 'SV_IsFrontFace') else 'FacingNone'


# ---- translators ------------------------------------------------------------------

@translator('scene_def_gbuff_basic', 'scene_def_gbuff_basic_alphatest', 'scene_def_gbuff_basic_alphatest_doublesided',
            'scene_def_gbuff_basic_doublesided', 'scene_def_gbuff_basic_uvscale')
def _env_world_dye(slot):
    return 'env_basic_ps_main', ['EnvWorldDyeHsv', alpha_test(slot), facing(slot)]


@translator('Remesh')
def _env_remesh(slot):
    return 'env_basic_ps_main', ['EnvRemesh', alpha_test(slot), facing(slot)]


@translator('Remesh_water')
def _env_remesh_water(slot):
    return 'env_view_ps_main', ['EnvRemeshWater', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic', 'prop_def_gbuff_basic_doublesided', 'prop_def_gbuff_basic_noalpha')
def _env_prop_basic(slot):
    return ('env_basic_ps_main', ['EnvPropBasic', alpha_test(slot), facing(slot)],
            ['D4_S_point=s2', 'D4_S_exposureSampler=s1'])


@translator('scene_def_gbuff_blenddir', 'scene_def_gbuff_blenddir_alphablend')
def _env_blend_dir(slot):
    return 'env_basic_ps_main', ['EnvBlendDir', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_blenddir')
def _env_prop_blend_dir(slot):
    return 'env_basic_ps_main', ['EnvPropBlendDir', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_dissolve')
def _env_prop_dissolve(slot):
    return ('env_basic_ps_main', ['EnvPropDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


def params_key(slot: dict) -> str:
    """The slot's pass's key in _params.json (d4_perm_manifest.params_key)."""
    r = slot['retail'][0]
    return r['shader'] if not r.get('pass') else '%s/pass%d' % (r['shader'], r['pass'])


def reads_vector(slot: dict, name: str) -> bool:
    """Whether the program reads its shader's material vector @p name (camel-cased): a
    vector has a row of its own, where scalars share theirs."""
    material_defines(slot)
    vectors = [camel(n) for n in _PARAMS.get(params_key(slot), {'vectors': []})['vectors']]
    return name in vectors and reads(slot, 'cb1', 36 + vectors.index(name))


#: The maps the SpeedTree graphs read; the permutations that read others are not ported.
_SPEEDTREE_TEXTURES = {1, 3, 17, 40, 62, 104, 109, 144}
#: The opaque programs' others, by the maps they read and whether they blend EnvBlendColor.
_SPEEDTREE_OPAQUE = {
    (frozenset(_SPEEDTREE_TEXTURES), False): 'SpeedTreeOpaque',
    (frozenset({1, 3, 40, 62, 144}), True): 'SpeedTreeOpaqueBlend',
    (frozenset({1, 3, 17, 40, 62, 109, 144}), True): 'SpeedTreeOpaqueBlendDyed',
    (frozenset({1, 3, 11, 17, 40, 47, 62, 109, 112, 144}), False): 'SpeedTreeOpaqueLayered',
}


@translator('speed_tree_8_alpha_pbr', 'speed_tree_8_opaque_pbr', 'speed_tree_9_opaque_pbr', 'speed_tree_9_alpha_pbr')
def _speedtree(slot):
    textures = frozenset(slot['retail'][0]['textures'])
    # The EnvDir blend is a permutation: the program reads its colour or not.
    blended = reads_vector(slot, 'EnvBlendColor')
    shader = slot['retail'][0]['shader']
    if shader.endswith('_opaque_pbr'):
        graph = _SPEEDTREE_OPAQUE.get((textures, blended))
        return graph and ('speedtree_ps_main', [graph], ['D4_S_pigmentSampler=s2'])
    if textures != _SPEEDTREE_TEXTURES:
        return None
    if shader == 'speed_tree_9_alpha_pbr':
        return ('speedtree_tested_ps_main', ['SpeedTree9AlphaBlend' if blended else 'SpeedTree9Alpha', alpha_test(slot)],
                ['D4_S_pigmentSampler=s2'])
    return 'speedtree_ps_main', ['SpeedTreeAlphaBlend' if blended else 'SpeedTreeAlpha'], ['D4_S_pigmentSampler=s2']


@translator('scene_def_gbuff_layered_2_directional_blend_vtex')
def _env_layered_vtex(slot):
    return ('env_view_ps_main', ['EnvLayered2Vtex', alpha_test(slot), facing(slot)],
            ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_cacheSampler=s3'])


_LAYERED_2DIR = {
    'scene_def_gbuff_layered_2_directional_blend': 'EnvLayered2Directional',
    'scene_def_gbuff_layered_2_directional_blend_softBlendControl': 'EnvLayered2SoftBlend',
    'scene_def_gbuff_layered_2_directional_blend_worldPositionLine': 'EnvLayered2WorldLine',
    'scene_def_gbuff_layered_2_directional_blend_tilingScaleBB': 'EnvLayered2Box',
    'scene_def_gbuff_layered_2_directional_blend_tilingScaleBB_worldPositionLine': 'EnvLayered2BoxWorldLine',
    'scene_def_gbuff_layered_2_directional_blend_albedoOnly': 'EnvLayered2AlbedoOnly',
    'prop_def_gbuff_layered_2_directional_blend_albedoOnly': 'EnvLayered2AlbedoOnly',
}


@translator(*_LAYERED_2DIR)
def _env_layered_2dir(slot):
    graph = _LAYERED_2DIR[slot['retail'][0]['shader']]
    return 'env_layered_ps_main', [graph, alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_physicalTranslucency',
            'actor_def_gbuff_layered_2_directional_blend_physicalTranslucency')
def _env_layered_translucent(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered2Translucent', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend', 'scene_def_gbuff_layered_directional_blend_vertAnim_worldpivotswing')
def _env_layered_1dir(slot):
    swing = slot['retail'][0]['shader'].endswith('_worldpivotswing')
    return 'env_layered_ps_main', ['EnvLayered1PivotSwing' if swing else 'EnvLayered1Directional', alpha_test(slot),
                                   facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_emissive_mult')
def _env_layered_emissive_mult(slot):
    return ('env_layered_ps_main', ['EnvLayered1EmissiveMult', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_rampSampler=s3'])


@translator('scene_def_gbuff_layered_bidirectional')
def _env_layered_bidirectional(slot):
    return 'env_layered_ps_main', ['EnvLayered1Bidirectional', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_layered_2_mask_blend', 'prop_def_gbuff_layered_2_mask_blend_subobject',
            'scene_def_gbuff_layered_2_mask_blend')
def _env_layered_mask_blend(slot):
    return 'env_layered_ps_main', ['EnvLayered2MaskBlend', alpha_test(slot), facing(slot)]


# ---- P23 env_layered + SpeedTree (fork B) --------------------------------------------

_LAYERED_2DIR_VARIANTS = {
    'prop_def_gbuff_layered_2_directional_blend': 'EnvLayered2Prop',
    'scene_def_gbuff_layered_2_directional_blend_emissive': 'EnvLayered2Emissive',
    'scene_def_gbuff_layered_2_directional_blend_worldPositionVariation': 'EnvLayered2Variation',
    'prop_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic': 'EnvLayered2Vat',
    'scene_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic': 'EnvLayered2Vat',
    'scene_def_gbuff_layered_2_directional_blend_albedoOnly_vertAnim_wobble': 'EnvLayered2AlbedoOnlyWobble',
    'scene_def_gbuff_layered_2_WorldZGradient': 'EnvLayered2WorldZGradient',
    'scene_def_gbuff_layered_2_worldPositionBlend_tilingScaleBB': 'EnvLayered2WorldBlendBox',
}


@translator(*_LAYERED_2DIR_VARIANTS)
def _env_layered_2dir_variant(slot):
    return ('env_layered_ps_main', [_LAYERED_2DIR_VARIANTS[slot['retail'][0]['shader']], alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s2'])


@translator('scene_def_gbuff_layered_2_directional_blend_alphatest')
def _env_layered_2dir_alphatest(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered2AlphaTest', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble')
def _env_layered_2dir_wobble(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered2Wobble', alpha_test(slot), facing(slot)]


_LAYERED_1DIR_VARIANTS = {
    'prop_def_gbuff_layered_directional_blend': 'EnvLayered1Prop',
    'prop_def_gbuff_layered_directional_blend_vertanim_vrig_erratic': 'EnvLayered1PropErratic',
    'prop_def_gbuff_layered_directional_blend_tilingScaleBB': 'EnvLayered1PropBox',
    'scene_def_gbuff_layered_directional_blend_tilingScaleBB': 'EnvLayered1Box',
    'scene_def_gbuff_layered_directional_blend_fuzzy': 'EnvLayered1Fuzzy',
    'scene_def_gbuff_layered_directional_blend_fuzzy_doublesided': 'EnvLayered1Fuzzy',
    'prop_def_gbuff_layered_bidirectionalXY_directionalZ': 'EnvLayered1BidirectionalZ',
    'scene_def_gbuff_layered_bidirectionalXY_directionalZ': 'EnvLayered1BidirectionalZ',
}


@translator(*_LAYERED_1DIR_VARIANTS)
def _env_layered_1dir_variant(slot):
    return 'env_layered_ps_main', [_LAYERED_1DIR_VARIANTS[slot['retail'][0]['shader']], alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_alphatest',
            'scene_def_gbuff_layered_directional_blend_alphatest_doublesided')
def _env_layered_1dir_alphatest(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered1AlphaTest', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_edgeTranslucency',
            'scene_def_gbuff_layered_directional_blend_edgeTranslucency_linearBloat')
def _env_layered_ice(slot):
    return ('env_layered_translucent_ps_main', ['EnvLayered1EdgeTranslucency', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


# ---- P23 env_basic (fork A) ----------------------------------------------------------

@translator('scene_def_gbuff_basic_vertanim_banner_alphatest', 'scene_def_gbuff_basic_vertanim_banner_alphatest_doublesided')
def _env_banner(slot):
    glow = 'BannerGlowFlicker' if 86 in slot['retail'][0]['textures'] else 'BannerGlowNone'
    return 'env_layered_translucent_ps_main', ['EnvBanner<%s>' % glow, alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_bluenoise_alphatest', 'prop_def_gbuff_basic_bluenoise_alphatest_doublesided')
def _env_prop_blue_noise(slot):
    return 'env_basic_ps_main', ['EnvPropBlueNoise', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_bluenoise_alphatest_dissolve', 'prop_def_gbuff_basic_bluenoise_alphatest_dissolve_doublesided')
def _env_prop_blue_noise_dissolve(slot):
    return 'env_basic_ps_main', ['EnvPropBlueNoiseDissolve', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_alphatest_doublesided')
def _env_prop_basic_alpha_test(slot):
    return 'env_basic_ps_main', ['EnvPropWorldDyeHsv', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_PhysicalTranslucency')
def _env_physical_translucency(slot):
    return ('env_layered_translucent_ps_main', ['EnvPhysicalTranslucency', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


# The mult-mask darkening's map (graphs/env_emissive.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (14,) if i not in TEXTURE_ROLES})


@translator('scene_def_gbuff_emissive_mult_mask', 'prop_def_gbuff_emissive_mult_mask',
            'prop_def_gbuff_emissive_mult_mask_alphaTest')
def _env_mult_mask(slot):
    graph = 'EnvSceneMultMask' if slot['retail'][0]['shader'].startswith('scene_') else 'EnvPropMultMask'
    return ('env_basic_ps_main', [graph, alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided')
def _env_banner_blue_noise(slot):
    layout = 'BannerNoiseMasked' if 87 in slot['retail'][0]['textures'] else 'BannerNoisePlain'
    return 'env_layered_translucent_ps_main', ['EnvBannerBlueNoise<%s>' % layout, alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertanim_noise')
def _env_prop_fresnel_noise(slot):
    return ('env_basic_ps_main', ['EnvPropFresnelNoise', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('prop_def_gbuff_basic_vertanim_noise_ws_radial_dissolve',
            'scene_def_gbuff_basic_vertanim_noise_ws_radial_dissolve')
def _env_radial_dissolve(slot):
    return ('env_basic_ps_main', ['EnvRadialDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2', 'D4_MATTEX_NOISE=%d' % mattex_row(slot)])


# The legendary fish's colour ramps (graphs/env_fish.slang; type 1's is tex91).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (90, 92) if i not in TEXTURE_ROLES})


@translator('prop_def_gbuff_legendaryFish')
def _env_legendary_fish(slot):
    return ('env_layered_translucent_ps_main', ['EnvLegendaryFish', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_glass')
def _env_glass(slot):
    return ('env_layered_translucent_ps_main', ['EnvGlass', alpha_test(slot), facing(slot)])


@translator('scene_def_gbuff_parallaxocclusion')
def _env_parallax_occlusion(slot):
    return ('env_basic_ps_main', ['EnvParallaxOcclusion', alpha_test(slot), facing(slot)], ['D4_S_pomSampler=s2'])


@translator('prop_def_gbuff_gem', 'scene_def_gbuff_gem')
def _env_gem(slot):
    return ('env_view_translucent_ps_main', ['EnvGem', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('igc_character_gbuff_lit_pbr')
def _env_igc_character(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcCharacter', 'IgcCharacterTranslucency', alpha_test(slot),
                                         facing(slot), clip_volume(slot)])


@translator('igc_actor_gbuff_lit_pbr', 'igc_actor_gbuff_lit_pbr_colorpicker')
def _env_igc_actor(slot):
    picker = slot['retail'][0]['shader'].endswith('_colorpicker')
    return 'env_basic_ps_main', ['EnvIgcActorColorPicker' if picker else 'EnvIgcActor', alpha_test(slot),
                                 facing(slot)]


def declares_texcoord(slot: dict, n: int) -> bool:
    return any(t[0] == 'TEXCOORD' and t[1] == n for t in slot['measured']['transport'])


@translator('IGC_opaque_subsurface_pbr', 'IGC_opaque_subsurface_pbr_LSC_2080', 'IGC_emissive_eyeControl',
            'IGC_emissive_eyeControl_basic')
def _env_igc(slot):
    # The vertex-animated variant's sets move its maps' UVs up to TEXCOORD13.
    layout = 'IgcLayoutAnimated' if declares_texcoord(slot, 13) else 'IgcLayoutStandard'
    return 'env_layered_translucent_ps_main', ['EnvIgc<%s>' % layout, alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_hatred_dissolve')
def _env_hatred(slot):
    layout = 'HatredLayoutFlow' if 88 in slot['retail'][0]['textures'] else 'HatredLayoutPlain'
    return ('env_basic_ps_main', ['EnvHatredDissolve<%s>' % layout, alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


def mattex_row(slot):
    """The first CBMatTex row the program reads: its one map transform's."""
    rows = sorted(r for r in slot['measured']['rows'].get('cb8', []) if isinstance(r, int))
    return rows[0] if rows else 0


@translator('scene_def_gbuff_emissive_pulsing', 'prop_def_gbuff_emissive_pulsing',
            'prop_def_gbuff_emissive_pulsing_alphatest')
def _env_pulsing(slot):
    graph = 'EnvScenePulsing' if slot['retail'][0]['shader'].startswith('scene_') else 'EnvPropPulsing'
    return ('env_basic_ps_main', [graph, alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3',
             'D4_MATTEX_NOISE=%d' % mattex_row(slot)])


def last_texcoord(slot: dict) -> int:
    return max(t[1] for t in slot['measured']['transport'] if t[0] == 'TEXCOORD')


@translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic', 'prop_def_gbuff_basic_vertanim_vrig_flutter',
            'prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_noAnim',
            'prop_def_gbuff_basic_vertAnim_vat_soft_body_deformation')
def _env_prop_dyed(slot):
    # The three UV sets end the interpolants, after any the vertex animation adds; the soft body
    # flashes, taking the rim's normal through the tangent frame twice as its program does.
    graph = 'EnvPropDyedFlashTwice' if 'soft_body' in slot['retail'][0]['shader'] else 'EnvPropDyed'
    return 'env_basic_ps_main', ['%s<PropSetsAt%d>' % (graph, last_texcoord(slot) - 2), alpha_test(slot),
                                 facing(slot)]


@translator('scene_def_gbuff_basic_vertexAnim_buoyancy')
def _env_scene_dyed(slot):
    # Two UV sets, no emissive map's.
    return 'env_basic_ps_main', ['EnvSceneDyed<PropSetsAt%d>' % (last_texcoord(slot) - 1), alpha_test(slot),
                                 facing(slot)]


@translator('scene_def_gbuff_basic_emissive', 'scene_def_gbuff_basic_alphatest_emissive')
def _env_scene_emissive(slot):
    return ('env_view_ps_main', ['EnvSceneEmissive', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('prop_def_gbuff_basic_emissive', 'prop_def_gbuff_basic_emissive_flicker')
def _env_prop_emissive(slot):
    if slot['retail'][0]['shader'].endswith('_flicker'):  # no exposure: the samplers move down one
        return ('env_view_ps_main', ['EnvPropEmissive<GlowFlicker>', alpha_test(slot), facing(slot)],
                ['D4_S_point=s1', 'D4_S_gradientSampler=s2'])
    return ('env_view_ps_main', ['EnvPropEmissive<GlowStatic>', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('actor_opaque_pbr', 'actor_opaque_blockout_pbr')
def _env_actor_pbr(slot):
    graph = 'EnvActorBlockout' if 'blockout' in slot['retail'][0]['shader'] else 'EnvActorPbr'
    return ('env_basic_ps_main', [graph, alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_layered_2_directional_blend_vtex_emissive')
def _env_layered_vtex_emissive(slot):
    return ('env_view_ps_main', ['EnvLayered2VtexEmissive', alpha_test(slot), facing(slot)],
            ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3', 'D4_S_cacheSampler=s4'])


# ---- the character programs (actor_opaque) ------------------------------------------

def clip_volume(slot):
    """The actor's clipping volume cuts the alpha where the program reads its kind (CBActor 12)."""
    return 'ClipVolumeOn' if reads(slot, 'cb3', 12) else 'ClipVolumeOff'


def actor_defines(slot):
    """The character programs' samplers (s1 the exposure's, s2 the blue noise's, s3 and s4 the
    dissolve maps') and the CBMatTex rows their emissive colour map's transform sits at, as read."""
    mattex = sorted(r for r in slot['measured']['rows'].get('cb8', []) if isinstance(r, int))
    return ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_dissolveSampler=s3', 'D4_S_dissolveNoiseSampler=s4',
            'D4_MATTEX_EMISSIVE=%d' % (mattex[0] if mattex else 0)]


@translator('hero_opaque', 'hero_opaque_alphatest', 'hero_opaque_alphatest_vertanim_vrig_directional',
            'hero_opaque_vertAnim_noise_directional')
def _actor_hero(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    variant = {'hero_opaque_alphatest_vertanim_vrig_directional': 'HeroVrig',
               'hero_opaque_vertAnim_noise_directional': 'HeroNoise'}.get(slot['retail'][0]['shader'], 'HeroStandard')
    return ('actor_ps_main', ['HeroOpaque<%s, %s>' % (dissolve, variant), alpha_test(slot), facing(slot),
                              clip_volume(slot)], actor_defines(slot))


@translator('hero_opaque_cloth', 'hero_opaque_alphatest_cloth', 'hero_opaque_cloth_iridescent',
            'hero_opaque_alphatest_cloth_iridescent', 'hero_opaque_cloth_emissiveFlow')
def _actor_hero_cloth(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    assert facing(slot) == 'FacingTwoSided', 'the anisotropic cloth root turns two-sided draws only'
    if slot['retail'][0]['shader'].endswith('_iridescent'):
        # The iridescence ramp's sampler comes first and moves the rest up one.
        graph = 'HeroCloth<%s, HeroIridescent, HeroFlowSet16, HeroClothIridescent>' % dissolve
        defines = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
                   'D4_S_dissolveSampler=s4'] + [d for d in actor_defines(slot) if not d.startswith('D4_S_')]
    else:
        variant = 'HeroEmissiveFlow' if slot['retail'][0]['shader'].endswith('_emissiveFlow') else 'HeroStandard'
        graph = 'HeroCloth<%s, %s, HeroFlowNone, HeroClothFuzzy>' % (dissolve, variant)
        defines = actor_defines(slot)
    return ('actor_aniso_ps_main', [graph, alpha_test(slot), clip_volume(slot)], defines)


@translator('monster_opaque_skin', 'monster_opaque_alphatest_skin', 'monster_opaque_alphatest_skin_doubleSided',
            'monster_opaque_skin_dissolve', 'monster_opaque_skin_dissolve_UVSet1',
            'monster_opaque_skin_layeredDissolve')
def _actor_monster_skin(slot):
    shader = slot['retail'][0]['shader']
    layered = shader.endswith('_layeredDissolve')
    layout = ('MonsterLayoutSkinUvDissolve' if shader.endswith('_UVSet1') else
              'MonsterLayoutSkinLayered' if layered else 'MonsterLayoutSkin')
    opacity = ('MonsterOpacityLayered' if layered else
               'MonsterOpacityDissolve' if '_dissolve' in shader else 'MonsterOpacityAlbedo')
    return ('actor_subsurface_ps_main', ['MonsterSkin<%s, %s>' % (layout, opacity),
                                         'MonsterTranslucency<%s>' % layout, alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


@translator('monster_opaque', 'monster_opaque_alphatest', 'monster_opaque_alphatest_doubleSided',
            'monster_opaque_mummy_flesh', 'monster_opaque_dissolve')
def _actor_monster_opaque(slot):
    shader = slot['retail'][0]['shader']
    if shader.endswith('_dissolve'):
        graph = 'MonsterOpaqueDissolve<MonsterLayoutOpaque, MonsterOpacityDissolve>'
    elif shader.endswith('_mummy_flesh'):
        graph = 'MonsterOpaque<MonsterLayoutMummy, MonsterFleshMummy>'
    else:
        graph = 'MonsterOpaque<MonsterLayoutOpaque, MonsterFleshPlain>'
    return ('actor_ps_main', [graph, alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque', 'mount_opaque_alphatest', 'mount_opaque_alphatest_vertanim_vrig_directional',
            'mount_opaque_pbr_ditherBlur')
def _actor_mount(slot):
    if slot['retail'][0]['shader'].endswith('_ditherBlur'):
        graph, test = 'MountOpaque<MountOpacityChecker>', 'AlphaTestGreaterEqual'
    else:
        graph, test = 'MountOpaque<MountOpacityAlbedo>', alpha_test(slot)
    return ('actor_ps_main', [graph, test, facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('npc_opaque', 'npc_opaque_mixed', 'npc_opaque_alphatest', 'npc_opaque_alphatest_mixed')
def _actor_npc(slot):
    return ('actor_ps_main', ['NpcOpaque', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('npc_opaque_skin', 'npc_opaque_alphatest_skin')
def _actor_npc_skin(slot):
    return ('actor_subsurface_ps_main', ['NpcSkin', 'MonsterTranslucency<NpcLayoutSkin>', alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


@translator('item_opaque', 'item_opaque_alphatest', 'item_opaque_dithered', 'item_opaque_vertanim_pulse',
            'item_opaque_alphatest_vertanim_pulse', 'item_opaque_vertexanim_noise_directional',
            'item_opaque_alphatest_vertexanim_noise_directional', 'item_opaque_pivotmovement',
            'item_opaque_pbr_vertanim_vrig_directional', 'item_opaque_pbr_vertanim_vrig_erratic', 'item_opaque_cloth',
            'item_opaque_alphatest_cloth', 'item_opaque_subsurface')
def _actor_item(slot):
    shader = slot['retail'][0]['shader']
    cloth = shader.endswith('_cloth')
    layout = ('ItemLayoutPulse' if 'pulse' in shader else 'ItemLayoutNoise' if 'noise' in shader else
              'ItemLayoutPivot' if 'pivot' in shader else 'ItemLayoutVrig' if 'vrig' in shader else
              'ItemLayoutCloth' if cloth else 'ItemLayoutSubsurface' if 'subsurface' in shader else 'ItemLayoutStandard')
    opacity = ('ItemOpacityDithered' if 'dithered' in shader else
               'ItemOpacityMask' if 87 in slot['retail'][0]['textures'] else 'ItemOpacityAlbedo')
    graph = 'ItemOpaque<%s, %s, %s>' % (layout, opacity, 'ItemShadingCloth' if cloth else 'ItemShadingStandard')
    tail = [alpha_test(slot), facing(slot), clip_volume(slot)]
    if 'subsurface' in shader:
        return ('actor_subsurface_ps_main', [graph, 'ItemTranslucency'] + tail, actor_defines(slot))
    return ('actor_cloth_ps_main' if cloth else 'actor_ps_main', [graph] + tail, actor_defines(slot))


# ---- P24 actor_opaque (fork C) ------------------------------------------------------

@translator('hero_opaque_iridescent', 'hero_opaque_alphatest_iridescent')
def _actor_hero_iridescent(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    return ('actor_ps_main', ['HeroSurface<%s, HeroStandard, HeroEmissiveMapped, HeroIridescence>' % dissolve,
                              alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


# The parallax layer's maps (graphs/actor_hero_ext.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (105, 107, 202) if i not in TEXTURE_ROLES})


@translator('hero_opaque_parallax_iridescent', 'hero_opaque_alphatest_parallax_iridescent')
def _actor_hero_parallax(slot):
    druid = reads(slot, 'cb3', 62)
    dissolve = 'HeroDissolveDruid' if druid else 'HeroDissolveOff'
    # Its transforms sit in the CBMatTex rows of textures 202, 98, 11 and 107, in that order.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_GRADIENT_NOISE=12', 'D4_MATTEX_BUMP=28', 'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_GRADIENT=36',
        'D4_S_uvNoiseSampler=%s' % ('s4' if druid else 's3')]
    return ('actor_ps_main', ['HeroSurface<%s, HeroParallax, HeroEmissiveMapped, HeroParallaxIridescence>' % dissolve,
                              alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('hero_opaque_emissiveFlow', 'hero_opaque_alphatest_emissiveFlow')
def _actor_hero_emissive_flow(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    return ('actor_ps_main', ['HeroSurface<%s, HeroFlowOpaque, HeroEmissiveFlowing, HeroFinishNone>' % dissolve,
                              alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


# The hair's gradient and `_2uv`'s colour-set mask (graphs/actor_hair.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (93, 96) if i not in TEXTURE_ROLES})


@translator('npc_hair', 'npc_hair_uv2Color', 'mount_hair')
def _actor_npc_hair(slot):
    layout = {'npc_hair_uv2Color': 'NpcHairUv2', 'mount_hair': 'MountHair'}.get(slot['retail'][0]['shader'],
                                                                             'NpcHairStandard')
    # The dithered strands are kept where they reach the reference.
    return ('actor_hair_ps_main', ['NpcHair<%s>' % layout, 'AlphaTestGreaterEqual'], actor_defines(slot))


@translator('hero_hair_high', 'hero_hair_2uv')
def _actor_hero_hair(slot):
    dissolve = 'HairDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    layout = 'HeroHair2Uv' if slot['retail'][0]['shader'] == 'hero_hair_2uv' else 'HeroHairHigh'
    return ('actor_hair_ps_main', ['HeroHair<%s, %s, %s>' % (dissolve, layout, clip_volume(slot)),
                                   'AlphaTestGreaterEqual'], actor_defines(slot))


# The skin's mask and the body art (graphs/actor_hero_skin.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (228, 230) if i not in TEXTURE_ROLES})


@translator('hero_opaque_skin', 'hero_opaque_alphatest_skin')
def _actor_hero_skin(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    return ('actor_subsurface_ps_main', ['HeroSkin<%s>' % dissolve, 'MonsterTranslucency<HeroLayoutSkin>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('hero_opaque_subsurface', 'hero_opaque_alphatest_subsurface')
def _actor_hero_subsurface(slot):
    return ('actor_subsurface_ps_main', ['HeroSubsurface', 'MonsterTranslucency<HeroLayoutSubsurface>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


# The crystal's sparkle parallax layer (graphs/actor_hero_crystal.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (203,) if i not in TEXTURE_ROLES})


@translator('hero_opaque_crystal', 'hero_opaque_alphatest_crystal')
def _actor_hero_crystal(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    return ('actor_ps_main', ['HeroCrystal<%s, HeroCrystalPlain>' % dissolve, alpha_test(slot), facing(slot),
                              clip_volume(slot)], actor_defines(slot))


@translator('hero_opaque_alphatest_cloth_crystal')
def _actor_hero_cloth_crystal(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    assert facing(slot) == 'FacingTwoSided', 'the anisotropic cloth root turns two-sided draws only'
    return ('actor_aniso_ps_main', ['HeroClothCrystal<%s>' % dissolve, alpha_test(slot), clip_volume(slot)],
            actor_defines(slot))


# The flowing blood's colour and normal maps (graphs/actor_hero_blood.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (15, 51) if i not in TEXTURE_ROLES})


@translator('hero_opaque_bloodFlow', 'hero_opaque_alphatest_bloodFlow')
def _actor_hero_blood_flow(slot):
    druid = reads(slot, 'cb3', 62)
    # The iridescence ramp's sampler comes first, the blood layer's noise last; the
    # transforms sit in the CBMatTex rows of textures 15, 51, 88, 105 and 11.
    defines = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
               'D4_S_dissolveSampler=s4', 'D4_S_uvNoiseSampler=%s' % ('s5' if druid else 's4'),
               'D4_MATTEX_BLOOD_COLOR=0', 'D4_MATTEX_BLOOD_NORMAL=12', 'D4_MATTEX_BLOOD_FLOW=36',
               'D4_MATTEX_BLOOD_NOISE=40', 'D4_MATTEX_EMISSIVE=48']
    dissolve = 'HeroDissolveDruid' if druid else 'HeroDissolveOff'
    return ('actor_ps_main', ['HeroBloodFlow<%s>' % dissolve, alpha_test(slot), facing(slot), clip_volume(slot)],
            defines)


@translator('monster_unique_warlock_summon')
def _actor_warlock_summon(slot):
    # The edge ramp's sampler comes first, the matcap's and the distortion maps' last.
    variant = 'WarlockDistorted' if 105 in slot['retail'][0]['textures'] else 'WarlockPlain'
    defines = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
               'D4_S_matcapSampler=s4', 'D4_S_uvNoiseSampler=s5'] + \
        [d for d in actor_defines(slot) if d.startswith('D4_MATTEX_')]
    return ('actor_subsurface_ps_main', ['WarlockSummon<%s>' % variant, 'MonsterTranslucency<WarlockLayout>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], defines)


# The hollow layer's swipe mask and metal (graphs/actor_hero_hollow.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (117, 221) if i not in TEXTURE_ROLES})


@translator('hero_opaque_hollow', 'hero_opaque_alphatest_hollow')
def _actor_hero_hollow(slot):
    druid = reads(slot, 'cb3', 62)
    dissolve = 'HeroDissolveDruid' if druid else 'HeroDissolveOff'
    # The transforms sit in the CBMatTex rows of textures 202, 11, 13, 48, 113 and 117, then the layer's UV.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_HOLLOW_EMISSIVE=28', 'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_HOLLOW_ALBEDO=40',
        'D4_MATTEX_HOLLOW_NORMAL=44', 'D4_MATTEX_HOLLOW_ROUGHNESS=48', 'D4_MATTEX_HOLLOW_METAL=60',
        'D4_MATTEX_HOLLOW_LAYER=72', 'D4_S_uvNoiseSampler=%s' % ('s4' if druid else 's3')]
    return ('actor_ps_main', ['HeroHollow<%s>' % dissolve, alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('hollow_monster_opaque', 'hollow_monster_opaque_alphatest')
def _actor_hollow_monster(slot):
    # The transforms sit in the CBMatTex rows of textures 202, 11, 13, 48, 113 and 117, then the layer's UV.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_HOLLOW_EMISSIVE=28', 'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_HOLLOW_ALBEDO=40',
        'D4_MATTEX_HOLLOW_NORMAL=44', 'D4_MATTEX_HOLLOW_ROUGHNESS=48', 'D4_MATTEX_HOLLOW_METAL=52',
        'D4_MATTEX_HOLLOW_LAYER=56', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['HollowMonster', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


# The IGC procedural blood's normal map (graphs/actor_igc.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (52,) if i not in TEXTURE_ROLES})


@translator('IGC_opaque_pbr', 'IGC_opaque_pbr_FullPrecision', 'IGC_opaque_pbr_erode', 'IGC_opaque_pbr_rbd_vat',
            'IGC_doublesided_pbr', 'IGC_doublesided_pbr_FullPrecision')
def _actor_igc_pbr(slot):
    shader = slot['retail'][0]['shader']
    sets = {'IGC_opaque_pbr_erode': 'IgcPbrSetsErode', 'IGC_opaque_pbr_rbd_vat': 'IgcPbrSets14'}.get(shader,
                                                                                                   'IgcPbrSets12')
    normal = 'IgcPbrNormalScaled' if shader == 'IGC_opaque_pbr_FullPrecision' else 'IgcPbrNormal'
    if shader.startswith('IGC_doublesided'):
        coverage, test = 'IgcPbrEdgeDither', alpha_test(slot)
    elif shader == 'IGC_opaque_pbr_erode':
        coverage, test = 'IgcPbrErode', 'AlphaTestLessEqual'
    else:
        coverage, test = 'IgcPbrFade', alpha_test(slot)
    return ('actor_ps_main', ['IgcPbr<%s, %s, %s>' % (sets, normal, coverage), test, facing(slot),
                              clip_volume(slot)], actor_defines(slot) + ['D4_S_uvNoiseSampler=s3'])


@translator('item_opaque_parallax_iridescent', 'item_opaque_alphatest_parallax_iridescent_stone')
def _actor_item_parallax(slot):
    # The transforms sit in the CBMatTex rows of textures 98, 202, 107 and 11, in that order.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_GRADIENT_NOISE=12', 'D4_MATTEX_BUMP=28', 'D4_MATTEX_GRADIENT=32', 'D4_MATTEX_EMISSIVE=36',
        'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['ItemParallax', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


# ---- P30 actor_opaque (fork C) ------------------------------------------------------

@translator('companion_opaque', 'companion_opaque_alphatest', 'ambient_opaque', 'ambient_opaque_alphatest')
def _actor_companion(slot):
    if reads(slot, 'cb3', 62):
        return None  # the druid dissolve's permutation is not built
    graph = 'AmbientOpaque' if slot['retail'][0]['shader'].startswith('ambient') else 'CompanionOpaque'
    return ('actor_ps_main', [graph, alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


# The hero VFX layer's noises (graphs/actor_hero_vfx.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (197, 198) if i not in TEXTURE_ROLES})


@translator('hero_opaque_vfxLayer_vertAnim_noise_directional')
def _actor_hero_vfx_layer(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    # The gradient, shape and druid dissolve share s3; the distortion, noises and colour map s4.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=20', 'D4_MATTEX_VFX_NOISE2=24',
        'D4_MATTEX_VFX_DISTORTION=28', 'D4_MATTEX_VFX_EMISSIVE=32', 'D4_MATTEX_VFX_COLOR=56', 'D4_MATTEX_VFX_SHAPE=60']
    return ('actor_ps_main', ['HeroVfxLayer<%s>' % dissolve, alpha_test(slot), facing(slot), clip_volume(slot)],
            defines)


@translator('mount_opaque_crystal', 'mount_opaque_alphatest_crystal')
def _actor_mount_crystal(slot):
    return ('actor_ps_main', ['MountCrystal', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('pet_opaque', 'pet_opaque_alphatest', 'pet_opaque_motionBlur', 'pet_opaque_necroSkeleton',
            'pet_opaque_alphatest_necroSkeleton')
def _actor_pet(slot):
    glow = 'PetGlowNecro' if slot['retail'][0]['shader'].endswith('_necroSkeleton') else 'PetGlowNone'
    return ('actor_ps_main', ['PetOpaque<PetLayoutOpaque, MonsterOpacityAlbedo, %s>' % glow, alpha_test(slot),
                              facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_subsurface', 'mount_opaque_alphatest_subsurface')
def _actor_mount_subsurface(slot):
    return ('actor_subsurface_ps_main', ['MountSubsurface', 'MonsterTranslucency<MountLayoutSubsurface>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


# The spiritborn ruler's veil mask (graphs/actor_pet_ruler.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (204,) if i not in TEXTURE_ROLES})


@translator('pet_spiritborn_ruler_dissolve')
def _actor_pet_ruler(slot):
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_RULER_NOISE=16', 'D4_MATTEX_RULER_DISSOLVE=40']
    return ('actor_subsurface_ps_main', ['PetRuler', 'MonsterTranslucency<PetLayoutRuler>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], defines)


@translator('boss_vampire_vertAnim')
def _actor_boss_vampire(slot):
    return ('actor_subsurface_ps_main', ['BossVampire', 'MonsterTranslucency<BossVampireLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('monster_opaque_skin_layeredDissolve_vertAnim')
def _actor_monster_layered_vertanim(slot):
    layout = 'MonsterLayoutSkinLayeredVertAnim'
    return ('actor_subsurface_ps_main', ['MonsterSkin<%s, MonsterOpacityLayered>' % layout,
                                         'MonsterTranslucency<%s>' % layout, alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


@translator('hero_armorHair', 'hero_armorHair_store_high')
def _actor_hero_armor_hair(slot):
    dissolve = 'HairDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    layout = 'ArmorHairStore' if slot['retail'][0]['shader'].endswith('_store_high') else 'ArmorHairPlain'
    return ('actor_hair_ps_main', ['HeroArmorHair<%s, %s, %s>' % (dissolve, clip_volume(slot), layout),
                                   'AlphaTestGreaterEqual'], actor_defines(slot))


@translator('hero_opaque_cloth_twitch', 'hero_opaque_alphatest_cloth_twitch')
def _actor_hero_cloth_twitch(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    assert facing(slot) == 'FacingTwoSided', 'the anisotropic cloth root turns two-sided draws only'
    return ('actor_aniso_ps_main', ['HeroClothTwitch<%s>' % dissolve, alpha_test(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('monster_opaque_iridescent', 'monster_opaque_alphatest_iridescent')
def _actor_monster_iridescent(slot):
    # The iridescence ramp's sampler comes first and moves the rest up one.
    return ('actor_ps_main', ['MonsterIridescent<MonsterLayoutIridescent, MonsterOpacityAlbedo>', alpha_test(slot),
                              facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('pet_opaque_skin', 'pet_opaque_alphatest_skin')
def _actor_pet_skin(slot):
    return ('actor_subsurface_ps_main', ['PetSkin<MonsterLayoutSkin, MonsterOpacityAlbedo>',
                                         'MonsterTranslucency<MonsterLayoutSkin>', alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


# The water normal (graphs/actor_hero_water.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (50,) if i not in TEXTURE_ROLES})


@translator('hero_opaque_waterFlow', 'hero_opaque_alphatest_waterFlow')
def _actor_hero_water(slot):
    druid = reads(slot, 'cb3', 62)
    # The iridescence ramp's sampler comes first and moves the rest up one.
    return ('actor_ps_main', ['HeroWaterFlow<%s>' % ('HeroDissolveDruid' if druid else 'HeroDissolveOff'),
                              alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_dissolveSampler=s4'] + [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('item_opaque_flowGem', 'item_opaque_alphatest_flowGem')
def _actor_item_flow_gem(slot):
    # The distortion's transform (CBMatTex 32) is read before the emissive colour's (40).
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_GEM_DISTORTION=32', 'D4_MATTEX_EMISSIVE=40', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['ItemFlowGem', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('worldboss_treasurebeast', 'worldBoss_abysslord')
def _actor_world_boss(slot):
    # Without a subsurface mask (tex145) the whole skin is translucent.
    layout = 'WorldBossLayoutSubsurface' if 145 in slot['retail'][0]['textures'] else 'WorldBossLayout'
    translucency = ('MonsterTranslucency<%s>' if layout == 'WorldBossLayoutSubsurface'
                    else 'WorldBossTranslucency<%s>') % layout
    return ('actor_subsurface_ps_main', ['WorldBoss<%s>' % layout, translucency, alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


@translator('hero_opaque_twoEmissive', 'hero_opaque_alphatest_twoEmissive',
            'hero_opaque_twoEmissive_vertanim_pivotMove_Breathe')
def _actor_hero_two_emissive(slot):
    dissolve = 'HeroDissolveDruid' if reads(slot, 'cb3', 62) else 'HeroDissolveOff'
    return ('actor_ps_main', ['HeroSurface<%s, HeroTwoEmissiveLayout, HeroEmissiveTwo, HeroFinishNone>' % dissolve,
                              alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


# The effect overlay's roughness (graphs/actor_monster_overlay.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (115,) if i not in TEXTURE_ROLES})


@translator('monster_opaque_effectOverlay', 'monster_opaque_alphatest_effectOverlay')
def _actor_monster_effect_overlay(slot):
    # The distortion's transform (CBMatTex 16) is read before the emissive colour's (28).
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_OVERLAY_DISTORTION=16', 'D4_MATTEX_EMISSIVE=28', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['MonsterEffectOverlay', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


# The mounts' iridescence mask (graphs/actor_mount_iridescent.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (103,) if i not in TEXTURE_ROLES})


@translator('mount_opaque_iridescent', 'mount_opaque_alphatest_iridescent',
            'mount_opaque_alphatest_iridescent_pivotmovement')
def _actor_mount_iridescent(slot):
    # The iridescence ramp's sampler comes first and moves the rest up one.
    return ('actor_ps_main', ['MountIridescent<MountOpacityAlbedo>', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('monster_hair')
def _actor_monster_hair(slot):
    # No exposure map, so the blue noise's sampler is s1.
    return ('actor_hair_ps_main', ['MonsterHair', 'AlphaTestGreaterEqual'],
            ['D4_S_point=s1'] + [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('monster_opaque_twoEmissive', 'monster_opaque_alphatest_twoEmissive')
def _actor_monster_two_emissive(slot):
    layout = 'MonsterLayoutTwoEmissive'
    return ('actor_subsurface_ps_main', ['MonsterDissolveSurface<%s, MonsterOpacityAlbedo, MonsterFrontTwoEmissive>' % layout,
                                         'WorldBossTranslucency<%s>' % layout, alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_parallax_iridescent', 'mount_opaque_alphatest_parallax_iridescent')
def _actor_mount_parallax(slot):
    # The hero's rows: textures 98, 202, 11 and 107.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_GRADIENT_NOISE=12', 'D4_MATTEX_BUMP=28', 'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_GRADIENT=36',
        'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['MountSurface<MountOpacityAlbedo, HeroParallax, HeroParallaxIridescence>', alpha_test(slot),
                              facing(slot), clip_volume(slot)], defines)


@translator('merc_opaque')
def _actor_merc(slot):
    return ('actor_ps_main', ['MercOpaque', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


# The second and third scalar maps of the IGC subsurface (graphs/actor_igc_subsurface.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (216, 217) if i not in TEXTURE_ROLES})


@translator('IGC_opaque_subsurface_pbr_FullPrecision')
def _actor_igc_subsurface(slot):
    return ('actor_subsurface_spec_ps_main', ['IgcSubsurface', 'IgcTranslucency', alpha_test(slot), facing(slot),
                                              clip_volume(slot)], actor_defines(slot) + ['D4_S_uvNoiseSampler=s3'])


# ---- P24 vfx_actor_gbuffer (fork D) --------------------------------------------------

# The VFX uber's damage ramp (graphs/vfx_actor.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (91,) if i not in TEXTURE_ROLES})

#: The uber's UV sets in the order its vertex program packs them, two to a TEXCOORD from 8;
#: a set whose map the permutation lacks is left out (12 has two: the shape's and its alternative).
_VFX_UV_SETS = ((47, 'normal'), (112, 'roughness'), (97, 'noise1'), (98, 'noise2'), (116, 'metal'), (86, 'mask'),
                (120, 'ao'), (105, 'distortion'), (11, 'color'), (12, 'shape'), (93, 'colorMask'), (12, 'shapeAlt'),
                (94, 'dissolve'))


def vfx_uv_defines(slot):
    """Each UV set's place in the packed list, and the vertex fresnel's TEXCOORD after them."""
    textures = set(slot['retail'][0]['textures'])
    sets = [name for sid, name in _VFX_UV_SETS if sid in textures]
    return ['D4_VFX_PAIR_%s=%d' % (name, k) for k, name in enumerate(sets)] + [
        'D4_VFX_FRESNEL=%d' % (8 + (len(sets) + 1) // 2)]


@translator('vfx_actor_gBuffer_uber_lit_pbr_pbrTex', 'vfx_actor_gbuffer_uber_lit_pbr_pbrTex_skinEnabled')
def _vfx_actor_uber(slot):
    textures = slot['retail'][0]['textures']
    actor = 'VfxActorSkinned' if slot['retail'][0]['shader'].endswith('_skinEnabled') else 'VfxActorVertex'
    noise = 'VfxNoiseTwo' if 98 in textures else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in textures else 'VfxDistortionOff'
    return ('env_basic_ps_main', ['VfxActorUber<%s, %s, %s>' % (actor, noise, distortion), alpha_test(slot), facing(slot)],
            vfx_uv_defines(slot) + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                                    'D4_S_point=s3', 'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5'])


_VFX_TESTED_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                        'D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4']


@translator('vfx_actor_gbuffer_uber_lit_pbr_alphatest')
def _vfx_actor_uber_alphatest(slot):
    textures = slot['retail'][0]['textures']
    noise = 'VfxNoiseTwo' if 98 in textures else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in textures else 'VfxDistortionOff'
    return ('env_basic_ps_main', ['VfxActorUberTested<VfxActorVertex, %s, %s, VfxFormAlphaTest, VfxNormalPlain>' %
                                  (noise, distortion),
                                  alpha_test(slot), facing(slot)], vfx_uv_defines(slot) + _VFX_TESTED_SAMPLERS)


#: `_vertexAnim`'s vertex program packs its sets by its switches, not by the maps present:
#: each permutation's places, read from its pixel program.
_VFX_ANIM_UV_SETS = {
    0: dict(normal=0, noise1=1, mask=6, distortion=7, distortion2=8, color=9, shape=10, colorMask=12, shapeAlt=13,
            dissolve=15),
    3: dict(noise1=0, noise2=1, distortion=6, distortion2=7, color=8, shape=10, shapeAlt=12, normal=13, mask=14,
            colorMask=15, dissolve=16),
}


@translator('vfx_actor_gbuffer_uber_lit_pbr_vertexAnim_skinEnabled')
def _vfx_actor_uber_vertex_anim(slot):
    sets = _VFX_ANIM_UV_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    noise = 'VfxNoiseTwo' if 98 in slot['retail'][0]['textures'] else 'VfxNoiseOne'
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    return ('env_basic_ps_main', ['VfxActorUberTested<VfxActorSkinned, %s, VfxDistortionTwoMaps, VfxFormVertexAnim, '
                                  'VfxNormalPlain>' % noise,
                                  alpha_test(slot), facing(slot)], defines + _VFX_TESTED_SAMPLERS)


@translator('vfx_actor_gBuffer_simulation_lit_pbr', 'vfx_actor_blend_simulation_lit_pbr')
def _vfx_actor_simulation(slot):
    form = 'VfxSimulationBlend' if 'blend' in slot['retail'][0]['shader'] else 'VfxSimulationDithered'
    return ('vfx_translucent_ps_main', ['VfxActorSimulation<%s>' % form, alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_point=s2'])


#: The rope's sets by permutation (bit 0 colour gradient, 1 distortion map, 2 noise 2):
#: each map's (per-meter, base) places, read from its pixel program.
_VFX_ROPE_UV_SETS = {
    0: dict(color=(11, 9), dissolve=(0, 13), mask=(8, 7), noise1=(6, 4), normal=(2, 1), roughness=(5, 3), shape=(12, 10)),
    1: dict(dissolve=(1, 11), mask=(8, 7), noise1=(6, 4), normal=(2, 0), roughness=(5, 3), shape=(10, 9)),
    2: dict(color=(13, 11), dissolve=(0, 15), distortion=(10, 9), mask=(8, 7), noise1=(6, 4), normal=(2, 1),
            roughness=(5, 3), shape=(14, 12)),
    3: dict(dissolve=(0, 13), distortion=(10, 9), mask=(8, 7), noise1=(6, 4), normal=(2, 1), roughness=(5, 3),
            shape=(12, 11)),
    4: dict(color=(13, 11), dissolve=(0, 15), mask=(10, 9), noise1=(6, 4), noise2=(8, 7), normal=(2, 1),
            roughness=(5, 3), shape=(14, 12)),
    5: dict(dissolve=(0, 13), mask=(10, 9), noise1=(6, 4), noise2=(8, 7), normal=(2, 1), roughness=(5, 3),
            shape=(12, 11)),
    7: dict(dissolve=(0, 15), distortion=(12, 11), mask=(10, 9), noise1=(6, 4), noise2=(8, 7), normal=(2, 1),
            roughness=(5, 3), shape=(14, 13)),
}


@translator('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_pbrTex')
def _vfx_rope_uber(slot, table=_VFX_ROPE_UV_SETS, normal='VfxNormalPlain'):
    perm = slot['retail'][0]['perm']
    sets = table.get(perm)
    if sets is None:
        return None
    noise = 'VfxNoiseTwo' if perm & 4 else 'VfxNoiseOne'
    distortion = 'VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff'
    color = 'VfxRopeColorGradient' if perm & 1 else 'VfxRopeColorMapped'
    defines = []
    for name, (pm, base) in sets.items():
        defines += ['D4_VFX_PAIR_%sPM=%d' % (name, pm), 'D4_VFX_PAIR_%s=%d' % (name, base)]
    return ('env_basic_ps_main', ['VfxRopeUber<%s, %s, %s, %s>' % (noise, distortion, color, normal), alpha_test(slot),
                                  facing(slot)],
            defines + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3'])


# ---- P30 vfx_actor_gbuffer (fork D) ----

#: `_dissolveNormal_`'s rope sets, as _VFX_ROPE_UV_SETS (its sets move with the normal's).
_VFX_ROPE_DN_UV_SETS = {
    1: dict(dissolve=(1, 11), mask=(8, 7), noise1=(6, 4), normal=(2, 0), roughness=(5, 3), shape=(10, 9)),
    2: dict(color=(13, 11), dissolve=(0, 15), distortion=(10, 9), mask=(8, 7), noise1=(6, 4), normal=(2, 1),
            roughness=(5, 3), shape=(14, 12)),
    3: dict(dissolve=(1, 13), distortion=(10, 9), mask=(8, 7), noise1=(6, 4), normal=(2, 0), roughness=(5, 3),
            shape=(12, 11)),
    4: dict(color=(13, 11), dissolve=(0, 15), mask=(10, 9), noise1=(6, 4), noise2=(8, 7), normal=(2, 1),
            roughness=(5, 3), shape=(14, 12)),
    5: dict(dissolve=(1, 13), mask=(10, 9), noise1=(6, 4), noise2=(8, 7), normal=(2, 0), roughness=(5, 3),
            shape=(12, 11)),
    7: dict(dissolve=(0, 15), distortion=(12, 11), mask=(10, 9), noise1=(6, 4), noise2=(8, 7), normal=(2, 1),
            roughness=(5, 3), shape=(14, 13)),
}


@translator('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_dissolveNormal_pbrTex')
def _vfx_rope_dissolve_normal(slot):
    return _vfx_rope_uber(slot, _VFX_ROPE_DN_UV_SETS, 'VfxNormalDissolve')


def vfx_actor_policies(slot):
    """The uber's actor, noise and distortion policies, from the shader and its maps."""
    r = slot['retail'][0]
    actor = 'VfxActorVertex' if declares_texcoord(slot, 7) else 'VfxActorSkinned'
    noise = 'VfxNoiseTwo' if 98 in r['textures'] else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in r['textures'] else 'VfxDistortionOff'
    return actor, noise, distortion


def vfx_pairs(sets, slot, fresnel=None):
    return ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + [
        'D4_VFX_FRESNEL=%d' % (last_texcoord(slot) if fresnel is None else fresnel)]


#: The `_vertexAnim` forms' sets by shader and permutation, read from each pixel program
#: (their vertex programs pack by switches, not by the maps present).
_VFX_FORM_UV_SETS = {
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 0):
        dict(normal=0, roughness=1, noise1=2, metal=6, mask=8, color=9, shape=10, colorMask=12, shapeAlt=13, dissolve=15),
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 3):
        dict(noise1=0, noise2=1, color=6, shape=8, shapeAlt=10, normal=11, roughness=12, metal=13, mask=14, colorMask=15,
             dissolve=16),
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 6):
        dict(noise1=0, distortion=5, color=6, shape=8, shapeAlt=10, normal=11, roughness=12, metal=13, mask=14,
             colorMask=15, dissolve=16),
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 9):
        dict(noise1=0, noise2=1, distortion=6, color=7, shape=9, shapeAlt=11, normal=12, roughness=13, metal=14, mask=15,
             colorMask=16, dissolve=17),
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 0):
        dict(normal=0, noise1=1, mask=6, color=7, shape=8, colorMask=10, shapeAlt=11, dissolve=13),
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 1):
        dict(normal=0, noise1=1, noise2=2, mask=7, color=8, shape=9, colorMask=11, shapeAlt=12, dissolve=14),
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 2):
        dict(normal=0, noise1=1, mask=6, distortion=7, color=8, shape=9, colorMask=11, shapeAlt=12, dissolve=14),
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 3):
        dict(normal=0, noise1=1, noise2=2, mask=7, distortion=8, color=9, shape=10, colorMask=12, shapeAlt=13, dissolve=15),
    ('vfx_actor_gbuffer_uber_lit_dithered', 0):
        dict(normal=0, roughness=1, noise1=2, metal=6, mask=8, color=9, shape=10, colorMask=12, shapeAlt=13, dissolve=15),
    ('vfx_actor_gbuffer_uber_lit_dithered', 1):
        dict(noise1=0, noise2=1, color=6, shape=8, shapeAlt=10, normal=11, roughness=12, metal=13, mask=14, colorMask=15,
             dissolve=16),
    ('vfx_actor_gbuffer_uber_lit_dithered', 3):
        dict(noise1=0, noise2=1, distortion=6, color=7, shape=9, shapeAlt=11, normal=12, roughness=13, metal=14, mask=15,
             colorMask=16, dissolve=17),
    ('vfx_actor_gbuff_dithered_uber_lit_pbr', 0):
        dict(normal=0, noise1=1, color=2, shape=3, shapeAlt=4, colorMask=5, dissolve=6, mask=7),
    ('vfx_actor_gbuff_dithered_uber_lit_pbr', 2):
        dict(normal=0, noise1=1, mask=2, distortion=3, color=4, shape=5, colorMask=6, shapeAlt=7, dissolve=8),
    ('vfx_actor_gbuff_dithered_uber_lit_pbr', 3):
        dict(normal=0, noise1=1, noise2=2, mask=3, distortion=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9),
}


def vfx_form_sets(slot):
    r = slot['retail'][0]
    return _VFX_FORM_UV_SETS.get((r['shader'], r['perm']))


_VFX_DITHERED_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
                          'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5']


@translator('vfx_actor_gBuffer_uber_lit_pbr_dissolveEdge')
def _vfx_actor_uber_dissolve_edge(slot):
    return ('env_basic_ps_main', ['VfxActorUberDissolveEdge<%s, %s, %s>' % vfx_actor_policies(slot), alpha_test(slot),
                                  facing(slot)], vfx_uv_defines(slot) + _VFX_DITHERED_SAMPLERS)


@translator('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 'vfx_actor_gBuffer_uber_lit_pbr_vertexAnim')
def _vfx_actor_uber_anim(slot):
    sets = vfx_form_sets(slot)
    if sets is None:
        return None
    pbr = 'VfxPbrMapped' if 112 in slot['retail'][0]['textures'] else 'VfxPbrConstant'
    return ('env_basic_ps_main', ['VfxActorUberAnim<%s, %s, %s, %s>' % (*vfx_actor_policies(slot), pbr),
                                  alpha_test(slot), facing(slot)], vfx_pairs(sets, slot) + _VFX_DITHERED_SAMPLERS)


@translator('vfx_actor_gbuffer_uber_lit_pbr_dissolveNormal')
def _vfx_actor_uber_dissolve_normal(slot):
    return ('env_basic_ps_main', ['VfxActorUberTested<%s, %s, %s, VfxFormAlphaTest, VfxNormalDissolve>' %
                                  vfx_actor_policies(slot), alpha_test(slot), facing(slot)],
            vfx_uv_defines(slot) + _VFX_TESTED_SAMPLERS)


@translator('vfx_actor_gbuffer_uber_lit_dithered', 'vfx_actor_gbuff_dithered_uber_lit_pbr')
def _vfx_actor_uber_dithered(slot):
    sets = vfx_form_sets(slot)
    if sets is None:
        return None
    form = 'VfxFormShapeDithered' if 'gbuff_dithered' in slot['retail'][0]['shader'] else 'VfxFormDithered'
    return ('env_basic_ps_main', ['VfxActorUberTested<%s, %s, %s, %s, VfxNormalPlain>' %
                                  (*vfx_actor_policies(slot), form), alpha_test(slot), facing(slot)],
            vfx_pairs(sets, slot) + _VFX_DITHERED_SAMPLERS)


@translator('vfx_ferro_fluid_puddle2', 'vfx_ferro_fluid_puddle_fixed_Z')
def _vfx_ferro_fluid_puddle(slot):
    normal = 'VfxFerroNormalMoved' if slot['retail'][0]['shader'].endswith('_fixed_Z') else 'VfxFerroNormalStill'
    return ('env_basic_ps_main', ['VfxFerroFluidPuddle<%s>' % normal, alpha_test(slot), facing(slot)],
            _VFX_DITHERED_SAMPLERS)


@translator('sorc_hydra')
def _vfx_sorc_hydra(slot):
    return ('env_basic_ps_main', ['VfxSorcHydra', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_vfxShapeSampler=s4'])


@translator('vfx_actor_gbuffer_simple_lit_pbr_motionBlur_skinEnabled')
def _vfx_simple_hit_flash(slot):
    return ('env_basic_ps_main', ['VfxSimpleHitFlash', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_vfxNoiseSampler=s4'])


@translator('vfx_actor_gBuffer_unique_basic_lit_pbr_skinEnabled',
            'vfx_actor_gBuffer_unique_detailNormal_motionBlur_skinEnabled')
def _vfx_unique(slot):
    layout = 'VfxUniqueDetailNormal' if 'detailNormal' in slot['retail'][0]['shader'] else 'VfxUniqueBasic'
    return ('env_basic_ps_main', ['VfxUnique<%s>' % layout, alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_vfxNoiseSampler=s4'])


@translator('vfx_hollow_goop_liquid_rope')
def _vfx_goop_rope(slot):
    return ('env_basic_ps_main', ['VfxGoopRope', alpha_test(slot), 'VfxGoopFacing'],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3'])


# ---- P30 env_layered, SpeedTree, BelialFade (fork B) ----

@translator('scene_def_gbuff_layered_2_directional_blend_BelialFade')
def _env_layered_2dir_belial(slot):
    return 'env_layered_ps_main', ['EnvLayered2BelialFade', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_mask_blend_BelialFade')
def _env_layered_mask_blend_belial(slot):
    return 'env_layered_ps_main', ['EnvLayered2MaskBlendBelialFade', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_edgeTranslucency_BelialFade')
def _env_layered_ice_belial(slot):
    return ('env_layered_translucent_ps_main', ['EnvLayered1EdgeTranslucencyBelialFade', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_BelialFade')
def _env_basic_belial(slot):
    return 'env_basic_ps_main', ['EnvBelialFadeBasic', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_vertanim_banner_alphatest_doubleSide_BelialFade')
def _env_banner_belial(slot):
    return 'env_layered_translucent_ps_main', ['EnvBannerBelialFade', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_emissive_BelialFade')
def _env_scene_emissive_belial(slot):
    return ('env_view_ps_main', ['EnvSceneEmissiveBelialFade', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2'])


@translator('speed_tree_8_alpha_BelialFade')
def _speedtree_belial(slot):
    if frozenset(slot['retail'][0]['textures']) != _SPEEDTREE_TEXTURES | {46}:
        return None
    blended = 'true' if reads_vector(slot, 'EnvBlendColor') else 'false'
    return 'speedtree_ps_main', ['SpeedTreeAlphaBelialFade<%s>' % blended], ['D4_S_pigmentSampler=s2']


@translator('scene_def_gbuff_layered_directional_blend_vertAnim_hatred')
def _env_layered_1dir_hatred(slot):
    return 'env_layered_ps_main', ['EnvLayered1Hatred', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_worldPositionBlend')
def _env_layered_2_world_blend(slot):
    return 'env_layered_ps_main', ['EnvLayered2WorldBlend', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend')
def _env_layered_1dir_vat_rigid(slot):
    return 'env_layered_ps_main', ['EnvLayered1VatRigid', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_edgeTranslucency')
def _env_layered_2_edge_translucency(slot):
    return ('env_layered_translucent_ps_main', ['EnvLayered2EdgeTranslucency', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


# SpeedTree's force-sim map (graphs/speedtree_emissive.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (191,) if i not in TEXTURE_ROLES})


@translator('speed_tree_8_alpha_emissive_pbr', 'speed_tree_9_alpha_emissive_pbr')
def _speedtree_emissive(slot):
    if frozenset(slot['retail'][0]['textures']) != _SPEEDTREE_TEXTURES | {11, 86, 191}:
        return None
    blended = 'true' if reads_vector(slot, 'EnvBlendColor') else 'false'
    return ('speedtree_tested_ps_main', ['SpeedTreeEmissive<%s>' % blended, alpha_test(slot)],
            ['D4_S_pigmentSampler=s2'])


@translator('prop_def_gbuff_layered_2_directional_blend_alphatest',
            'prop_def_gbuff_layered_2_directional_blend_alphatest_doublesided')
def _env_layered_2_prop_alphatest(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered2AlphaTest', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_alphatest_vertAnim')
def _env_layered_2_alphatest_vertanim(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered2AlphaTestVertAnim', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_layered_2_directional_blend_dissolve')
def _env_layered_2_prop_dissolve(slot):
    return ('env_layered_ps_main', ['EnvLayered2PropDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred')
def _env_layered_2_hatred(slot):
    return 'env_layered_ps_main', ['EnvLayered2Hatred', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_emissive')
def _env_layered_2_hatred_emissive(slot):
    return ('env_layered_ps_main', ['EnvLayered2HatredEmissive', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s2'])


@translator('scene_def_gbuff_layered_2_directional_blend_vertanim_breathing')
def _env_layered_2_breathing(slot):
    return 'env_layered_ps_main', ['EnvLayered2Breathing', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_vertAnim')
def _env_layered_1dir_vertanim(slot):
    return 'env_layered_ps_main', ['EnvLayered1Directional', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_alphattest_vertAnim')
def _env_layered_1dir_alphatest_vertanim(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered1AlphaTestVertAnim', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_vertanim_worms', 'scene_def_gbuff_basic_vertanim_worms_doublesided')
def _env_layered_1dir_worms(slot):
    return 'env_layered_ps_main', ['EnvLayered1Worms', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_HSVcontrol')
def _env_layered_2_hsv_control(slot):
    return 'env_layered_ps_main', ['EnvLayered2HsvControl', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_tree_8_alpha_pbr')
def _speedtree_static_pigment(slot):
    # Permutation 2's (slot 74); permutation 0 (slot 53, on the same maps) is another graph.
    r = slot['retail'][0]
    if r['perm'] != 2 or frozenset(r['textures']) != {1, 3, 17, 40, 62, 104, 109}:
        return None
    return 'speedtree_tested_ps_main', ['SpeedTree8AlphaStatic', alpha_test(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_translucency')
def _env_layered_2_screen_translucency(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered2ScreenTranslucency', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend_dissolve')
def _env_layered_vat_dissolve(slot):
    return ('env_layered_ps_main', ['EnvLayered1VatRigidDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


TEXTURE_ROLES.update({i: 'tex%d' % i for i in (16,) if i not in TEXTURE_ROLES})


@translator('scene_def_gbuff_layered_2_directional_blend_skittering')
def _env_layered_2_skittering(slot):
    return ('env_layered_ps_main', ['EnvLayered2Skittering', alpha_test(slot), facing(slot)],
            ['D4_S_skitterSampler=s2', 'D4_S_skitterColorSampler=s3'])


# ---- declarations as defines --------------------------------------------------------

def _width_type(row: list) -> str:
    n = bin(row[3]).count('1')
    if row[0] == 'SV_IsFrontFace':
        return 'bool'
    base = {1: 'uint', 2: 'int', 3: 'float'}[row[6]]
    return base if n == 1 else '%s%d' % (base, n)


def transport_defines(slot: dict, out: bool = False) -> list:
    rows = {(t[0], t[1]): t for t in slot['measured']['transport']}
    order = slot['measured']['order']['out' if out else 'in']
    d = []
    for n, (sem, idx, interp) in enumerate(order):
        row = rows[(sem, idx)]
        name = sem if sem.startswith('SV_') and sem != 'SV_Target' else '%s%d' % (sem, idx)
        d += ['D4_IO_%d=1' % n, 'D4_IO_%d_TYPE=%s' % (n, _width_type(row)), 'D4_IO_%d_SEM=%s' % (n, name),
              'D4_IO_AT_%s%d=io%d' % (sem.upper(), idx, n)]
        if INTERP.get(interp) and sem != 'SV_Position':
            d.append('D4_IO_%d_INTERP=%s' % (n, INTERP[interp]))
    return d


def texture_defines(slot: dict) -> list:
    d = []
    for k, sid in enumerate(slot['retail'][0]['textures']):
        role = TEXTURE_ROLES.get(sid)
        if role:
            d.append('D4_T_%s=t%d' % (role, k))
    return d


def camel(name: str) -> str:
    return ''.join(w[:1].upper() + w[1:] for w in re.split(r'[^0-9A-Za-z]+', name) if w)


_PARAMS = None
_USED = None


def used_values() -> set:
    """Every `mat(Name)` the module reads: a zero in types/material_defaults.slang, and a
    define in each slot whose shader has it."""
    global _USED
    if _USED is None:
        _USED = set()
        for f in MODULE_DIR.rglob('*.slang'):
            _USED |= set(re.findall(r'\bmat\(\s*(\w+)\s*\)', f.read_text('utf-8')))
    return _USED


def material_defines(slot: dict) -> list:
    global _PARAMS
    if _PARAMS is None:
        _PARAMS = json.loads((PERMS / '_params.json').read_text('utf-8'))
    p = _PARAMS.get(params_key(slot), {'scalars': [], 'vectors': []})
    at = {}
    for i, n in enumerate(p['scalars']):
        at.setdefault(camel(n), 'gCommon[%d].%s' % (10 + i // 4, 'xyzw'[i % 4]))
    for j, n in enumerate(p['vectors']):
        at.setdefault(camel(n), 'gCommon[%d]' % (36 + j))
    # A value the slot's shader lacks takes types/material_defaults.slang's 0: the behaviour
    # check catches a graph that needs it.
    return ['D4_MAT_%s=%s' % (n, at[n]) for n in sorted(used_values()) if n in at]


MATERIAL_DEFAULTS = MODULE_DIR / 'types' / 'material_defaults.slang'


def write_material_defaults() -> None:
    """types/material_defaults.slang: a zero for every value the module reads, which a
    slot's own define replaces. A define each would pass Windows' command-line limit."""
    global _PARAMS
    if _PARAMS is None:
        _PARAMS = json.loads((PERMS / '_params.json').read_text('utf-8'))
    vectors = {camel(n) for q in _PARAMS.values() for n in q['vectors']}
    lines = ['// SPDX-License-Identifier: BSD-3-Clause', '// Copyright (c) 2026, Fernando Sahmkow',
             '// See LICENSE in the repository root for full terms.', '//',
             '// Generated by compile_all_d4.py from every mat() the module reads; do not edit.',
             '// A value the slot\'s shader lacks reads 0 (a vector, if any shader declares it one).',
             '', 'implementing d4_shaders;', '']
    for n in sorted(used_values()):
        lines += ['#ifndef D4_MAT_%s' % n,
                  ('static const float4 D4_MAT_%s = float4(0.0, 0.0, 0.0, 0.0);' if n in vectors else
                   'static const float D4_MAT_%s = 0.0;') % n, '#endif']
    text = '\n'.join(lines) + '\n'
    if MATERIAL_DEFAULTS.exists() and MATERIAL_DEFAULTS.read_text('utf-8') == text:
        return
    # Another compile may be reading it: write beside it, then swap.
    tmp = MATERIAL_DEFAULTS.with_suffix('.%d.tmp' % os.getpid())
    tmp.write_text(text, 'utf-8', newline='\n')
    for _ in range(50):
        try:
            tmp.replace(MATERIAL_DEFAULTS)
            return
        except PermissionError:
            time.sleep(0.1)
    tmp.unlink()
    raise RuntimeError('could not write %s' % MATERIAL_DEFAULTS)


def stream_defines(slot: dict) -> list:
    """A vertex slot's inputs, as types/streams.slang takes them: one element per
    `measured.order.in` entry, a matrix's rows (consecutive indices of one
    semantic that are no element of their own) as one array."""
    rows = slot['measured']['streams']
    elems = [(s, i) for s, i, _ in slot['measured']['order']['in']]
    at = {(t[0], t[1]): k for k, t in enumerate(rows)}
    d = []
    for n, (sem, idx) in enumerate(elems):
        k = at[(sem, idx)]
        count = 1
        while (k + count < len(rows) and rows[k + count][0] == sem and rows[k + count][1] == idx + count
               and (sem, idx + count) not in elems):
            count += 1
        name = sem if sem.startswith('SV_') else '%s%d' % (sem, idx)
        d += ['D4_IN_%d=1' % n, 'D4_IN_%d_TYPE=%s' % (n, _width_type(rows[k])), 'D4_IN_%d_SEM=%s' % (n, name)]
        if count > 1:
            d.append('D4_IN_%d_ROWS=[%d]' % (n, count))
            d += ['D4_IN_AT_%s%d=in%d[%d]' % (sem.upper(), idx + r, n, r) for r in range(count)]
        else:
            d.append('D4_IN_AT_%s%d=in%d' % (sem.upper(), idx, n))
    return d


def vertex_spec(slot: dict) -> Spec | None:
    """A vertex program is shared by every shader whose graph routes its vertex
    the same way, so any of its shaders with a translator names it; two that
    disagree are an error. A translator may decline a program its graphs do not cover."""
    specs = {}
    for r in slot['retail']:
        fn = VERTEX_TRANSLATORS.get(r['shader'])
        spec = fn(slot) if fn is not None else None
        if spec is not None:
            entry, specialize = spec
            specs.setdefault((entry, tuple(specialize)), []).append(r['shader'])
    if not specs:
        return None
    if len(specs) > 1:
        raise ValueError('vertex slot %d: its shaders disagree: %s' % (slot['slot'], specs))
    entry, specialize = next(iter(specs))
    return Spec(entry, list(specialize), stream_defines(slot) + transport_defines(slot, out=True) +
                texture_defines(slot) + material_defines(slot))


def frame_spec(bundle: str, slot: dict) -> Spec | None:
    """A frame program has no material: its spec is its root and what it declares. Its
    textures and samplers sit at the registers its root names (its slot ids are the
    engine's, not a material's)."""
    stage = bundle.split('_')[0]
    specs = set()
    for r in slot['retail']:
        fn = FRAME_TRANSLATORS.get((stage, r['shader']))
        if fn:
            entry, specialize, *extra = fn(slot)
            specs.add((entry, tuple(specialize), tuple(extra[0] if extra else ())))
    if not specs:
        return None
    if len(specs) > 1:
        raise ValueError('%s slot %d: its shaders disagree: %s' % (bundle, slot['slot'], specs))
    entry, specialize, extra = next(iter(specs))
    defines = {'ps': lambda: transport_defines(slot),
               'vs': lambda: stream_defines(slot) + transport_defines(slot, out=True),
               'cs': lambda: []}[stage]()
    textures = ['D4_T_pass%d=t%d' % (sid, k) for k, sid in enumerate(slot['retail'][0]['textures'])]
    # The module compiles whole: the graphs' values read 0 here.
    return Spec(entry, list(specialize), defines + textures + material_defines(slot) + list(extra))


def spec_of(bundle: str, slot: dict) -> Spec | None:
    if bundle.endswith('_frame'):
        return frame_spec(bundle, slot)
    if bundle.startswith('vs'):
        return vertex_spec(slot)
    table = PREPASS_TRANSLATORS if bundle.endswith('_prepass') else TRANSLATORS
    fn = table.get(slot['retail'][0]['shader'])
    if fn is None:
        return None
    # A translator may add defines of its own: the s-registers of its graph's samplers.
    # It may also decline a permutation its graphs do not cover (None).
    spec = fn(slot)
    if spec is None:
        return None
    entry, specialize, *extra = spec
    defines = transport_defines(slot) + texture_defines(slot) + material_defines(slot) + (extra[0] if extra else [])
    return Spec(entry, specialize, defines)


# ---- pre-pass translators -----------------------------------------------------------
# A shader's depth pre-pass (its pass 1), keyed by shader. Its vertex programs are
# the vertex translators'.

PREPASS_TRANSLATORS: dict = {
    'speed_tree_8_alpha_pbr': lambda slot: ('speedtree_prepass_ps_main', ['SpeedTree8LeafDepth'],
                                            ['D4_S_pigmentSampler=s2']),
    'speed_tree_8_alpha_BelialFade': lambda slot: ('speedtree_prepass_ps_main', ['SpeedTree8LeafDepthBelialFade'],
                                                   ['D4_S_pigmentSampler=s2']),
}


# ---- frame translators --------------------------------------------------------------
# Keyed by (stage, shader): a frame shader's programs of each stage are one slot each.
# A translator returns (entry, specialize[, defines]).

FRAME_TRANSLATORS: dict = {}


def frame_translator(stage, *shaders):
    def wrap(fn):
        for s in shaders:
            assert (stage, s) not in FRAME_TRANSLATORS, s
            FRAME_TRANSLATORS[(stage, s)] = fn
        return fn
    return wrap


_LIGHTS = ('gbuffer_light_point', 'gbuffer_light_spot', 'gbuffer_light_capsule', 'gbuffer_light_monster_cyl',
           'gbuffer_light_dir_shadow_cascade', 'gbuffer_light_ibl_env', 'gbuffer_light_ibl_env_sh')
frame_translator('vs', *_LIGHTS, 'ibl_splitsum_generate', 'PostFX ToneMap DisplayMap')(
    lambda slot: ('frame_screen_vs_main', []))
for _shader, _entry in {
    'gbuffer_light_point': 'light_point_ps_main',
    'gbuffer_light_spot': 'light_spot_ps_main',
    'gbuffer_light_capsule': 'light_capsule_ps_main',
    'gbuffer_light_monster_cyl': 'light_character_ps_main',
    'gbuffer_light_dir_shadow_cascade': 'light_sun_ps_main',
    'gbuffer_light_ibl_env': 'light_ibl_env_ps_main',
    'gbuffer_light_ibl_env_sh': 'light_ibl_sh_ps_main',
    'ibl_splitsum_generate': 'splitsum_ps_main',
    'PostFX ToneMap DisplayMap': 'display_map_ps_main',
}.items():
    frame_translator('ps', _shader)((lambda e: lambda slot: (e, []))(_entry))
frame_translator('cs', 'PostFX Build CLUT BT709')(lambda slot: ('build_clut_cs_main', []))


# ---- vertex translators -------------------------------------------------------------

VERTEX_TRANSLATORS: dict = {}


def vertex_translator(*shaders):
    def wrap(fn):
        for s in shaders:
            assert s not in VERTEX_TRANSLATORS, s
            VERTEX_TRANSLATORS[s] = fn
        return fn
    return wrap


def normal_frame(slot: dict) -> str:
    """The instance's normal matrix where the program reads it, else view . world
    (Remesh declares the rows but leaves them unread)."""
    reads_matrix = any(t[0] == 'TEXCOORD' and t[1] == 13 and t[4] for t in slot['measured']['streams'])
    return 'InstanceNormalMatrix' if reads_matrix else 'WorldViewFrame'


def _instanced(graph):
    return lambda slot: ('instanced_vs_main', [graph, normal_frame(slot)])


for _graph, _shaders in {
    'Uv0Only': ('Remesh', 'Remesh_water', 'scene_def_gbuff_layered_bidirectional'),
    'UvSetsRaw': ('scene_def_gbuff_layered_2_mask_blend', 'scene_def_gbuff_layered_directional_blend'),
    'BasicUvs': ('scene_def_gbuff_basic', 'scene_def_gbuff_basic_alphatest',
                 'scene_def_gbuff_basic_alphatest_doublesided', 'scene_def_gbuff_basic_doublesided'),
    'BlendDirUvs': ('scene_def_gbuff_blenddir', 'scene_def_gbuff_blenddir_alphablend'),
    'Layered2Uvs': ('scene_def_gbuff_layered_2_directional_blend',),
    'Layered2VtexUvs': ('scene_def_gbuff_layered_2_directional_blend_vtex',),
    'Layered2AlbedoOnlyUvs': ('scene_def_gbuff_layered_2_directional_blend_albedoOnly',),
    'Layered2SoftBlendUvs': ('scene_def_gbuff_layered_2_directional_blend_softBlendControl',
                             'scene_def_gbuff_layered_2_directional_blend_worldPositionLine'),
    'Layered2TranslucencyUvs': ('scene_def_gbuff_layered_2_directional_blend_physicalTranslucency',),
    'LayeredEmissiveMultUvs': ('scene_def_gbuff_layered_directional_blend_emissive_mult',),
    'BasicUvScaleUvs': ('scene_def_gbuff_basic_uvscale',),
    'Layered2TilingScaleUvs': ('scene_def_gbuff_layered_2_directional_blend_tilingScaleBB',
                               'scene_def_gbuff_layered_2_directional_blend_tilingScaleBB_worldPositionLine'),
}.items():
    vertex_translator(*_shaders)(_instanced(_graph))

# The props: one draw each, skinned through the segment's palette.
for _graph, _shaders in {
    'BlendDirUvs': ('prop_def_gbuff_basic', 'prop_def_gbuff_basic_bluenoise_alphatest',
                    'prop_def_gbuff_basic_bluenoise_alphatest_doublesided',
                    'prop_def_gbuff_basic_bluenoise_alphatest_doublesided_masking_nearMask',
                    'prop_def_gbuff_basic_bluenoise_alphatest_masking_nearMask', 'prop_def_gbuff_basic_darken',
                    'prop_def_gbuff_basic_daylight_compensated_emiss', 'prop_def_gbuff_basic_distancefade',
                    'prop_def_gbuff_basic_doublesided', 'prop_def_gbuff_basic_iridescence',
                    'prop_def_gbuff_basic_masking_nearMask', 'prop_def_gbuff_basic_noalpha',
                    'prop_def_gbuff_basic_vertAnim_vat_soft_body_deformation_noAnim', 'prop_def_gbuff_blenddir',
                    'prop_def_gbuff_blenddir_bluenoise_alphatest', 'prop_def_gbuff_blenddir_bluenoise_alphatest_doublesided'),
    'PropDissolveUvs': ('prop_def_gbuff_basic_bluenoise_alphatest_dissolve',
                        'prop_def_gbuff_basic_bluenoise_alphatest_dissolve_doublesided', 'prop_def_gbuff_basic_dissolve',
                        'prop_def_gbuff_blenddir_dissolve'),
    'UvSetsRaw': ('prop_def_gbuff_layered_2_directional_blend_edgeTranslucency', 'prop_def_gbuff_layered_2_mask_blend',
                  'prop_def_gbuff_layered_directional_blend'),
    'Layered2AlbedoOnlyUvs': ('prop_def_gbuff_layered_2_directional_blend_albedoOnly',),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: ('object_vs_main', [g]))(_graph))


# The actors, on the props' root. Where the raw normal goes (the TEXCOORD from 10 that carries
# xyz alone) and how many UV transforms follow it are read from the slot.
def _actor_uvs(slot: dict) -> str:
    normal = next((t[1] for t in slot['measured']['transport'] if t[0] == 'TEXCOORD' and t[1] >= 10 and t[3] == 7), 0)
    count = len([r for r in slot['measured']['rows'].get('cb8', []) if r % 4 == 0])
    return 'ActorUvs<%d, %d>' % (normal, count)


vertex_translator(
    'hero_opaque', 'hero_opaque_alphatest', 'hero_opaque_alphatest_cloth', 'hero_opaque_cloth',
    'hero_opaque_cloth_iridescent_dithered', 'hero_opaque_ditherBlur', 'hero_opaque_dithered', 'merc_opaque',
    'mount_opaque_subsurface_celestial', 'treasure_goblin_gemstone', 'item_opaque', 'item_opaque_alphatest',
    'item_opaque_dithered', 'ambient_opaque', 'ambient_opaque_alphatest', 'monster_opaque', 'monster_opaque_alphatest',
    'monster_opaque_alphatest_doubleSided', 'monster_opaque_dissolve', 'monster_opaque_emissive_pulseVertically',
    'monster_opaque_mummy_flesh', 'npc_opaque', 'npc_opaque_alphatest', 'npc_opaque_alphatest_mixed', 'npc_opaque_mixed',
    'pet_opaque', 'pet_opaque_alphatest', 'pet_opaque_alphatest_necroSkeleton', 'pet_opaque_motionBlur',
    'pet_opaque_necroSkeleton', 'companion_opaque_alphatest_skin', 'companion_opaque_skin',
    'monster_opaque_alphatest_skin', 'monster_opaque_alphatest_skin_doubleSided', 'monster_opaque_skin',
    'monster_opaque_skin_dissolve', 'monster_skin_frozenSwipe', 'pet_opaque_alphatest_skin', 'pet_opaque_skin',
    'IGC_POP_torch_cloth_opaque_pbr', 'mount_opaque', 'mount_opaque_alphatest', 'mount_opaque_pbr_ditherBlur',
    'companion_opaque', 'companion_opaque_alphatest', 'companion_opaque_alphatest_cloth', 'npc_opaque_alphatest_skin',
    'npc_opaque_skin', 'treasure_goblin_gold', 'hero_opaque_alphatest_cloth_iridescent',
    'hero_opaque_alphatest_iridescent', 'hero_opaque_cloth_iridescent', 'hero_opaque_iridescent',
    'hero_opaque_subsurface_celestial', 'merc_opaque_cloth', 'item_opaque_pbr_crystal', 'item_opaque_subsurface',
    'item_opaque_alphatest_cloth', 'item_opaque_cloth', 'hero_opaque_cloth_emissiveFlow',
)(lambda slot: ('object_vs_main', [_actor_uvs(slot)]))
for _graph, _shaders in {
    'ActorLayeredDissolveUvs': ('monster_opaque_skin_layeredDissolve', 'monster_opaque_skin_layeredDissolve_bloodMask',
                                'necro_corpse_opaque_subsurface_pbr_layeredDissolve'),
    'ActorDissolveUvSet1Uvs': ('monster_opaque_skin_dissolve_UVSet1',),
    'Layered2TranslucencyUvs': ('actor_def_gbuff_layered_2_directional_blend_physicalTranslucency',),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: ('object_vs_main', [g]))(_graph))

# ---- P24 actor_opaque vertex (fork C) ------------------------------------------------
vertex_translator(
    'hero_opaque_parallax_iridescent', 'hero_opaque_alphatest_parallax_iridescent', 'hero_opaque_crystal',
    'hero_opaque_alphatest_crystal', 'hero_opaque_alphatest_cloth_crystal', 'hero_opaque_skin',
    'hero_opaque_alphatest_skin', 'hero_opaque_bloodFlow', 'hero_opaque_alphatest_bloodFlow', 'npc_hair',
    'hero_opaque_emissiveFlow', 'hero_opaque_alphatest_emissiveFlow', 'hero_hair_high', 'npc_hair_uv2Color',
    'hero_hair_2uv', 'IGC_opaque_pbr', 'IGC_opaque_pbr_FullPrecision', 'IGC_opaque_pbr_erode', 'mount_hair',
)(lambda slot: ('object_vs_main', [_actor_uvs(slot)]))
# No raw normal: the transforms start at TEXCOORD11 all the same.
vertex_translator('item_opaque_alphatest_parallax_iridescent_stone', 'item_opaque_parallax_iridescent')(
    lambda slot: ('object_vs_main', [_anim_uvs(slot)]))
vertex_translator('IGC_doublesided_pbr', 'IGC_doublesided_pbr_FullPrecision')(
    lambda slot: ('object_vs_main', [_actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs')]))


def _warlock_uvs(slot: dict) -> str:
    """Its transforms, and how many go on both UV sets: one per interpolant past what pairs need."""
    count = len([r for r in slot['measured']['rows'].get('cb8', []) if r % 4 == 0])
    rows = len([t for t in slot['measured']['transport'] if t[0] == 'TEXCOORD' and t[1] >= 13 and t[3] == 15])
    return 'WarlockSummonUvs<%d, %d>' % (count, 2 * (rows - (count + 1) // 2))


vertex_translator('monster_unique_warlock_summon')(lambda slot: ('object_vs_main', [_warlock_uvs(slot)]))


# The actors that animate their vertices, on the same root. Their transforms start at the
# first TEXCOORD from 10 that carries all four lanes; the one before it is the raw normal's,
# which the pixel half may leave unread (then the program drops it).
def _anim_uvs(slot: dict) -> str:
    rows = [t for t in slot['measured']['transport'] if t[0] == 'TEXCOORD' and t[1] >= 10]
    normal = next((t[1] for t in rows if t[3] == 7), None)
    first = min(t[1] for t in rows if t[3] == 15 and t[1] != normal)
    count = len([r for r in slot['measured']['rows'].get('cb8', []) if r % 4 == 0])
    return 'ActorUvs<%d, %d>' % (first - 1 if first > 10 else 0, count)


# The textures the vertex animations read in the vertex program (graphs/vertex/actor_vanim.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (45, 98, 99, 100, 149) if i not in TEXTURE_ROLES})
for _anim, _shaders in {
    'VertexPulse': ('item_opaque_vertanim_pulse', 'item_opaque_alphatest_vertanim_pulse'),
    'VertexRigDirectional': ('hero_opaque_alphatest_vertanim_vrig_directional',
                             'item_opaque_pbr_vertanim_vrig_directional',
                             'mount_opaque_alphatest_vertanim_vrig_directional'),
    'VertexRigErratic': ('item_opaque_pbr_vertanim_vrig_erratic',),
    'VertexPivotMovement': ('item_opaque_pivotmovement',),
    'VertexNoiseDirectional': ('hero_opaque_vertAnim_noise_directional', 'item_opaque_vertexanim_noise_directional',
                               'item_opaque_alphatest_vertexanim_noise_directional'),
}.items():
    vertex_translator(*_shaders)((lambda a: lambda slot: ('object_anim_vs_main', [_anim_uvs(slot), a]))(_anim))

# SpeedTree's trees. How many UV transforms a tree carries is a permutation
# (speed_tree_8_opaque_pbr has 1, 2 and 5): the program reads each one's rows.
def _tree_uvs(slot: dict) -> str:
    return 'TreeUvs%d' % len([r for r in slot['measured']['rows'].get('cb8', []) if r % 4 == 0])


for _wind, _shaders in {
    'Tree8Wind': ('speed_tree_8_alpha_BelialFade', 'speed_tree_8_alpha_pbr',
                  'speed_tree_8_alpha_pbr_Standard_DoubleSided_EmissiveTranslucency', 'speed_tree_8_opaque_pbr'),
    'Tree9Wind': ('speed_tree_9_opaque_pbr', 'speed_tree_9_opaque_pbr_nearMask'),
}.items():
    vertex_translator(*_shaders)((lambda w: lambda slot: ('speedtree_vs_main', [_tree_uvs(slot), w]))(_wind))

# ---- P23 env_layered + SpeedTree vertex (fork B) -------------------------------------
for _graph, _shaders in {
    'Uv0FirstUvs': ('scene_def_gbuff_layered_bidirectionalXY_directionalZ',),
    'Layered2AlphaTestUvs': ('scene_def_gbuff_layered_2_directional_blend_alphatest',),
    'LayeredTilingScaleUvs': ('scene_def_gbuff_layered_directional_blend_tilingScaleBB',),
    'Layered2WorldBlendBoxUvs': ('scene_def_gbuff_layered_2_worldPositionBlend_tilingScaleBB',),
    'Layered2VariationUvs': ('scene_def_gbuff_layered_2_directional_blend_worldPositionVariation',),
    'Layered2WorldZGradientUvs': ('scene_def_gbuff_layered_2_WorldZGradient',),
}.items():
    vertex_translator(*_shaders)(_instanced(_graph))
for _graph, _shaders in {
    'Uv0FirstUvs': ('prop_def_gbuff_layered_bidirectionalXY_directionalZ',),
    'Layered2SoftBlendUvs': ('prop_def_gbuff_layered_2_directional_blend',
                             'prop_def_gbuff_layered_2_directional_blend_HSVcontrol'),
    'PropLayeredTilingScaleUvs': ('prop_def_gbuff_layered_directional_blend_tilingScaleBB',),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: ('object_vs_main', [g]))(_graph))
vertex_translator('speed_tree_9_alpha_pbr', 'speed_tree_9_alpha_pbr_nearkMask')(
    lambda slot: ('speedtree_vs_main', [_tree_uvs(slot), 'Tree9Wind']))
# The scene pieces that animate their vertices (graphs/vertex/layered_uvs.slang).
for (_graph, _anim), _shaders in {
    ('Layered2WobbleUvs', 'VertexWobble'): ('scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble',),
    ('Layered2AlbedoOnlyWobbleUvs', 'VertexWobble'): (
        'scene_def_gbuff_layered_2_directional_blend_albedoOnly_vertAnim_wobble',),
    ('UvSetsRaw', 'VertexLinearBloat'): ('scene_def_gbuff_layered_directional_blend_edgeTranslucency_linearBloat',),
}.items():
    vertex_translator(*_shaders)((lambda g, a: lambda slot: ('instanced_anim_vs_main', [g, normal_frame(slot), a]))(
        _graph, _anim))

# ---- P23 env_basic vertex (fork A) ---------------------------------------------------
# The basic-template variants' routings (graphs/vertex/env_uvs.slang); a count is the
# transforms the program reads.
def _transform_count(slot: dict) -> int:
    return len([r for r in slot['measured']['rows'].get('cb8', []) if r % 4 == 0])


for _shaders, (_root, _graph) in {
    ('prop_def_gbuff_basic_alphatest_doublesided',): ('object', 'BasicUvs'),
    ('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_noAnim',): ('object', 'BlendDirUvs'),
    ('prop_def_gbuff_basic_emissive', 'prop_def_gbuff_basic_emissive_flicker'): ('object', 'BlendDirSeedUvs<ObjectOrigin>'),
    ('scene_def_gbuff_basic_alphatest_emissive', 'scene_def_gbuff_basic_emissive'):
        ('instanced', 'BlendDirSeedUvs<InstanceOrigin>'),
    ('actor_opaque_blockout_pbr', 'actor_opaque_pbr', 'prop_def_gbuff_gem'): ('object', 'Uv0Transforms<RawNone, 7, %d>'),
    ('scene_def_gbuff_gem',): ('instanced', 'Uv0Transforms<RawNone, 7, %d>'),
    ('prop_def_gbuff_emissive_mult_mask', 'prop_def_gbuff_emissive_mult_mask_alphaTest'):
        ('object', 'Uv0Transforms<RawPosition, 8, %d>'),
    ('scene_def_gbuff_emissive_mult_mask',): ('instanced', 'Uv0Transforms<RawPosition, 8, %d>'),
    ('IGC_emissive_eyeControl', 'IGC_emissive_eyeControl_basic', 'IGC_opaque_subsurface_pbr',
     'igc_character_gbuff_lit_pbr'): ('object', 'Uv0Transforms<RawUv0, 8, %d>'),
    ('igc_actor_gbuff_lit_pbr', 'igc_actor_gbuff_lit_pbr_colorpicker'): ('object', 'Uv0Transforms<RawUv01, 9, %d>'),
    ('scene_def_gbuff_layered_2_directional_blend_vtex_emissive',): ('instanced', 'VtexEmissiveUvs'),
    ('prop_def_gbuff_legendaryFish',): ('object', 'Uv1PairUvs<%d>'),
    ('scene_def_gbuff_PhysicalTranslucency',): ('instanced', 'Uv1PairUvs<%d>'),
    ('scene_def_gbuff_glass', 'scene_def_gbuff_parallaxocclusion'): ('instanced', 'GlassUvs<%d>'),
}.items():
    vertex_translator(*_shaders)((lambda r, g: lambda slot: (
        ('object_vs_main', [g.replace('%d', str(_transform_count(slot)))]) if r == 'object' else
        ('instanced_vs_main', [g.replace('%d', str(_transform_count(slot))), normal_frame(slot)])))(_root, _graph))
# The pulsing emissives move their vertices by VertexOffset.
vertex_translator('prop_def_gbuff_emissive_pulsing', 'prop_def_gbuff_emissive_pulsing_alphatest')(
    lambda slot: ('object_anim_vs_main', ['Uv0Transforms<RawUv0, 9, %d>' % _transform_count(slot), 'PropVertexOffset']))
vertex_translator('scene_def_gbuff_emissive_pulsing')(
    lambda slot: ('instanced_anim_vs_main', ['Uv0Transforms<RawUv0Instance, 9, %d>' % _transform_count(slot),
                                             normal_frame(slot), 'InstanceVertexOffset']))

# ---- P24 vfx_actor_gbuffer vertex (fork D) -------------------------------------------
# The VFX ubers' vertex halves (graphs/vertex/vfx_uvs.slang): the rigid actors on the
# instance stream, the skinned on the object root.
for _shaders, (_root, _space, _fresnel) in {
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex',): ('instanced', 'VfxActorInstance', 'VfxFresnelEmissive'),
    ('vfx_actor_gbuffer_uber_lit_pbr_alphatest',): ('instanced', 'VfxActorInstance', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_gBuffer_uber_lit_pbr_dissolveEdge', 'vfx_actor_gbuffer_uber_lit_pbr_pbrTex_skinEnabled'):
        ('object', 'VfxActorSkinnedSpace', 'VfxFresnelEmissive'),
}.items():
    vertex_translator(*_shaders)((lambda r, s, f: lambda slot: (
        ('object_vs_main', ['VfxActorUvs<%s, %s, %d>' % (s, f, _transform_count(slot))]) if r == 'object' else
        ('instanced_vs_main', ['VfxActorUvs<%s, %s, %d>' % (s, f, _transform_count(slot)), normal_frame(slot)])))(
        _root, _space, _fresnel))

#: The ropes' pairs as each permutation's program packs them: transform k on uv0, `kp` with
#: its V per meter.
_VFX_ROPE_VS_PAIRS = {
    ('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_pbrTex', 0): '0p 1 1p 2 3 2p 3p 4 4p 5 6 5p 6p 0',
    ('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_pbrTex', 3): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
    ('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_dissolveNormal_pbrTex', 1): '0 1p 0p 2 3 2p 3p 4 4p 5 5p 1',
    ('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_dissolveNormal_pbrTex', 2): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 7 6p 7p 0',
    ('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_dissolveNormal_pbrTex', 3): '0 1p 0p 2 3 2p 3p 4 4p 5 5p 6 6p 1',
    ('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_dissolveNormal_pbrTex', 7): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 7 7p 0',
}


def _rope_uvs(slot: dict) -> str:
    """Each pair's code (2k, or 2k + 1 per meter), seven nibbles to a generic argument."""
    r = slot['retail'][0]
    codes = [int(c.rstrip('p')) * 2 + c.endswith('p') for c in _VFX_ROPE_VS_PAIRS[(r['shader'], r['perm'])].split()]
    packed = [sum(c << (4 * j) for j, c in enumerate(codes[at:at + 7])) for at in (0, 7, 14)]
    return 'VfxRopeUvs<%d, %d, %d, %d>' % (len(codes), *packed)


vertex_translator('vfx_ropeOrTrail_gbuffer_uber_lit_pbr_pbrTex',
                  'vfx_ropeOrTrail_gbuffer_uber_lit_pbr_dissolveNormal_pbrTex')(
    lambda slot: ('vfx_rope_vs_main', [_rope_uvs(slot)]))

# P30's vertex halves (fork D): the forms that pack as their P24 uber does, or (by shader
# and permutation) in their own order, as _wind_pairs reads it.
_VFX_ACTOR_VS_PAIRS = {
    ('vfx_actor_gbuff_dithered_uber_lit_pbr', 0): '0 1 2 3 [3] 4 5 6',
}


def _vfx_actor_uvs(slot: dict, space: str, fresnel: str) -> str:
    r = slot['retail'][0]
    pairs = _VFX_ACTOR_VS_PAIRS.get((r['shader'], r['perm']))
    if pairs is None:
        return 'VfxActorUvs<%s, %s, %d>' % (space, fresnel, _transform_count(slot))
    return 'VfxActorListUvs<%s, %s, %d, %d, %d>' % (space, fresnel, *_wind_pairs(pairs))


for _shaders, (_root, _space, _fresnel) in {
    ('vfx_actor_gbuff_dithered_uber_lit_pbr',): ('instanced', 'VfxActorInstance', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_gbuffer_uber_lit_pbr_dissolveNormal',): ('object', 'VfxActorSkinnedSpace', 'VfxFresnelAlphaEmissive'),
}.items():
    vertex_translator(*_shaders)((lambda r, s, f: lambda slot: (
        ('object_vs_main', [_vfx_actor_uvs(slot, s, f)]) if r == 'object' else
        ('instanced_vs_main', [_vfx_actor_uvs(slot, s, f), normal_frame(slot)])))(_root, _space, _fresnel))

#: The VFX `_vertexAnim` forms and the dithered uber by shader and permutation: the transforms
#: of textures 100, 99 and 108 (the wind noise's), and the pairs as the program packs them.
_VFX_ACTOR_WIND = {
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 0): ((3, 2, 7), '0 1 2 3 [2] [3] 4 5 6 7 8 [6] [7] 9'),
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 1): ((4, 3, 8), '0 1 2 3 4 [3] [4] 5 6 7 8 9 [7] [8] 10'),
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 2): ((3, 2, 8), '0 1 2 3 [2] [3] 4 5 6 7 8 9 [7] [8] 10'),
    ('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 3): ((4, 3, 9), '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [8] [9] 11'),
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 0):
        ((4, 3, 9), '0 1 2 3 4 [3] 5 [4] 6 7 8 9 10 [8] [9] 11'),
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 3):
        ((3, 2, 5), '0 1 2 [2] 3 [3] 4 5 6 [5] [6] 7 8 9 10 11 12'),
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 6):
        ((2, 1, 5), '0 1 [1] 2 [2] 3 4 5 6 [5] [6] 7 8 9 10 11 12'),
    ('vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim', 9):
        ((3, 2, 6), '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 9 10 11 12 13'),
    ('vfx_actor_gbuffer_uber_lit_dithered', 0): ((4, 3, 9), '0 1 2 3 4 [3] 5 [4] 6 7 8 9 10 [8] [9] 11'),
    ('vfx_actor_gbuffer_uber_lit_dithered', 1): ((3, 2, 5), '0 1 2 [2] 3 [3] 4 5 6 [5] [6] 7 8 9 10 11 12'),
    ('vfx_actor_gbuffer_uber_lit_dithered', 3): ((3, 2, 6), '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 9 10 11 12 13'),
}


@vertex_translator('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', 'vfx_actor_gBuffer_uber_lit_pbr_pbrTex_vertexAnim',
                   'vfx_actor_gbuffer_uber_lit_dithered')
def _vfx_actor_wind(slot):
    r = slot['retail'][0]
    transforms, pairs = _VFX_ACTOR_WIND[(r['shader'], r['perm'])]
    anim = _wind_anim(slot, transforms, False)
    skinned = 'WindNoiseSkinned' in anim
    space = 'VfxActorMovedSpace<%s, %s>' % ('VfxActorSkinnedSpace' if skinned else 'VfxActorRestSpace', anim)
    fresnel = 'VfxFresnelAlphaEmissive' if 'dithered' in r['shader'] else 'VfxFresnelEmissiveAlpha'
    graph = 'VfxActorListUvs<%s, %s, %d, %d, %d>' % (space, fresnel, *_wind_pairs(pairs))
    if skinned:
        return 'object_anim_vs_main', [graph, anim]
    return 'object_pose_vs_main', [graph, 'ObjectRestPose<%s>' % anim]


#: The skinned forms that pack transform j as pair j, by shader: the TEXCOORD the pairs start
#: at, the fresnel they pass, and the transforms they take on uv1.
_VFX_ACTOR_INDEXED = {
    'sorc_hydra': (7, 'VfxFresnelEmissive', (0, 2, 8, 10)),
    'vfx_actor_gbuffer_simple_lit_pbr_motionBlur_skinEnabled': (7, 'VfxFresnelNone', ()),
    'vfx_actor_gBuffer_unique_basic_lit_pbr_skinEnabled': (8, 'VfxFresnelColorEmissiveAlpha', ()),
    'vfx_actor_gBuffer_unique_detailNormal_motionBlur_skinEnabled': (8, 'VfxFresnelColorEmissiveAlpha', ()),
}


@vertex_translator(*_VFX_ACTOR_INDEXED)
def _vfx_actor_indexed(slot):
    first, fresnel, uv1 = _VFX_ACTOR_INDEXED[slot['retail'][0]['shader']]
    return 'object_vs_main', ['VfxActorIndexedUvs<VfxActorSkinnedSpace, %s, %d, %d, %d>' % (
        fresnel, first, _transform_count(slot), sum(1 << k for k in uv1))]


vertex_translator('vfx_hollow_goop_liquid_rope')(lambda slot: ('vfx_rope_vs_main', ['VfxGoopRopeUvs']))
vertex_translator('vfx_ferro_fluid_puddle2', 'vfx_ferro_fluid_puddle_fixed_Z')(lambda slot: (
    'instanced_anim_last_vs_main',
    ['VfxFerroUvs<%d, %d, %d, %d>' % (('_fixed_Z' in slot['retail'][0]['shader']), *_wind_pairs('0 1 2 3 4 [3] 5 6 7')),
     normal_frame(slot), 'VfxFerroSpikes<%d>' % ('_fixed_Z' in slot['retail'][0]['shader']), 'FadeFloored']))

# ---- P25 vertex (fork F) --------------------------------------------------------------
# The wind noise (graphs/vertex/noise_vanim.slang) and the unskinned root's poses
# (roots/object/object_pose_vs.slang). Texture 43 is the sub-objects' move.
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (43,) if i not in TEXTURE_ROLES})


def _wind_pairs(pairs: str) -> tuple:
    """A pair list (transform k on uv0, `[k]` on uv1) as WindNoiseUvs takes it: its count, the
    uv1 pairs' bits and their transforms, five bits each."""
    codes = pairs.split()
    uv1 = [int(c.strip('[]')) for c in codes if c.startswith('[')]
    assert [int(c) for c in codes if not c.startswith('[')] == list(range(len(codes) - len(uv1))), pairs
    return (len(codes), sum(1 << j for j, c in enumerate(codes) if c.startswith('[')),
            sum(k << (5 * n) for n, k in enumerate(uv1)))


#: Per shader: the raw halves and the TEXCOORD the pairs start at, the transforms of textures
#: 100, 99 and 108 (noise 4, noise 3 and the mask), whether the pulse follows the wind, and the
#: pairs as the program packs them.
_WIND_NOISE = {
    'prop_def_gbuff_basic_vertanim_noise': ('WindNoiseUv0Raw', 8, (2, 1, 3), True, '0 1 2 [1] 3 [2] [3]'),
    'prop_def_gbuff_basic_vertanim_noise_ws_radial_dissolve':
        ('WindNoiseUv0Raw', 8, (3, 1, 5), True, '0 1 2 [1] 3 4 [3] 5 [5]'),
    'scene_def_gbuff_basic_vertanim_noise_ws_radial_dissolve':
        ('WindNoiseUv0Raw', 8, (3, 1, 5), True, '0 1 2 [1] 3 4 [3] 5 [5]'),
    'hero_opaque_hollow': ('WindNoiseActorRaw', 11, (4, 3, 9), True,
                           '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [9] 11 12 13 14 15 16 17 18'),
    'hero_opaque_alphatest_hollow': ('WindNoiseActorRaw', 11, (4, 3, 9), True,
                                     '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [9] 11 12 13 14 15 16 17 18'),
    'hollow_monster_opaque': ('WindNoiseActorRaw', 11, (4, 2, 9), True, '0 1 2 3 [2] 4 [4] 5 6 7 8 9 [9] 10 11 12 13 14'),
    'hollow_monster_opaque_alphatest': ('WindNoiseActorRaw', 11, (4, 2, 9), True,
                                        '0 1 2 3 [2] 4 [4] 5 6 7 8 9 [9] 10 11 12 13 14'),
    'IGC_opaque_subsurface_pbr_LSC_2080': ('WindNoiseUv0Raw', 8, (6, 5, 10), False, '0 1 2 3 4 5 [5] 6 [6] 7 8 9 10 [10]'),
}


def _wind_anim(slot: dict, transforms: tuple, pulse: bool) -> str:
    """The skinned tangent where the program has bones, the stream's where not."""
    frame = 'WindNoiseSkinned' if any(t[0] == 'BLENDINDICES' for t in slot['measured']['streams']) else 'WindNoiseRest'
    return '%s<%s, %d, %d, %d>' % ('VertexWindNoisePulse' if pulse else 'VertexWindNoise', frame, *transforms)


@vertex_translator(*_WIND_NOISE)
def _wind_noise(slot):
    raw, first, transforms, pulse, pairs = _WIND_NOISE[slot['retail'][0]['shader']]
    count, uv1_at, uv1_of = _wind_pairs(pairs)
    # The radial dissolves carry the object's origin in the interpolant after the pairs.
    if raw == 'WindNoiseUv0Raw' and declares_texcoord(slot, first + (count + 1) // 2):
        raw = 'WindNoiseUv0OriginRaw'
    graph = 'WindNoiseUvs<%s, %d, %d, %d, %d>' % (raw, first, count, uv1_at, uv1_of)
    anim = _wind_anim(slot, transforms, pulse)
    if 'WindNoiseSkinned' in anim:
        return 'object_anim_vs_main', [graph, anim]
    return 'object_pose_vs_main', [graph, 'ObjectRestPose<%s>' % anim]


#: The VFX uber's `_vertexAnim` by permutation: the noise textures' transforms and its pairs.
_VFX_WIND_NOISE = {
    0: ((3, 2, 9), '0 1 2 3 [2] [3] 4 5 6 7 8 9 10 [8] [9] 11'),
    3: ((3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [7] [8] 9 10 11 12'),
}


@vertex_translator('vfx_actor_gbuffer_uber_lit_pbr_vertexAnim_skinEnabled')
def _vfx_wind_noise(slot):
    transforms, pairs = _VFX_WIND_NOISE[slot['retail'][0]['perm']]
    anim = _wind_anim(slot, transforms, False)
    return 'object_anim_vs_main', ['VfxWindNoiseUvs<%s, %d, %d, %d>' % (anim, *_wind_pairs(pairs)), anim]


vertex_translator('vfx_actor_gBuffer_simulation_lit_pbr', 'vfx_actor_blend_simulation_lit_pbr')(
    lambda slot: ('object_pose_vs_main', ['VfxSimulationUvs', 'VfxSimulationPose']))
vertex_translator('prop_def_gbuff_layered_2_mask_blend_subobject')(
    lambda slot: ('object_pose_vs_main', ['UvSetsRaw', 'SubObjectPose']))

# ---- P25 vertex (fork E) --------------------------------------------------------------
# The environment's animations and their routings (graphs/vertex/env_vanim.slang).
def _instanced_anim(slot: dict, graph: str, anim: str):
    """A scene piece whose program reads no fade floor (CBAppearance 0) carries TEXCOORD17.x alone."""
    if reads(slot, 'cb2', 0):
        return 'instanced_anim_vs_main', [graph, normal_frame(slot), anim]
    return 'instanced_anim_fade_vs_main', [graph, normal_frame(slot), anim, 'FadeUnfloored']


vertex_translator('scene_def_gbuff_basic_vertanim_banner_alphatest',
                  'scene_def_gbuff_basic_vertanim_banner_alphatest_doublesided')(
    lambda slot: _instanced_anim(slot, 'BannerUvs<%d>' % _transform_count(slot), 'VertexBanner'))
vertex_translator('scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided')(
    lambda slot: _instanced_anim(slot, 'BannerBlueNoiseUvs<%d>' % _transform_count(slot), 'VertexBanner'))
vertex_translator('scene_def_gbuff_layered_directional_blend_vertAnim_worldpivotswing')(
    lambda slot: _instanced_anim(slot, 'PivotSwingUvs', 'VertexWorldPivotSwing'))
vertex_translator('scene_def_gbuff_basic_vertexAnim_buoyancy')(
    lambda slot: _instanced_anim(slot, 'BuoyancyUvs', 'VertexBuoyancy'))
# The flow permutation carries uv0 raw at TEXCOORD8.
vertex_translator('prop_def_gbuff_hatred_dissolve')(
    lambda slot: ('object_anim_vs_main', ['HatredDissolveUvs<%d>' % declares_texcoord(slot, 8), 'VertexHatredDissolve']))
vertex_translator('prop_def_gbuff_basic_vertanim_vrig_flutter')(
    lambda slot: ('object_anim_vs_main', ['RigFlutterUvs', 'VertexRigFlutter']))
vertex_translator('prop_def_gbuff_layered_directional_blend_vertanim_vrig_erratic')(
    lambda slot: ('object_anim_vs_main', ['PositionUvSetsRaw', 'VertexRigErratic']))

# ---- P25 vertex (fork G) --------------------------------------------------------------
# The vertex-animation-texture props (graphs/vertex/vat.slang) on the VAT root
# (roots/object/vat_vs.slang): skinned where the program takes bones; two frames
# blended where the permutation's flag is set (32 on the basic and IGC shaders, 64
# on the layered).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (149, 150) if i not in TEXTURE_ROLES})


def _vat(slot: dict, graph: str, anim: str) -> tuple:
    pose = 'VatSkinned' if any(t[0] == 'BLENDINDICES' for t in slot['measured']['streams']) else 'VatUnskinned'
    frames = 'VatTwoFrames' if slot['retail'][0]['flags'] else 'VatOneFrame'
    return 'vat_vs_main', [graph, pose, anim % frames]


vertex_translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic')(
    lambda slot: _vat(slot, 'VatBasicUvs', 'VatRigid<%s, VatNoSettle>'))
vertex_translator('prop_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic',
                  'scene_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic')(
    lambda slot: _vat(slot, 'VatLayered2Uvs', 'VatRigid<%s, VatNoSettle>'))
vertex_translator('IGC_opaque_pbr_rbd_vat')(
    lambda slot: _vat(slot, _actor_uvs(slot).replace('ActorUvs', 'VatActorUvs'), 'VatRigid<%s, VatSettleNearBind>'))
vertex_translator('prop_def_gbuff_basic_vertAnim_vat_soft_body_deformation')(
    lambda slot: _vat(slot, 'VatSoftUvs', 'VatSoftBody<%s>'))

# ---- P30 vertex (fork B) ----
# The BelialFade scene pieces' vertex half (graphs/belial_fade.slang).
for _graph, _shaders in {
    'Layered2SoftBlendUvs': ('scene_def_gbuff_layered_2_directional_blend_BelialFade',),
    'UvSetsRaw': ('scene_def_gbuff_layered_2_mask_blend_BelialFade',),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: (
        'instanced_anim_vs_main', [g, normal_frame(slot), 'VertexBelialCollapse']))(_graph))
# The layered blends' own vertex halves (graphs/vertex/env_layered_extra_uvs.slang).
vertex_translator('scene_def_gbuff_layered_2_worldPositionBlend')(_instanced('Layered2WorldBlendUvs'))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred')(
    lambda slot: _instanced_anim(slot, 'Layered2HatredUvs<false>', 'VertexHatredNoise'))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_emissive')(
    lambda slot: _instanced_anim(slot, 'Layered2HatredUvs<true>', 'VertexHatredNoise'))
vertex_translator('scene_def_gbuff_layered_directional_blend_vertAnim_hatred')(
    lambda slot: _instanced_anim(slot, 'Layered1VertAnimUvs<false>', 'VertexHatredNoise'))
vertex_translator('scene_def_gbuff_layered_directional_blend_vertAnim')(
    lambda slot: _instanced_anim(slot, 'Layered1VertAnimUvs<true>', 'VertexBannerAt<0>'))
vertex_translator('scene_def_gbuff_layered_directional_blend_alphattest_vertAnim')(
    lambda slot: _instanced_anim(slot, 'Layered1VertAnimUvs<false>', 'VertexFlowWave'))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_alphatest_vertAnim')(
    lambda slot: _instanced_anim(slot, 'Layered2AlphaTestVertAnimUvs', 'VertexFlowWave'))
vertex_translator('scene_def_gbuff_basic_vertanim_worms_doublesided', 'scene_def_gbuff_layered_directional_blend_vertanim_worms')(
    lambda slot: _instanced_anim(slot, 'Uv0InstanceFirstUvs', 'VertexWormCrawl'))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_vertanim_breathing')(
    lambda slot: _instanced_anim(slot, 'Layered2SoftBlendUvs', 'VertexBreathing'))
# The opaque tree's permutation 2 writes TEXCOORD8 whole and no TEXCOORD9: another routing.
vertex_translator('scene_def_gbuff_tree_8_alpha_pbr', 'scene_def_gbuff_tree_8_opaque_pbr')(
    lambda slot: _instanced('PositionUv0FirstUvs')(slot) if any(
        t[0] == 'TEXCOORD' and t[1] == 9 for t in slot['measured']['transport']) else None)
vertex_translator('prop_def_gbuff_layered_2_directional_blend_alphatest',
                  'prop_def_gbuff_layered_2_directional_blend_alphatest_doublesided')(
    lambda slot: ('object_vs_main', ['Layered2AlphaTestUvs']))
vertex_translator('prop_def_gbuff_layered_2_directional_blend_dissolve')(
    lambda slot: ('object_vs_main', ['PropLayered2DissolveUvs']))
vertex_translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend')(
    lambda slot: _vat(slot, 'VatLayered1Uvs', 'VatRigid<%s, VatNoSettle>'))
vertex_translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend_dissolve')(
    lambda slot: _vat(slot, 'VatLayered1DissolveUvs', 'VatRigid<%s, VatNoSettle>'))
vertex_translator('speed_tree_9_alpha_emissive_pbr')(lambda slot: ('speedtree_vs_main', [_tree_uvs(slot), 'Tree9Wind']))
vertex_translator('speed_tree_8_alpha_emissive_pbr')(lambda slot: ('speedtree_vs_main', [_tree_uvs(slot), 'Tree8Wind']))


# ---- P30 env_basic (fork A) ----------------------------------------------------------

def _hair_facing(slot):
    return 'HairFacingTwoSided' if reads(slot, 'cb2', 10) else 'HairFacingNone'


@translator('hair_pbr_igc', 'hair_pbr_igc_CNR_lerp')
def _env_hair_igc(slot):
    layout = 'EnvHairLerpedSets' if slot['retail'][0]['shader'].endswith('_CNR_lerp') else 'EnvHairOneSet'
    test = 'AlphaTestGreaterEqual' if reads(slot, 'cb1', 71) else 'AlphaTestOff'
    return 'env_hair_ps_main', ['EnvHairIgc<%s>' % layout, test, _hair_facing(slot)]


@translator('scene_def_gbuff_basic_vertAnim_wobble', 'prop_def_gbuff_basic_vertanim_breathing',
            'prop_def_gbuff_basic_vertAnim_wobble', 'scene_def_gbuff_basic_vertanim_rotate_z',
            'scene_goldenimage_def_gbuff_basic', 'scene_def_gbuff_basic_tilingScaleBB',
            'scene_def_gbuff_basic_vertanim_rotate_z_alphatest_doublesided')
def _env_scene_no_hsv(slot):
    # Two UV sets end the interpolants, after any the vertex animation adds.
    shader = slot['retail'][0]['shader']
    sets = 'PropSetsTiledBB' if shader.endswith('_tilingScaleBB') else 'PropSetsAt%d' % (last_texcoord(slot) - 1)
    if shader.endswith('_alphatest_doublesided'):
        return 'env_layered_translucent_ps_main', ['EnvSceneNoHsvTranslucent<%s>' % sets, alpha_test(slot), facing(slot)]
    return 'env_basic_ps_main', ['EnvSceneNoHsv<%s>' % sets, alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertanim_banner_alphatest', 'prop_def_gbuff_basic_vertanim_banner_alphatest_doublesided')
def _env_prop_banner(slot):
    return 'env_layered_translucent_ps_main', ['EnvPropBanner', alpha_test(slot), facing(slot)]


# The eye's iris ramp (graphs/env_eye.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (44,) if i not in TEXTURE_ROLES})


@translator('NPC_Eye')
def _env_npc_eye(slot):
    return ('env_basic_ps_main', ['EnvNpcEye', alpha_test(slot), facing(slot)],
            ['D4_S_eyeSampler=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('scene_def_gbuff_basic_bluenoise_alphatest_doublesided', 'prop_def_gbuff_basic_bluenoise_alphatest_SecondAlpha',
            'prop_def_gbuff_basic_bluenoise_alphatest_SecondAlpha_doubleside')
def _env_blue_noise_dyed(slot):
    if not slot['retail'][0]['shader'].startswith('prop_'):
        layout = 'BlueNoisePlain'
    else:  # the two-sided program has no vertex colour, so no fade
        layout = 'BlueNoiseSecondAlpha' if declares(slot, 'COLOR') else 'BlueNoiseSecondAlphaUnfaded'
    return 'env_basic_ps_main', ['EnvBlueNoiseDyed<%s>' % layout, alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_vertanim_noise')
def _env_scene_fresnel_noise(slot):
    return ('env_basic_ps_main', ['EnvSceneFresnelNoise', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('prop_def_gbuff_basic_vertAnim_vat_soft_body_deformation_noAnim')
def _env_prop_soft_no_anim(slot):
    # The game takes the hit flash's rim normal through the tangent frame twice.
    return 'env_basic_ps_main', ['EnvPropDyedFlashTwice<PropSetsAt%d>' % (last_texcoord(slot) - 2), alpha_test(slot),
                                 facing(slot)]


@translator('prop_def_gbuff_basic_darken', 'prop_def_gbuff_basic_blendshape')
def _env_prop_darken(slot):
    graph = 'EnvPropDarken' if slot['retail'][0]['shader'].endswith('_darken') else 'EnvPropDyedFlash'
    return 'env_basic_ps_main', ['%s<PropSetsAt%d>' % (graph, last_texcoord(slot) - 2), alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_emissive_pulseVertically')
def _env_pulse_vertical(slot):
    return ('env_basic_ps_main', ['EnvPropPulseVertical', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3',
             'D4_MATTEX_NOISE=%d' % mattex_row(slot)])


@translator('prop_def_gbuff_blenddir_dissolve')
def _env_blend_dir_dissolve(slot):
    return ('env_basic_ps_main', ['EnvPropBlendDirDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('prop_def_gbuff_hatred_dissolve_world')
def _env_hatred_world(slot):
    flow = 88 in slot['retail'][0]['textures']
    graph = 'EnvHatredDissolveWorld<%s>' % ('HatredLayoutFlow, HatredWorldAt12' if flow else 'HatredLayoutPlain, HatredWorldAt11')
    return ('env_basic_ps_main', [graph, alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('actor_opaque_pbr_doublesided')
def _env_actor_pbr_two_sided(slot):
    return 'env_basic_ps_main', ['EnvActorPbrTwoSided', alpha_test(slot), facing(slot)], ['D4_S_point=s1']


@translator('scene_def_gbuff_basic_hsv_vertanim_banner_alphatest',
            'scene_def_gbuff_basic_hsv_vertanim_banner_alphatest_doublesided')
def _env_banner_hsv(slot):
    return 'env_layered_translucent_ps_main', ['EnvBannerHsv', alpha_test(slot), facing(slot)]


@translator('prop_def_opaque_physicalTranslucency')
def _env_prop_physical_translucency(slot):
    return ('env_layered_translucent_ps_main', ['EnvPropPhysicalTranslucency', alpha_test(slot), facing(slot)],
            ['D4_S_point=s2', 'D4_S_exposureSampler=s1'])


@translator('actor_def_gbuff_glass')
def _env_actor_glass(slot):
    return 'env_layered_translucent_ps_main', ['EnvActorGlass', alpha_test(slot), facing(slot)]


@translator('prop_def_basic_fresnel')
def _env_prop_fresnel_glow(slot):
    return 'env_basic_ps_main', ['EnvPropFresnelGlow', alpha_test(slot), facing(slot)]


@translator('IGC_opaque_subsurface_pbr_C_N_R_lerp')
def _env_igc_lerped(slot):
    return 'env_layered_translucent_ps_main', ['EnvIgcLerped', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_directional_blend')
def _env_scene_directional_blend(slot):
    return 'env_basic_ps_main', ['EnvSceneDirectionalBlend', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_iridescence')
def _env_scene_iridescence(slot):
    return ('env_basic_ps_main', ['EnvSceneIridescence', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


@translator('prop_def_gbuff_va_sub_normalized')
def _env_prop_va_sub(slot):
    return 'env_basic_ps_main', ['EnvPropVaSub', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_aniso_va_sub_normalized')
def _env_prop_aniso_va_sub(slot):
    return 'env_aniso_ps_main', ['EnvPropAnisoVaSub', alpha_test(slot), _hair_facing(slot)]


@translator('scene_def_gbuff_basic_vertexAnim_multipivot_flutter')
def _env_scene_multipivot(slot):
    return 'env_view_ps_main', ['EnvSceneMultipivot<PropSetsAt9>', alpha_test(slot), facing(slot)]


@translator('igc_actor_gbuff_lit_pbr_2sided')
def _env_igc_actor_two_sided(slot):
    return 'env_basic_ps_main', ['EnvIgcActorTwoSided', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_translucent')
def _env_prop_translucent(slot):
    return ('env_layered_translucent_ps_main', ['EnvPropTranslucent', alpha_test(slot), facing(slot)],
            ['D4_S_point=s1'])


@translator('scene_def_gbuff_emitAmbient')
def _env_scene_emit_ambient(slot):
    return 'env_view_ps_main', ['EnvSceneEmitAmbient', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_multimat', 'prop_def_gbuff_multimat_va_sub')
def _env_scene_multimat(slot):
    return 'env_basic_ps_main', ['EnvSceneMultiMat', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_fuzzy', 'prop_def_gbuff_basic_fuzzy')
def _env_scene_fuzzy(slot):
    return 'env_basic_ps_main', ['EnvSceneFuzzy', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_vtex', 'prop_def_gbuff_basic_vtex')
def _env_basic_vtex(slot):
    layout = 'VtexPropLayout' if slot['retail'][0]['shader'].startswith('prop_') else 'VtexSceneLayout'
    return ('env_basic_ps_main', ['EnvBasicVtex<%s>' % layout, alpha_test(slot), facing(slot)],
            ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_cacheSampler=s3'])


@translator('scene_def_gbuff_blenddir_vertanim_banner_alphatest_doubleSided', 'scene_def_gbuff_blenddir_vertAnim_buoyancy')
def _env_blend_dir_no_hsv(slot):
    sets = 'BlendDirSetsBuoyancy' if slot['retail'][0]['shader'].endswith('_buoyancy') else 'BlendDirSetsBanner'
    return 'env_basic_ps_main', ['EnvBlendDirNoHsv<%s>' % sets, alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_blenddir_bluenoise_alphatest', 'prop_def_gbuff_blenddir_bluenoise_alphatest_doublesided')
def _env_blend_dir_blue_noise(slot):
    return 'env_basic_ps_main', ['EnvBlendDirBlueNoise<BlendDirSetsProp>', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_vertanim_pivotswing_banner_alphatest', 'prop_def_gbuff_basic_vertanim_pivotswing_alphatest',
            'scene_def_gbuff_basic_vertanim_pivotswing_alphatest')
def _env_pivotswing(slot):
    return 'env_layered_translucent_ps_main', ['EnvPivotSwing', alpha_test(slot), facing(slot)]


@translator('prop_temp_shader', 'scene_temp_shader')
def _env_temp_shader(slot):
    return 'env_view_ps_main', ['EnvTempShader', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_emissive_flicker')
def _env_scene_emissive_flicker(slot):
    return ('env_view_ps_main', ['EnvSceneEmissiveFlicker', alpha_test(slot), facing(slot)],
            ['D4_S_point=s1', 'D4_S_gradientSampler=s2'])


@translator('IGC_actor_blood_mbVAT', 'IGC_actor_blood_mbVAT3', 'IGC_BLD1140_actor_blood_mbVAT3')
def _env_igc_blood(slot):
    return 'env_view_translucent_ps_main', ['EnvIgcBlood', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_ws_vertex_noise')
def _env_prop_ws_vertex_noise(slot):
    return 'env_basic_ps_main', ['EnvPropWsVertexNoise', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_bluenoise_alphatest_doublesided_masking_nearMask',
            'prop_def_gbuff_basic_bluenoise_alphatest_masking_nearMask')
def _env_prop_blue_noise_near_mask(slot):
    return 'env_basic_ps_main', ['EnvPropBlueNoiseNearMask', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_alphatest_masking_nearMask', 'scene_def_gbuff_basic_masking_nearMask')
def _env_scene_near_mask(slot):
    return 'env_basic_ps_main', ['EnvSceneNearMask', alpha_test(slot), facing(slot)]


@translator('igc_character_gbuff_lit_pbr_2sided', 'igc_character_gbuff_lit_pbr_alphaClip_2sided')
def _env_igc_character_2sided(slot):
    sides = 'IgcCharacterSidesClip' if 'alphaClip' in slot['retail'][0]['shader'] else 'IgcCharacterSidesOpaque'
    return ('actor_subsurface_ps_main', ['EnvIgcCharacter2Sided<%s>' % sides, 'IgcCharacter2SidedTranslucency<%s>' % sides,
                                         alpha_test(slot), facing(slot), clip_volume(slot)])


@translator('prop_def_gbuff_basic_coinglow_vertAnim_vat_rigid_body_dynamic',
            'prop_def_gbuff_basic_coinglow_vertAnim_vat_rigid_body_dynamic_noAnim')
def _env_prop_coin_glow(slot):
    sets = 'PropSetsCoinStill' if slot['retail'][0]['shader'].endswith('_noAnim') else 'PropSetsCoinAnimated'
    rows = sorted(r for r in slot['measured']['rows'].get('cb8', []) if isinstance(r, int))  # tex98's, then tex99's
    return ('env_basic_ps_main', ['EnvPropCoinGlow<%s>' % sets, alpha_test(slot), facing(slot)],
            ['D4_MATTEX_COIN_NOISE1=%d' % rows[0], 'D4_MATTEX_COIN_NOISE2=%d' % rows[2]])


@translator('scene_def_gbuff_emissive_pulseVertically')
def _env_scene_pulse_vertical(slot):
    return ('env_basic_ps_main', ['EnvScenePulseVertical', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3',
             'D4_MATTEX_NOISE=%d' % mattex_row(slot)])


@translator('scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided_fresnel')
def _env_banner_blue_noise_fresnel(slot):
    return 'env_layered_translucent_ps_main', ['EnvBannerBlueNoiseFresnel', alpha_test(slot), facing(slot)]


# ---- P30 env_basic vertex (fork E) ----
# The env_basic shaders' vertex halves (graphs/vertex/env_basic_extra_uvs.slang). A routing
# lists halves from TEXCOORD7: `k` transform k on uv0, `[k]` on uv1, `u0` to `u3` the set as
# it is, `-` zeros; or whole interpolants: `P` the object-space position, `I16` the instance's
# TEXCOORD16, `N` the raw normal, `BoxI` and `BoxO` the appearance's box from the instance's or
# the object's rows, `SeedI` and `SeedO` the flicker seed, `|` the animation graph's own.
_LIST_WHOLE = {'|': 3, 'P': 4, 'I16': 5, 'N': 6, 'BoxI': 7, 'BoxO': 8, 'SeedI': 9, 'SeedO': 10}


def _env_list(routing: str, lead: str = 'RawNone', first: int = 7) -> str:
    halves = []
    for t in routing.split():
        if t in _LIST_WHOLE:
            assert len(halves) % 2 == 0, routing
            halves += [_LIST_WHOLE[t], 0]
        elif t in ('-', 'u0', 'u1', 'u2', 'u3'):
            halves.append({'-': 0, 'u0': 1, 'u1': 2, 'u2': 11, 'u3': 12}[t])
        else:
            halves.append(16 + 2 * int(t.strip('[]')) + t.startswith('['))
    assert len(halves) % 2 == 0 and len(halves) <= 25 and max(halves + [0]) < 64, routing
    codes = [sum(c << (6 * j) for j, c in enumerate(halves[at:at + 5])) for at in range(0, 25, 5)]
    return 'EnvUvList<%s, %d, %d, %s>' % (lead, first, len(halves), ', '.join(map(str, codes)))


def _skinned(slot: dict) -> bool:
    return any(t[0] == 'BLENDINDICES' for t in slot['measured']['streams'])


#: The plain ones: the routing, and what leads it.
_ENV_BASIC_VS = {
    ('Hero_Eye', 'NPC_Eye'): 'P u0 - 0 1 [1] -',
    ('prop_def_gbuff_emissive_pulseVertically', 'scene_def_gbuff_emissive_pulseVertically'): 'P u0 - 0 1 2 -',
    ('hair_pbr_igc',): 'P u0 - - - N 0 [1] 2 3 4 5 [6] 7 [7] 8',
    ('hair_pbr_igc_CNR_lerp',): 'P u0 - - - N 0 1 2 [3] 4 5 6 7 [8] 9 [9] 10 11 -',
    ('scene_def_gbuff_basic_bluenoise_alphatest_doublesided',): '0 [1] [0] 2 3 -',
    ('actor_def_gbuff_glass', 'prop_def_gbuff_basic_subsurface_alphatest', 'prop_def_gbuff_glass'):
        '0 1 2 [2] [1] 3 4 5 6 -',
    ('IGC_opaque_subsurface_pbr_C_N_R_lerp',): 'u0 - 0 1 2 3 4 5 6 7 8 9',
    ('scene_def_gbuff_multimat', 'scene_def_gbuff_multimat_masking_nearMask'): '0 1 2 -',
    ('scene_def_gbuff_emitAmbient', 'scene_def_gbuff_emitAmbient_Sun'): '',
    ('igc_character_gbuff_lit_pbr_2sided',): 'u0 - u1 - 0 1 2 3 4 5 6 7 8 9 10 -',
    ('igc_character_gbuff_lit_pbr_alphaClip_2sided',): 'u0 - u1 - 0 1 2 3 4 5 6 7 8 9 10 11',
    ('prop_temp_shader', 'scene_temp_shader'): '0 1',
    ('scene_def_gbuff_basic_fuzzy_masking_boundingBox', 'scene_def_gbuff_basic_tilingScaleBB'): 'BoxI 0 [1] [0] 2',
    ('prop_def_gbuff_basic_bluenoise_alphatest_SecondAlpha', 'prop_def_gbuff_basic_bluenoise_alphatest_SecondAlpha_doubleside'):
        '0 [1] [0] 2 3 4',
    ('prop_def_gbuff_basic_coinglow_vertAnim_vat_rigid_body_dynamic_noAnim',): 'P 0 1 [2] [0] 3 4 5 -',
}
# The vertex colour in linear leads the vtex sets.
_ENV_BASIC_VS_COLOR = {
    ('scene_def_gbuff_basic_vtex',): '0 [1] [0] 2 3 4',
    ('prop_def_gbuff_basic_vtex',): '0 [1] [0] 2 3 -',
}
for _lead, _table in (('RawNone', _ENV_BASIC_VS), ('RawLinearColor', _ENV_BASIC_VS_COLOR)):
    for _shaders, _routing in _table.items():
        vertex_translator(*_shaders)((lambda g: lambda slot: (
            ('object_vs_main', [g]) if _skinned(slot) else ('instanced_vs_main', [g, normal_frame(slot)])))(
            _env_list(_routing, _lead)))
# The banners' flutter on the instanced root, its noise through transform 2 (1 on the blenddir).
for _shaders, (_routing, _anim) in {
    ('scene_def_gbuff_blenddir_vertanim_banner_alphatest_doubleSided',): ('I16 0 1 [2] [0] 3 4', 'VertexBannerAt<1>'),
    ('scene_def_gbuff_basic_hsv_vertanim_banner_alphatest', 'scene_def_gbuff_basic_hsv_vertanim_banner_alphatest_doublesided',
     'scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided_fresnel'):
        ('I16 0 1 2 3 [3] [1] 4 5 6 -', 'VertexBanner'),
}.items():
    vertex_translator(*_shaders)((lambda g, a: lambda slot: _instanced_anim(slot, g, a))(_env_list(_routing), _anim))


def _instanced_last(slot: dict, graph: str, anim: str):
    """A scene piece whose step runs again on last frame's clock (graphs/vertex/env_basic_vanim.slang)."""
    fade = 'FadeFloored' if reads(slot, 'cb2', 0) else 'FadeUnfloored'
    return 'instanced_anim_last_vs_main', [graph, normal_frame(slot), anim, fade]


# The colour-pivot swing; the banner flutters too.
vertex_translator('scene_def_gbuff_basic_vertanim_pivotswing_banner_alphatest')(
    lambda slot: _instanced_last(slot, _env_list('I16 0 1 2 [2] [1] 3 4 5'), 'VertexColorPivotSwing<ColorSwingInstance, 1>'))
vertex_translator('scene_def_gbuff_basic_vertanim_pivotswing_alphatest')(
    lambda slot: _instanced_last(slot, _env_list('I16 0 1 2 [2] [1] 3 4 5'), 'VertexColorPivotSwing<ColorSwingInstance, 0>'))
vertex_translator('prop_def_gbuff_basic_vertanim_pivotswing_alphatest')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 1 2 [2] [1] 3 4 5', first=8),
                                          'VertexColorPivotSwing<ColorSwingObject, 0>']))
vertex_translator('scene_def_gbuff_blenddir_vertAnim_buoyancy')(
    lambda slot: _instanced_anim(slot, _env_list('I16 0 [1] [0] 2 3 -'), 'VertexBuoyancy'))
vertex_translator('scene_def_gbuff_basic_vertAnim_wobble')(
    lambda slot: _instanced_anim(slot, _env_list('I16 0 [1] [0] 2'), 'VertexWobble'))
vertex_translator('prop_def_gbuff_basic_vertAnim_wobble')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 [1] [0] 2', first=8), 'VertexWobbleSeeded<ColorSwingObject>']))
for _shaders, _wind in {
    ('scene_def_gbuff_basic_vertanim_rotate_z',): 0, ('scene_def_gbuff_basic_vertanim_rotate_z_alphatest_doublesided',): 1,
}.items():
    vertex_translator(*_shaders)((lambda w: lambda slot: _instanced_anim(
        slot, 'RotateZTangentUvs<%s, %s>' % (_env_list('0 [1] [0] 2'), normal_frame(slot)), 'VertexRotateZ<%d>' % w))(_wind))
# BelialFade's collapse (graphs/belial_fade.slang); the emissive's program has none.
vertex_translator('scene_def_gbuff_BelialFade')(
    lambda slot: _instanced_anim(slot, _env_list('u0 - 0 [1] [0] 2'), 'VertexBelialCollapse'))
vertex_translator('scene_def_gbuff_basic_emissive_BelialFade')(_instanced(_env_list('u0 - 0 [1] [0] 2 3 - SeedI')))
vertex_translator('scene_def_gbuff_basic_vertanim_banner_alphatest_doubleSide_BelialFade')(
    lambda slot: _instanced_anim(slot, _env_list('u0 - I16 0 1 2 3 [1] [3] 4 5 6 -'),
                                 'VertexAnimThen<VertexBanner, VertexBelialCollapse>'))
vertex_translator('prop_def_gbuff_basic_vertanim_breathing')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 [1] [0] 2'), 'VertexPropBreathing']))
# The flow permutation carries uv0 raw at TEXCOORD8.
vertex_translator('prop_def_gbuff_hatred_dissolve_world')(
    lambda slot: ('object_anim_vs_main', [
        'HatredWorldUvs<%s, 12>' % _env_list('BoxO u0 - - - [0] 1 0 -') if declares_texcoord(slot, 8) else
        'HatredWorldUvs<%s, 11>' % _env_list('BoxO - - [0] 1 0 -'), 'VertexHatredDissolve']))
vertex_translator('prop_def_gbuff_basic_coinglow_vertAnim_vat_rigid_body_dynamic')(
    lambda slot: _vat(slot, _env_list('P u1 - u2 - u3 - 0 [1] 2 [0] 3 4 5 -'), 'VatRigid<%s, VatNoSettle>'))
vertex_translator('scene_def_gbuff_basic_vertanim_noise')(
    lambda slot: _instanced_last(slot, _env_list('u0 - 0 1 2 [1] 3 [2] [3] -', lead='RawLinearColor'),
                                 'VertexWindNoiseInstanced<2, 1, 3>'))


@vertex_translator('prop_def_gbuff_basic_ws_vertex_noise')
def _ws_vertex_noise(slot):
    graph = _env_list('0 [1] [0] 2 [2] 3 [3] 4 5 [5] 6 -', first=8)
    if any(t[0] == 'BLENDINDICES' for t in slot['measured']['streams']):
        return 'object_anim_vs_main', [graph, 'VertexWsNoise<WindNoiseSkinned, 3, 2, 5>']
    return 'object_pose_vs_main', [graph, 'ObjectRestPose<VertexWsNoise<WindNoiseRest, 3, 2, 5>>']
vertex_translator('prop_def_gbuff_basic_vertanim_banner_alphatest',
                  'prop_def_gbuff_basic_vertanim_banner_alphatest_doublesided')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 1 2 [2] [1] 3 4 5', first=8), 'VertexPropBanner']))
vertex_translator('prop_def_gbuff_aniso_va_sub_normalized')(
    lambda slot: ('object_pose_vs_main', [_env_list('u0 - 0 1 2 [2] [1] 3 4 5 6 7'), 'SubObjectScalarPose']))
vertex_translator('prop_def_gbuff_va_sub_normalized')(
    lambda slot: ('object_pose_vs_main', [_env_list('0 1 2 [2] [1] 3 4 5'), 'SubObjectScalarPose']))
vertex_translator('prop_def_gbuff_multimat_va_sub')(
    lambda slot: ('object_pose_vs_main', [_env_list('0 1 2 -'), 'SubObjectUnitPose']))
vertex_translator('prop_def_gbuff_basic_blendshape')(
    lambda slot: ('object_anim_vs_main', [_env_list('u1 - 0 [1] [0] 2 3 -'), 'VertexBlendshape']))
vertex_translator('IGC_actor_blood_mbVAT')(
    lambda slot: ('object_pose_vs_main', [_env_list(''), 'SimulationPoseHeld']))
vertex_translator('IGC_actor_blood_mbVAT3', 'IGC_BLD1140_actor_blood_mbVAT3')(
    lambda slot: ('object_pose_vs_main', [_env_list('u0 -'), 'VatLookupPose']))
vertex_translator('scene_def_gbuff_basic_vertexAnim_multipivot_flutter')(
    lambda slot: _instanced_anim(slot, _env_list('u3 - I16 0 [1] [0] 2'), 'VertexMultipivotFlutter'))


# ---- P30 actor vertex (fork F) ----
# The P30 actor families' vertex halves (graphs/vertex/actor_extra_uvs.slang and
# actor_extra_vanim.slang). ActorUvs as it stands:
vertex_translator(
    'IGC_opaque_subsurface_pbr_FullPrecision', 'IGC_opaque_subsurface_pbr_FullPrecision_albedoMult',
    'mount_opaque_alphatest_crystal', 'mount_opaque_crystal', 'mount_opaque_alphatest_subsurface',
    'mount_opaque_subsurface', 'mount_opaque_subsurface_emissiveFlow', 'hero_armorHair_store_high',
    'hero_opaque_alphatest_twoEmissive', 'hero_opaque_alphatest_veinPulsing', 'hero_opaque_twoEmissive',
    'hero_opaque_veinPulsing', 'monster_opaque_alphatest_iridescent', 'monster_opaque_iridescent',
    'mount_opaque_lightning', 'mount_opaque_pbr_glass', 'monster_hair', 'monster_opaque_alphatest_twoEmissive',
    'monster_opaque_twoEmissive', 'worldBoss_abysslord_boss_spawn', 'worldboss_treasurebeast',
    'mount_opaque_alphatest_parallax_iridescent', 'mount_opaque_parallax_iridescent', 'worldBoss_abysslord',
)(lambda slot: ('object_vs_main', [_actor_uvs(slot)]))
# A transform on uv1 among the pairs: fork E's list, from TEXCOORD7.
vertex_translator('hero_opaque_alphatest_waterFlow', 'hero_opaque_waterFlow')(
    lambda slot: ('object_vs_main', [_env_list('P u0 - - - N 0 1 2 3 [2] 4 5 6 7 8 9 10 11 -')]))
vertex_translator('monster_opaque_alphatest_effectOverlay', 'monster_opaque_effectOverlay')(
    lambda slot: ('object_vs_main', [_env_list('P u0 - u1 - - - N 0 1 2 3 4 5 6 7 8 9 [9] -', 'RawLinearColor')]))
vertex_translator('pet_spiritborn_ruler_dissolve')(lambda slot: ('object_vs_main', ['RulerDissolveUvs']))
vertex_translator('hero_opaque_alphatest_cloth_twitch', 'hero_opaque_cloth_twitch')(
    lambda slot: ('object_vs_main', ['ClothTwitchUvs']))
# P19's and P25's animations on more actors: the pulse; the noise directional through
# transforms of its own; the pivot movement with no last pose; the wind noise.
vertex_translator('item_opaque_alphatest_flowGem', 'item_opaque_flowGem')(
    lambda slot: ('object_anim_vs_main', [_anim_uvs(slot), 'VertexPulse']))
vertex_translator('hero_opaque_vfxLayer_ditherBlur_vertAnim_noise_directional',
                  'hero_opaque_vfxLayer_vertAnim_noise_directional')(
    lambda slot: ('object_anim_vs_main', [_anim_uvs(slot), 'VertexNoiseDirectionalAt<4, 3>']))
vertex_translator('mount_opaque_alphatest_iridescent_pivotmovement')(
    lambda slot: ('object_anim_vs_main', [_actor_uvs(slot), 'VertexPivotMovementOnce']))
_WIND_NOISE.update({
    'boss_vampire_vertAnim': ('WindNoiseActorRaw', 11, (4, 2, 8), True,
                              '0 1 2 3 [2] 4 [4] 5 6 [6] 7 8 [7] [8] 9 10 11 [11] 12'),
    'hero_armorHair': ('WindNoiseActorRaw', 11, (4, 3, 9), False, '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [9]'),
})
vertex_translator('boss_vampire_vertAnim', 'hero_armorHair')(_wind_noise)
# Its uv0 transform 1 comes again last: the list, after the raw normal at TEXCOORD11.
vertex_translator('monster_opaque_skin_layeredDissolve_vertAnim')(lambda slot: ('object_anim_vs_main', [
    _env_list('0 [1] 2 3 4 5 [4] 6 [6] 7 8 9 10 [10] 11 12 1 -', 'ActorRawNormalAt<11>', 12),
    _wind_anim(slot, (6, 4, 10), False)]))
# A new animation (graphs/vertex/actor_extra_vanim.slang).
vertex_translator('hero_opaque_twoEmissive_vertanim_pivotMove_Breathe')(
    lambda slot: ('object_anim_vs_main', [_actor_uvs(slot), 'VertexPivotMoveBreathe']))
