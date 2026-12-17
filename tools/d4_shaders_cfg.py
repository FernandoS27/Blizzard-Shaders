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
    # One meaning in every program (types/textures.slang).
    86: 'emissiveMaskMap', 151: 'exposureMap', 54: 'dyeMaskMap', 56: 'dyeRampMap', 145: 'subsurfaceMaskMap',
    212: 'detailNormalMap1', 213: 'detailNormalMap2', 214: 'detailNormalMap3',
    218: 'detailRoughnessMap1', 219: 'detailRoughnessMap2', 220: 'detailRoughnessMap3',
    88: 'flowMap', 191: 'forceSimMap',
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


# The mult-mask darkening's map (graphs/env/emissive/emissive.slang).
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


# The legendary fish's colour ramps (graphs/env/prop/fish.slang; type 1's is tex91).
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
    layout = 'HatredFlow' if 88 in slot['retail'][0]['textures'] else 'HatredPlain'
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
    return 'env_basic_ps_main', ['%s<PropLayoutAt%d>' % (graph, last_texcoord(slot) - 2), alpha_test(slot),
                                 facing(slot)]


@translator('scene_def_gbuff_basic_vertexAnim_buoyancy')
def _env_scene_dyed(slot):
    # Two UV sets, no emissive map's.
    return 'env_basic_ps_main', ['EnvSceneDyed<PropLayoutAt%d>' % (last_texcoord(slot) - 1), alpha_test(slot),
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


# The parallax layer's maps (graphs/actor/hero/surface.slang).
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


# The hair's gradient and `_2uv`'s colour-set mask (graphs/actor/hair/strands.slang).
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


# The skin's mask and the body art (graphs/actor/hero/skin.slang).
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


# The crystal's sparkle parallax layer (graphs/actor/hero/crystal.slang).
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


# The flowing blood's colour and normal maps (graphs/actor/hero/blood.slang).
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


# The hollow layer's swipe mask and metal (graphs/actor/hero/hollow.slang).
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


# The IGC procedural blood's normal map (graphs/actor/igc/pbr.slang).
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


# The hero VFX layer's noises (graphs/actor/hero/vfx.slang).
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


# The spiritborn ruler's veil mask (graphs/actor/companion/pet_ruler.slang).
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


# The water normal (graphs/actor/hero/water.slang).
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


# The effect overlay's roughness (graphs/actor/monster/overlay.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (115,) if i not in TEXTURE_ROLES})


@translator('monster_opaque_effectOverlay', 'monster_opaque_alphatest_effectOverlay')
def _actor_monster_effect_overlay(slot):
    # The distortion's transform (CBMatTex 16) is read before the emissive colour's (28).
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_OVERLAY_DISTORTION=16', 'D4_MATTEX_EMISSIVE=28', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['MonsterEffectOverlay', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


# The mounts' iridescence mask (graphs/actor/mount/iridescent.slang).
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


# The second and third scalar maps of the IGC subsurface (graphs/actor/igc/subsurface.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (216, 217) if i not in TEXTURE_ROLES})


@translator('IGC_opaque_subsurface_pbr_FullPrecision')
def _actor_igc_subsurface(slot):
    return ('actor_subsurface_spec_ps_main', ['IgcSubsurface', 'IgcTranslucency', alpha_test(slot), facing(slot),
                                              clip_volume(slot)], actor_defines(slot) + ['D4_S_uvNoiseSampler=s3'])


# ---- P31 actor_opaque (fork C) ------------------------------------------------------

@translator('hero_opaque_cloth_bloodFlow', 'hero_opaque_alphatest_cloth_bloodFlow')
def _actor_hero_cloth_blood_flow(slot):
    if reads(slot, 'cb3', 62) or facing(slot) != 'FacingTwoSided':
        return None  # the druid dissolve's permutation is not built; the aniso root turns two-sided draws only
    # The iridescence ramp's sampler comes first, the blood layer's noise last; the
    # transforms sit in the CBMatTex rows of textures 105, 11, 15, 51 and 88.
    defines = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
               'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_BLOOD_NOISE=16', 'D4_MATTEX_EMISSIVE=20',
               'D4_MATTEX_BLOOD_COLOR=28', 'D4_MATTEX_BLOOD_NORMAL=36', 'D4_MATTEX_BLOOD_FLOW=56']
    return ('actor_aniso_ps_main', ['HeroClothBloodFlow<HeroDissolveOff>', alpha_test(slot), clip_volume(slot)], defines)


@translator('monster_opaque_emissiveUV1', 'monster_opaque_alphatest_emissiveUV1')
def _actor_monster_emissive_uv1(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The two emissive masks' sampler comes last.
    return ('actor_ps_main', ['MonsterSkinWith<MonsterLayoutEmissiveUv1, MonsterOpacityAlbedo, MonsterSkinEmissiveUv1>',
                              alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot) + ['D4_S_emissiveMaskSampler=s3'])


@translator('item_opaque_waterFlow', 'item_opaque_alphatest_waterFlow')
def _actor_item_water(slot):
    if slot['retail'][0]['perm'] != 12:
        return None
    # The iridescence ramp's sampler comes first and moves the rest up one.
    return ('actor_ps_main', ['ItemWaterFlow', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('item_opaque_twitch', 'item_opaque_alphatest_twitch')
def _actor_item_twitch(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['ItemTwitch', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('boss_vampire_vertAnim_dissolve')
def _actor_boss_vampire_dissolve(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['BossVampireWith<BossVampireDissolve>', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('item_opaque_pbr_crystal')
def _actor_item_crystal(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['ItemCrystal', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_flowGem', 'mount_opaque_alphatest_flowGem', 'mount_opaque_pbr_flowGem_ditherBlur')
def _actor_mount_flow_gem(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    if slot['retail'][0]['shader'].endswith('_ditherBlur'):
        graph, test = 'MountFlowGem<MountOpacityChecker>', 'AlphaTestGreaterEqual'
    else:
        graph, test = 'MountFlowGem<MountOpacityAlbedo>', alpha_test(slot)
    # The distortion's transform (CBMatTex 28) is read before the emissive colour's (40).
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_GEM_DISTORTION=28', 'D4_MATTEX_EMISSIVE=40', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', [graph, test, facing(slot), clip_volume(slot)], defines)


@translator('hero_opaque_ditherBlur', 'hero_opaque_dithered')
def _actor_hero_dither(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    alpha = 'HeroOpacityChecker' if slot['retail'][0]['shader'].endswith('_ditherBlur') else 'HeroOpacityDithered'
    return ('actor_ps_main', ['HeroSurface<%s, HeroStandard, HeroEmissiveDithered, HeroFinishNone>' % alpha,
                              alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('worldboss_wanderingDeath')
def _actor_wandering_death(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    layout = 'WorldBossLayoutWanderingDeath'
    return ('actor_subsurface_ps_main', ['WorldBossWith<%s, WorldBossLayerTint>' % layout,
                                         'MonsterTranslucency<%s>' % layout, alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


# ---- P31 actor_opaque (fork C2) -----------------------------------------------------

@translator('hero_opaque_veinPulsing', 'hero_opaque_alphatest_veinPulsing')
def _actor_hero_vein(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    # The ramps' sampler comes first and moves the rest up one.
    return ('actor_ps_main', ['HeroVeinPulsing<HeroDissolveOff, HeroVeinLayout>', alpha_test(slot), facing(slot),
                              clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('HollowSwarmerSeed_sdr')
def _actor_hollow_seed(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # Every map on s0; the exposure's sampler is s1, the blue noise's s2.
    return ('actor_ps_main', ['HollowSwarmerSeed', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('mount_opaque_pbr_holographic_ditherBlur')
def _actor_mount_holographic(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['MountHolographic<MountOpacityChecker, MountHoloLayout>', 'AlphaTestGreaterEqual',
                              facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_hair_holographic')
def _actor_mount_hair_holographic(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The dithered strands are kept where they reach the reference.
    return ('actor_hair_ps_main', ['MountHairHolographic<MountHairHolo>', 'AlphaTestGreaterEqual'], actor_defines(slot))


@translator('prop_def_gbuff_LiquidFill')
def _actor_liquid_fill(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['PropLiquidFill', 'LiquidTranslucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)],
            ['D4_S_bubbleSampler=s1', 'D4_S_swipeSampler=s2', 'D4_S_dissolveSampler=s3'])


@translator('item_opaque_emissiveFlow', 'item_opaque_alphatest_emissiveFlow')
def _actor_item_emissive_flow(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    opacity = 'ItemOpacityMask' if 87 in slot['retail'][0]['textures'] else 'ItemOpacityAlbedo'
    return ('actor_ps_main', ['ItemEmissiveFlowing<%s, ItemShadingStandard>' % opacity, alpha_test(slot), facing(slot),
                              clip_volume(slot)], actor_defines(slot))


@translator('monster_opaque_skin_randomVariation')
def _actor_monster_random(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The variation mask's sampler is s3.
    return ('actor_subsurface_ps_main', ['MonsterSkinRandom', 'MonsterTranslucency<MonsterLayoutRandom>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)],
            actor_defines(slot) + ['D4_S_variationSampler=s3'])


@translator('mount_opaque_pbr_celetial_ditherBlur')
def _actor_mount_celestial(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The transforms sit in the CBMatTex rows of textures 86 (the nebula), 105 and 11, in that order.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_NEBULA=24', 'D4_MATTEX_SKY_DISTORTION=40', 'D4_MATTEX_EMISSIVE=48']
    return ('actor_ps_main', ['MountCelestial', 'AlphaTestGreaterEqual', facing(slot), clip_volume(slot)], defines)


@translator('mount_opaque_twitch', 'mount_opaque_alphatest_twitch')
def _actor_mount_twitch(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['MountTwitch<MountOpacityAlbedo>', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('mount_opaque_subsurface_parallax')
def _actor_mount_subsurface_parallax(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['MountSubsurfaceParallax', 'MonsterTranslucency<MountLayoutSubsurfaceParallax>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('IGC_opaque_subsurface_pbr_doubleSided')
def _actor_igc_subsurface_two_sided(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['IgcSubsurfaceTwoSided', 'IgcTranslucencyTwoSided', alpha_test(slot),
                                         facing(slot), clip_volume(slot)],
            actor_defines(slot) + ['D4_S_uvNoiseSampler=s3'])


@translator('companion_opaque_skin', 'companion_opaque_alphatest_skin')
def _actor_companion_skin(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['CompanionSkin', 'MonsterTranslucency<MonsterLayoutSkin>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_cloth_fuzzy', 'mount_opaque_alphatest_cloth_fuzzy')
def _actor_mount_cloth_fuzzy(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_aniso_tbn_ps_main', ['MountClothFuzzy<MountOpacityAlbedo>', alpha_test(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('npc_opaque_cloth')
def _actor_npc_cloth(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_aniso_ps_main', ['NpcCloth', alpha_test(slot), clip_volume(slot)], actor_defines(slot))


# ---- P31 actor_opaque (fork C3) ----

@translator('hero_opaque_vfxLayer_ditherBlur_vertAnim_noise_directional')
def _actor_hero_vfx_layer_dither(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=20', 'D4_MATTEX_VFX_NOISE2=24',
        'D4_MATTEX_VFX_DISTORTION=28', 'D4_MATTEX_VFX_EMISSIVE=32', 'D4_MATTEX_VFX_COLOR=56', 'D4_MATTEX_VFX_SHAPE=60']
    return ('actor_ps_main', ['HeroVfxLayerWith<HeroVfxAlphaDitherBlur>', alpha_test(slot), facing(slot),
                              clip_volume(slot)], defines)


@translator('mount_opaque_emissiveFlow', 'mount_opaque_alphatest_emissiveFlow')
def _actor_mount_emissive_flow(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['MountSurfaceE<MountOpacityAlbedo, HeroFlowOpaque, HeroFinishNone, HeroEmissiveFlowing>',
                              alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_alphatest_bloodflow')
def _actor_mount_blood_flow(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # As the heroes' blood flow: the ramp's sampler first, the noise's last.
    defines = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
               'D4_S_dissolveSampler=s4', 'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_BLOOD_COLOR=0',
               'D4_MATTEX_BLOOD_NORMAL=20', 'D4_MATTEX_BLOOD_FLOW=28', 'D4_MATTEX_BLOOD_NOISE=32', 'D4_MATTEX_EMISSIVE=40']
    return ('actor_ps_main', ['MountBloodFlow', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('mount_opaque_vfxLayer_ditherBlur')
def _actor_mount_vfx_layer_dither(slot):
    if slot['retail'][0]['perm'] != 12:
        return None
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=24', 'D4_MATTEX_VFX_NOISE2=28',
        'D4_MATTEX_VFX_DISTORTION=40', 'D4_MATTEX_VFX_COLOR=44', 'D4_MATTEX_VFX_EMISSIVE=48', 'D4_MATTEX_VFX_SHAPE=52']
    return ('actor_ps_main', ['MountVfxLayer<MountOpacityChecker>', alpha_test(slot), facing(slot), clip_volume(slot)],
            defines)


@translator('igc_SLY_fxRnD_monster_opaque_subsurface_pbr')
def _actor_igc_sly(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['IgcSlySkin', 'MonsterTranslucency<IgcSlyLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


# ---- P31 actor_opaque (fork C4) ----

@translator('hollow_monster_opaque_pbr_vertAnim_noise_directional')
def _actor_hollow_monster_noise(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The transforms sit where the hollow monster's do (graphs/actor/monster/hollow_noise.slang).
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_HOLLOW_EMISSIVE=28', 'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_HOLLOW_ALBEDO=40',
        'D4_MATTEX_HOLLOW_NORMAL=44', 'D4_MATTEX_HOLLOW_ROUGHNESS=48', 'D4_MATTEX_HOLLOW_METAL=52',
        'D4_MATTEX_HOLLOW_LAYER=56', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['HollowMonsterNoise', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


# The rock layers' metal and AO maps (graphs/actor/boss/world_boss_rock.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (118, 119, 122, 123) if i not in TEXTURE_ROLES})


@translator('worldboss_wanderingDeath_rockifyed')
def _actor_wandering_death_rock(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['WorldBossRock', 'MonsterTranslucency<WorldBossLayoutRock>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('boss_butcher_opaque_alphatest')
def _actor_boss_butcher(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['BossButcher', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('chr_opaque_skin_noCustomization', 'merc_opaque_skin')
def _actor_chr_skin(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    order = 'ChrSkinOrderMerc' if slot['retail'][0]['shader'] == 'merc_opaque_skin' else 'ChrSkinOrderChr'
    return ('actor_subsurface_ps_main', ['ChrSkin<%s>' % order, 'MonsterTranslucency<ChrLayoutSkin>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('boss_seahagDeathSkin_opaque_skin_dissolveWipe')
def _actor_seahag_death_skin(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The distortion map's transform sits in the CBMatTex row of texture 105.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + ['D4_MATTEX_SEAHAG_DISTORTION=20']
    return ('actor_subsurface_ps_main', ['BossSeahagDeathSkin', 'MonsterTranslucency<SeahagLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], defines)


# ---- P32 actor_opaque (fork C1) ----

# The colour noise's distortion map (graphs/actor/mount/color_noise.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (10,) if i not in TEXTURE_ROLES})


@translator('mount_opaque_colorNoise_emissive', 'mount_opaque_pbr_colorNoise_emissive_ditherBlur')
def _actor_mount_color_noise(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    if slot['retail'][0]['shader'].endswith('_ditherBlur'):
        graph, test = 'MountColorNoise<MountOpacityChecker>', 'AlphaTestGreaterEqual'
    else:
        graph, test = 'MountColorNoise<MountOpacityAlbedo>', alpha_test(slot)
    # The gradient reads through s3, the noise through s4; the transforms sit in the CBMatTex
    # rows of textures 51, 99, 10 and 11, in that order.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_CNOISE_NORMAL=16', 'D4_MATTEX_CNOISE_NOISE=20',
        'D4_MATTEX_CNOISE_DISTORTION=44', 'D4_MATTEX_EMISSIVE=48']
    return ('actor_ps_main', [graph, test, facing(slot), clip_volume(slot)], defines)


@translator('mount_opaque_vfxLayer')
def _actor_mount_vfx_layer_tested(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # As the dithered blur's (slot 709): the transforms of 197, 198, 105, 90, 202 and 93.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=24', 'D4_MATTEX_VFX_NOISE2=28',
        'D4_MATTEX_VFX_DISTORTION=40', 'D4_MATTEX_VFX_COLOR=44', 'D4_MATTEX_VFX_EMISSIVE=48', 'D4_MATTEX_VFX_SHAPE=52']
    return ('actor_ps_main', ['MountVfxLayerTested', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('mount_opaque_vfxLayer_dithered')
def _actor_mount_vfx_layer_dithered(slot):
    perm = slot['retail'][0]['perm']
    if perm not in (0, 12):
        return None
    # No exposure map: the blue noise's sampler is s1, the shape's and gradient's s2, the
    # noises' s3. The transforms of 197, 198, 105, 11, 90 and 93.
    defines = ['D4_S_point=s1', 'D4_S_dissolveSampler=s2', 'D4_S_uvNoiseSampler=s3', 'D4_MATTEX_VFX_NOISE1=12',
               'D4_MATTEX_VFX_NOISE2=16', 'D4_MATTEX_VFX_DISTORTION=24', 'D4_MATTEX_EMISSIVE=28',
               'D4_MATTEX_VFX_COLOR=52', 'D4_MATTEX_VFX_SHAPE=56']
    fresnel = 'MountVfxFresnel20' if perm == 12 else 'MountVfxFresnelOff'
    return ('actor_ps_main', ['MountVfxLayerDithered<%s>' % fresnel, alpha_test(slot), facing(slot), clip_volume(slot)],
            defines)


@translator('mount_opaque_pbr_glass')
def _actor_mount_glass(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['MountGlass', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_waterFlow', 'mount_opaque_alphatest_waterFlow')
def _actor_mount_water(slot):
    if slot['retail'][0]['perm'] != 12:
        return None
    # The iridescence ramp's sampler comes first and moves the rest up one.
    return ('actor_ps_main', ['MountWaterFlow', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('mount_hair_vertanim')
def _actor_mount_hair_vfx(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The layer's maps read through s4 (the shape and gradient through s3); its transforms
    # sit in the CBMatTex rows of textures 197, 198, 90, 105, 202 and 93.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=16', 'D4_MATTEX_VFX_NOISE2=20',
        'D4_MATTEX_VFX_DISTORTION=24', 'D4_MATTEX_VFX_EMISSIVE=28', 'D4_MATTEX_VFX_COLOR=44',
        'D4_MATTEX_VFX_SHAPE=48']
    return ('actor_hair_ps_main', ['MountHairVfx', 'AlphaTestGreaterEqual'], defines)


@translator('mount_opaque_pbr_hollow')
def _actor_mount_hollow(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The transforms sit in the CBMatTex rows of textures 202, 11, 13, 48, 113 and 117, then the layer's UV.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_HOLLOW_EMISSIVE=28', 'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_HOLLOW_ALBEDO=40',
        'D4_MATTEX_HOLLOW_NORMAL=44', 'D4_MATTEX_HOLLOW_ROUGHNESS=48', 'D4_MATTEX_HOLLOW_METAL=56',
        'D4_MATTEX_HOLLOW_LAYER=72', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['MountHollow', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('mount_opaque_pbr_cloth_fuzzy_dithered')
def _actor_mount_cloth_dithered(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_aniso_tbn_ps_main', ['MountClothFuzzyDithered', alpha_test(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('mount_hair_celestial')
def _actor_mount_hair_celestial(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The alpha noise's distortion reads through s3; the transforms sit in the CBMatTex rows
    # of textures 100, 86 (the nebula) and 105 (the screen's distortion), in that order.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s3', 'D4_MATTEX_HAIR_NOISE=12', 'D4_MATTEX_HAIR_NEBULA=16',
        'D4_MATTEX_HAIR_SKY_DISTORTION=28']
    return ('actor_hair_ps_main', ['MountHairCelestial', 'AlphaTestGreaterEqual'], defines)


@translator('mount_opaque_subsurface_emissiveFlow')
def _actor_mount_subsurface_flow(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The gradient reads through s3, the dissolve's sampler.
    return ('actor_subsurface_ps_main', ['MountSubsurfaceFlow', 'MonsterTranslucency<MountLayoutSubsurface>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_subsurface_celestial')
def _actor_mount_subsurface_celestial(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['MountSubsurfaceCelestial', 'MonsterTranslucency<MountLayoutSubsurfaceCelestial>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('mount_opaque_lightning')
def _actor_mount_lightning(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['MountLightning<MountOpacityAlbedo>', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('mount_opaque_alphatest_parallax_textureLerp')
def _actor_mount_texture_lerp(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The mirror textures' sampler comes first and moves the rest up one; CBMatTex 36 is
    # the mirror's distortion, 44 the emissive colour's.
    defines = ['D4_S_lerpTextureSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
               'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_EMISSIVE=44', 'D4_MATTEX_MIRROR_DISTORTION=36']
    return ('actor_ps_main', ['MountParallaxTextureLerp<MountOpacityAlbedo>', alpha_test(slot), facing(slot),
                              clip_volume(slot)],
            defines + [d for d in actor_defines(slot) if not d.startswith(('D4_S_', 'D4_MATTEX_'))])


# ---- P32 actor_opaque (fork C2) ----

@translator('worldboss_treasurebeast_portal')
def _actor_world_boss_portal(slot):
    if slot['retail'][0]['perm'] != 0 or 145 not in slot['retail'][0]['textures']:
        return None
    # The portal's ramp sampler comes first and moves the rest up one.
    layout = 'WorldBossLayoutSubsurface'
    return ('actor_subsurface_ps_main', ['WorldBossPortal<%s>' % layout, 'MonsterTranslucency<%s>' % layout,
                                         alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('item_opaque_emissiveFlicker', 'item_opaque_alphatest_emissiveFlicker')
def _actor_item_emissive_flicker(slot):
    if slot['retail'][0]['perm'] != 0 or 87 not in slot['retail'][0]['textures']:
        return None
    return ('actor_ps_main', ['ItemEmissiveFlicker', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


#: The goblins drawn as cloth everywhere, by shader (graphs/actor/monster/treasure_goblin.slang).
_GOBLIN_CLOTH = {'treasure_goblin_gold': 'GoblinGold', 'treasure_goblin_gemstone': 'GoblinGemstone',
                 'treasure_goblin_crafting': 'GoblinCrafting'}


@translator(*_GOBLIN_CLOTH)
def _actor_goblin_cloth(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_cloth_all_ps_main', [_GOBLIN_CLOTH[slot['retail'][0]['shader']], alpha_test(slot), facing(slot),
                                        clip_volume(slot)], actor_defines(slot))


@translator('treasure_goblin_resplendent')
def _actor_goblin_resplendent(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # Its transforms sit in the CBMatTex rows of textures 48 (and 49), 98, 202, 107 and 11, in that order.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_GOBLIN_DETAIL=12', 'D4_MATTEX_GRADIENT_NOISE=20', 'D4_MATTEX_BUMP=36', 'D4_MATTEX_GRADIENT=40',
        'D4_MATTEX_EMISSIVE=44', 'D4_S_uvNoiseSampler=s3']
    return ('actor_cloth_all_ps_main', ['GoblinResplendent', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


_GOBLIN_JELLY = {'treasure_goblin_obol': ('GoblinObol', 'GoblinObolTranslucency', [
    'D4_MATTEX_GOBLIN_DISTORTION=28', 'D4_MATTEX_GOBLIN_NOISE1=16', 'D4_MATTEX_GOBLIN_NOISE2=8', 'D4_MATTEX_EMISSIVE=32']),
    'treasure_goblin_gelatinous': ('GoblinGelatinous', 'GoblinGelatinousTranslucency', ['D4_MATTEX_GOBLIN_DISTORTION=28'])}


@translator(*_GOBLIN_JELLY)
def _actor_goblin_jelly(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    graph, translucency, rows = _GOBLIN_JELLY[slot['retail'][0]['shader']]
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_') and not d.startswith('D4_S_')] + rows + [
        'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_uvNoiseSampler=s3', 'D4_S_point=s4']
    return ('actor_subsurface_flag6_ps_main', [graph, translucency, alpha_test(slot), facing(slot), clip_volume(slot)],
            defines)


@translator('item_opaque_vfxLayer')
def _actor_item_vfx_layer(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # The transforms of 197, 198, 105, 202, 90 and 93; the layer's maps read through s4.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=24', 'D4_MATTEX_VFX_NOISE2=28',
        'D4_MATTEX_VFX_DISTORTION=40', 'D4_MATTEX_VFX_EMISSIVE=44', 'D4_MATTEX_VFX_COLOR=48', 'D4_MATTEX_VFX_SHAPE=52']
    return ('actor_ps_main', ['ItemVfxLayer', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('item_opaque_parallax_textureLerp')
def _actor_item_texture_lerp(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # As the mounts' mirror: its textures' sampler first; CBMatTex 36 the distortion, 44 the
    # emissive colour. No dither, so no point sampler.
    defines = ['D4_S_lerpTextureSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_uvNoiseSampler=s3',
               'D4_MATTEX_EMISSIVE=44', 'D4_MATTEX_MIRROR_DISTORTION=36']
    return ('actor_ps_main', ['ItemParallaxTextureLerp', alpha_test(slot), facing(slot), clip_volume(slot)],
            defines + [d for d in actor_defines(slot) if not d.startswith(('D4_S_', 'D4_MATTEX_'))])


@translator('item_opaque_pbr_bloodFlow')
def _actor_item_blood_flow(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # As the heroes' blood flow without the dissolve: the ramp's sampler first, the noise's last.
    defines = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
               'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_BLOOD_COLOR=0', 'D4_MATTEX_BLOOD_NORMAL=12',
               'D4_MATTEX_BLOOD_FLOW=36', 'D4_MATTEX_BLOOD_NOISE=40', 'D4_MATTEX_EMISSIVE=48']
    return ('actor_ps_main', ['ItemBloodFlow', alpha_test(slot), facing(slot), clip_volume(slot)],
            defines + [d for d in actor_defines(slot) if not d.startswith(('D4_S_', 'D4_MATTEX_'))])


@translator('item_opaque_pbr_unique_wings')
def _actor_item_unique_wings(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    # As the mounts' colour noise: the gradient through s3, the noise through s4; the
    # transforms of 99, 10, 11 and 51 in CBMatTex rows 8, 20, 24 and 32.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_CNOISE_NOISE=8', 'D4_MATTEX_CNOISE_DISTORTION=20',
        'D4_MATTEX_EMISSIVE=24', 'D4_MATTEX_CNOISE_NORMAL=32']
    return ('actor_ps_main', ['ItemUniqueWings', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


# ---- P32 actor_opaque (fork C3) ----

@translator('hero_human_LiquidFill')
def _actor_hero_liquid_fill(slot):
    perm = slot['retail'][0]['perm']
    if perm not in (0, 3):
        return None
    # Perm 3 is the druid's form: its ramp (159) shares the swipe's sampler, s3.
    dissolve = 'HeroLiquidDissolveDruid' if perm == 3 else 'HeroLiquidDissolveOff'
    return ('actor_subsurface_ps_main', ['HeroLiquidFill<%s>' % dissolve, 'LiquidTranslucency', alpha_test(slot),
                                         facing(slot), clip_volume(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_bubbleSampler=s2', 'D4_S_swipeSampler=s3', 'D4_S_dissolveSampler=s4'])


@translator('hero_opaque_alphatest_cloth_vertAnim')
def _actor_hero_cloth_vanim(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62) or facing(slot) != 'FacingTwoSided':
        return None
    return ('actor_aniso_ps_main', ['HeroCloth<HeroDissolveOff, HeroClothVertAnimLayout, HeroFlowNone, HeroClothFuzzy>',
                                    alpha_test(slot), clip_volume(slot)], actor_defines(slot))


@translator('hero_armorHair_vfxLayer_dithered_vertAnim_noise_directional')
def _actor_hero_armor_hair_vfx(slot):
    perm = slot['retail'][0]['perm']
    if perm not in (0, 6) or reads(slot, 'cb3', 62):
        return None
    # Perm 6 takes the albedo on the second UV set. The layer's maps read through s4 (the
    # shape and gradient through s3); its transforms sit in the CBMatTex rows of textures
    # 197, 198, 105, 202, 90 and 93.
    albedo = 'ArmorHairVfxAlbedoUv1' if perm == 6 else 'ArmorHairVfxAlbedoUv0'
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=16', 'D4_MATTEX_VFX_NOISE2=20',
        'D4_MATTEX_VFX_DISTORTION=24', 'D4_MATTEX_VFX_EMISSIVE=28', 'D4_MATTEX_VFX_COLOR=56',
        'D4_MATTEX_VFX_SHAPE=60']
    return ('actor_hair_ps_main', ['HeroArmorHairVfx<%s, %s>' % (clip_volume(slot), albedo), 'AlphaTestGreaterEqual'],
            defines)


@translator('hero_opaque_alphatest_colorNoise_emissive_vertanim_pulse', 'hero_opaque_colorNoise_emissive_vertanim_pulse')
def _actor_hero_color_noise(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    # No exposure map: the blue noise reads through s1, the gradient through s2 and the
    # noise through s3; the transforms sit in the CBMatTex rows of textures 51, 99, 10 and 11.
    return ('actor_ps_main', ['HeroColorNoise', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_point=s1', 'D4_S_dissolveSampler=s2', 'D4_S_uvNoiseSampler=s3', 'D4_MATTEX_CNOISE_NORMAL=16',
             'D4_MATTEX_CNOISE_NOISE=20', 'D4_MATTEX_CNOISE_DISTORTION=44', 'D4_MATTEX_EMISSIVE=48'])


@translator('hero_opaque_cloth_iridescent_dithered')
def _actor_hero_cloth_iridescent_dithered(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    # The iridescent cloth's samplers (the ramp's first), without the flow map or its G-buffer lanes.
    graph = 'HeroClothNoAniso<HeroCloth<HeroOpacityDithered, HeroIridescentNoFlow, HeroFlowNone, HeroClothIridescent> >'
    defines = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
               'D4_S_dissolveSampler=s4'] + [d for d in actor_defines(slot) if not d.startswith('D4_S_')]
    return ('actor_ps_main', [graph, alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('hero_opaque_subsurface_celestial')
def _actor_hero_subsurface_celestial(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    return ('actor_subsurface_ps_main', ['HeroSubsurfaceCelestial', 'MonsterTranslucency<HeroLayoutSubsurfaceCelestial>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('merc_opaque_cloth')
def _actor_merc_cloth(slot):
    if slot['retail'][0]['perm'] != 0 or facing(slot) != 'FacingTwoSided':
        return None
    return ('actor_aniso_ps_main', ['MercCloth', alpha_test(slot), clip_volume(slot)], actor_defines(slot))


@translator('hero_opaque_flowGem')
def _actor_hero_flow_gem(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    # The distortion's transform (CBMatTex 24) is read before the emissive colour's (28).
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_GEM_DISTORTION=24', 'D4_MATTEX_EMISSIVE=28', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['HeroFlowGem', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('companion_opaque_alphatest_cloth')
def _actor_companion_cloth(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62) or facing(slot) != 'FacingTwoSided':
        return None
    return ('actor_aniso_tbn_ps_main', ['CompanionCloth', alpha_test(slot), clip_volume(slot)], actor_defines(slot))


@translator('hero_hair_barbarianWrath')
def _actor_hero_hair_wrath(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    # The dithered strands are kept where they reach the reference.
    return ('actor_hair_ps_main', ['HeroHairWrath', 'AlphaTestGreaterEqual'], actor_defines(slot))


@translator('hero_opaque_vfxLayer')
def _actor_hero_vfx_sharpen(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_S_uvNoiseSampler=s4', 'D4_MATTEX_VFX_NOISE1=24', 'D4_MATTEX_VFX_NOISE2=36',
        'D4_MATTEX_VFX_DISTORTION=40', 'D4_MATTEX_VFX_EMISSIVE=48', 'D4_MATTEX_VFX_COLOR=44', 'D4_MATTEX_VFX_SHAPE=52']
    return ('actor_ps_main', ['HeroVfxLayerSharpen<HeroVfxAlphaOf<HeroDissolveOff> >', alpha_test(slot), facing(slot),
                              clip_volume(slot)], defines)


def _actor_companion_druid(base):
    """The companions' druid dissolve permutation (graphs/actor/companion/druid.slang); the
    rest goes to @p base."""
    def fn(slot):
        if slot['retail'][0]['shader'] == 'companion_opaque_alphatest' and reads(slot, 'cb3', 62):
            return ('actor_ps_main', ['CompanionOpaqueDruid', alpha_test(slot), facing(slot), clip_volume(slot)],
                    actor_defines(slot))
        return base(slot)
    return fn


TRANSLATORS['companion_opaque_alphatest'] = _actor_companion_druid(TRANSLATORS['companion_opaque_alphatest'])


def _actor_companion_skin_detail(base):
    """The companions' skin with the detail map sets (graphs/actor/companion/skin_detail.slang),
    permutation 12; the rest goes to @p base."""
    def fn(slot):
        if slot['retail'][0]['perm'] == 12 and not reads(slot, 'cb3', 62):
            return ('actor_subsurface_ps_main', ['CompanionSkinDetail', 'MonsterTranslucency<CompanionLayoutSkinDetail>',
                                                 alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))
        return base(slot)
    return fn


for _name in ('companion_opaque_skin', 'companion_opaque_alphatest_skin'):
    TRANSLATORS[_name] = _actor_companion_skin_detail(TRANSLATORS[_name])


@translator('hero_hair_ditherBlur')
def _actor_hero_hair_dither_blur(slot):
    if slot['retail'][0]['perm'] != 0 or reads(slot, 'cb3', 62):
        return None
    return ('actor_hair_ps_main', ['HeroHairDitherBlur<%s>' % clip_volume(slot), 'AlphaTestGreaterEqual'],
            actor_defines(slot))


# ---- P32 actor_opaque (fork C4) ----

@translator('IGC_POP_torch_cloth_opaque_pbr')
def _actor_igc_torch(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['IgcTorchCloth', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('IGC_hero_opaque_subsurface_pbr_bloodLerp')
def _actor_igc_hero_skin(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['IgcHeroSkinBlood', 'MonsterTranslucency<IgcHeroSkinLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)],
            actor_defines(slot) + ['D4_S_uvNoiseSampler=s3'])


@translator('IGC_SLA_amalgam_monster_opaque_subsurface_pbr')
def _actor_igc_amalgam(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['IgcAmalgamSkin', 'MonsterTranslucency<IgcAmalgamLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('IGC_doublesided_pbr_erode', 'IGC_doublesided_pbr_erode_vat')
def _actor_igc_erode(slot):
    vat = slot['retail'][0]['shader'].endswith('_vat')
    if slot['retail'][0]['perm'] != (6 if vat else 0):
        return None
    coverage, test = ('IgcPbrErodeDark', alpha_test(slot)) if vat else ('IgcPbrErodeEdgeDither', 'AlphaTestLessEqual')
    return ('actor_ps_main', ['IgcPbr<IgcPbrSetsErode, IgcPbrNormal, %s>' % coverage, test, facing(slot),
                              clip_volume(slot)], actor_defines(slot) + ['D4_S_uvNoiseSampler=s3'])


@translator('IGC_LSC3130_opaque_subsurface_pbr_doubleSided')
def _actor_igc_lsc3130(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['IgcLsc3130Dissolve', 'IgcLsc3130Translucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('IGC_opaque_subsurface_pbr_FullPrecision_albedoMult', 'IGC_opaque_subsurface_pbr_erode',
            'IGC_opaque_subsurface_pbr_vat')
def _actor_igc_subsurface_forms(slot):
    shader = slot['retail'][0]['shader']
    form, perm = {'IGC_opaque_subsurface_pbr_FullPrecision_albedoMult': ('IgcSubsurfaceAlbedoMult', 0),
                  'IGC_opaque_subsurface_pbr_erode': ('IgcSubsurfaceErode', 0),
                  'IGC_opaque_subsurface_pbr_vat': ('IgcSubsurfaceVat', 12)}[shader]
    if slot['retail'][0]['perm'] != perm:
        return None
    if form == 'IgcSubsurfaceAlbedoMult':
        test, defines = alpha_test(slot), actor_defines(slot) + ['D4_S_uvNoiseSampler=s3']
    else:
        # No exposure: the blue noise and the scalar layers' sampler move up one.
        test = 'AlphaTestLessEqual' if form == 'IgcSubsurfaceErode' else alpha_test(slot)
        defines = ['D4_S_point=s1', 'D4_S_uvNoiseSampler=s2']
    return ('actor_subsurface_spec_ps_main', ['IgcSubsurfaceOf<%s>' % form, 'IgcSubsurfaceTranslucencyOf<%s>' % form,
                                              test, facing(slot), clip_volume(slot)], defines)


@translator('igc_nec_skeleton_opaque_pbr')
def _actor_igc_nec_skeleton(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_ps_main', ['IgcNecSkeleton', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('igc_nec_golem_opaque_subsurface_pbr_colorLerp')
def _actor_igc_nec_golem(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['IgcNecGolem', 'MonsterTranslucency<IgcNecGolemLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


# The AO the IGC effect-R&D characters' scalar map swaps in (graphs/actor/igc/fx_rnd.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (121,) if i not in TEXTURE_ROLES})


@translator('SLY_fxRnd_IGC_hero_opaque_pbr', 'SLY_fxRnd_IGC_opaque_subsurface_pbr')
def _actor_igc_fx_rnd(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    if slot['retail'][0]['shader'] == 'SLY_fxRnd_IGC_opaque_subsurface_pbr':
        return ('actor_subsurface_ps_main', ['IgcFxHero<IgcFxSubsurfaceLayout>', 'IgcFxTranslucency<IgcFxSubsurfaceLayout>',
                                             alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))
    return ('actor_ps_main', ['IgcFxHero<IgcFxHeroLayout>', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


# ---- P32 actor_opaque (fork C5) ----

@translator('necro_corpse_opaque_subsurface_pbr_layeredDissolve')
def _actor_necro_corpse(slot):
    return ('actor_subsurface_ps_main', ['NecroCorpseSkin', 'MonsterTranslucency<MonsterLayoutSkinLayered>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('brambles_monster_opaque_pbr')
def _actor_brambles(slot):
    return ('actor_ps_main', ['BramblesMonster', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('vfx_actor_unique_mephisto')
def _actor_mephisto(slot):
    return ('actor_ps_main', ['MephistoVfx', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('monster_opaque_emissive_pulseVertically')
def _actor_monster_pulse(slot):
    # The glow's ramp is read with a sampler of its own, after the blue noise's.
    return ('actor_ps_main', ['MonsterPulseVertically', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot) + ['D4_S_rampSampler=s3'])


@translator('boss_malignantTube_vertanim_opaque', 'boss_malignantTube_vertanim_opaque_alphatest')
def _actor_malignant_tube(slot):
    # The tint layer and the emissive noise are read with the dissolve's sampler (s3).
    return ('actor_subsurface_ps_main', ['MalignantTube', 'MonsterTranslucency<MalignantTubeLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('hatred_monster_opaque_pbr')
def _actor_hatred_monster(slot):
    # The distortion map and the add-on's dissolve noise are read with s1; the emissive
    # colour map's transform is the last but one CBMatTex pair.
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_EMISSIVE=32', 'D4_S_uvNoiseSampler=s1']
    return ('actor_subsurface_ps_main', ['HatredMonster', 'HatredMonsterTranslucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)], defines)


@translator('prop_def_gbuff_SandFill')
def _actor_sand_fill(slot):
    return ('actor_subsurface_spec_ps_main', ['PropSandFill', 'LiquidTranslucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)],
            ['D4_S_swipeSampler=s1', 'D4_S_dissolveSampler=s2'])


@translator('procgen_monster_opaque')
def _actor_procgen_monster(slot):
    return ('actor_ps_main', ['ProcgenMonster', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('monster_feathers')
def _actor_monster_feathers(slot):
    return ('actor_hair_ps_main', ['MonsterFeathers', 'AlphaTestGreaterEqual'], actor_defines(slot))


@translator('monster_skin_frozenSwipe')
def _actor_monster_frozen_swipe(slot):
    return ('actor_model_ps_main', ['MonsterFrozenSwipe', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('procgen_lava_monster_opaque_pbr')
def _actor_procgen_lava(slot):
    # The distortion map is read with a sampler of its own, after the exposure's.
    return ('actor_ps_main', ['ProcgenLavaMonster', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot) + ['D4_S_uvNoiseSampler=s2'])


# ---- P32 actor_opaque (fork C6) ----

@translator('boss_duriel_abdomen')
def _actor_boss_duriel_abdomen(slot):
    return ('actor_subsurface_ps_main', ['DurielAbdomen', 'MonsterTranslucency<DurielAbdomenLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('worldBoss_abysslord_boss_spawn')
def _actor_world_boss_spawn(slot):
    return ('actor_subsurface_ps_main', ['AbyssLordSpawn', 'AbyssLordSpawnTranslucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


@translator('monster_opaque_waterFlow')
def _actor_monster_water(slot):
    # The iridescence ramp's sampler comes first and moves the rest up one.
    return ('actor_ps_main', ['MonsterWaterFlow', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('monster_opaque_bandages')
def _actor_monster_bandages(slot):
    return ('actor_ps_main', ['MonsterBandages', alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('brambles_monster_opaque_pbr_layeredDissolve')
def _actor_brambles_layered(slot):
    return ('actor_ps_main', ['BramblesMonsterLayered', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot))


@translator('vines_monster_opaque_pbr')
def _actor_vines(slot):
    return ('actor_subsurface_ps_main', ['VinesMonster', 'VinesTranslucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


@translator('monster_opaque_skin_layeredDissolve_bloodMask')
def _actor_monster_blood_mask(slot):
    return ('actor_subsurface_ps_main', ['MonsterSkinBloodMask', 'MonsterTranslucency<MonsterLayoutSkinLayered>',
                                         alpha_test(slot), facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('seahag_hair_pbr_vertexAnimation')
def _actor_seahag_hair(slot):
    # No exposure map, so the blue noise's sampler is s1.
    return ('actor_hair_ps_main', ['SeahagHair<%s>' % clip_volume(slot), 'AlphaTestGreaterEqual'],
            ['D4_S_point=s1'] + [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('malignant_tube_vertex_offset_opaque_pbr')
def _actor_malignant_tube(slot):
    # The emissive masks' sampler comes last.
    return ('actor_ps_main', ['MalignantTubeOffset', alpha_test(slot), facing(slot), clip_volume(slot)],
            actor_defines(slot) + ['D4_S_emissiveMaskSampler=s3'])


@translator('monster_opaque_hollowSwipe')
def _actor_hollow_swipe(slot):
    # The transforms sit where the hollow monster's do (graphs/actor/monster/hollow_noise.slang).
    defines = [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
        'D4_MATTEX_HOLLOW_EMISSIVE=28', 'D4_MATTEX_EMISSIVE=32', 'D4_MATTEX_HOLLOW_ALBEDO=40',
        'D4_MATTEX_HOLLOW_NORMAL=44', 'D4_MATTEX_HOLLOW_ROUGHNESS=48', 'D4_MATTEX_HOLLOW_METAL=52',
        'D4_MATTEX_HOLLOW_LAYER=56', 'D4_S_uvNoiseSampler=s3']
    return ('actor_ps_main', ['HollowMonsterSwipe', alpha_test(slot), facing(slot), clip_volume(slot)], defines)


@translator('monster_opaque_randomVariation')
def _actor_monster_random_ramp(slot):
    # No dither, so no blue noise: the ramp's sampler takes s2.
    return ('actor_ps_main', ['MonsterRandomRamp', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_rampSampler=s2'] +
            [d for d in actor_defines(slot) if not d.startswith('D4_S_')])


@translator('npc_hair_layeredDissolve')
def _actor_npc_hair_layered(slot):
    return ('actor_hair_ps_main', ['NpcHairLayered', 'AlphaTestGreaterEqual'], actor_defines(slot))


# ---- P24 vfx_actor_gbuffer (fork D)--------------------------------------------------

# The VFX uber's damage ramp (graphs/vfx/actor.slang).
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


# SpeedTree's force-sim map (graphs/speedtree/emissive.slang).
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


# ---- P31 env_layered, SpeedTree, VFX (fork B) ----

@translator('scene_def_gbuff_layered_directional_blend_fuzzy_masking_boundingBox')
def _env_layered_1dir_fuzzy_box(slot):
    return 'env_layered_ps_main', ['EnvLayered1FuzzyBox', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_2layer_flowmap_blend_vertAnim_hatred', 'prop_def_gbuff_2layer_flowmap_blend_vertAnim_hatred')
def _env_layered_2_flow(slot):
    return 'env_layered_ps_main', ['EnvLayered2Flow', alpha_test(slot), facing(slot)]


# The layered opaque tree's blending permutation (graphs/speedtree/layered.slang).
_SPEEDTREE_OPAQUE[(frozenset({1, 3, 11, 17, 40, 47, 62, 109, 112, 144}), True)] = 'SpeedTreeOpaqueLayeredBlend'


@translator('speed_tree_8_opaque_pbr_layered')
def _speedtree_detail_layered(slot):
    if frozenset(slot['retail'][0]['textures']) != {1, 3, 11, 17, 40, 47, 48, 62, 81, 109, 112, 144}:
        return None
    if reads_vector(slot, 'EnvBlendColor'):
        return None
    return 'speedtree_ps_main', ['SpeedTreeOpaqueDetailLayered'], ['D4_S_pigmentSampler=s2']


@translator('speed_tree_9_alpha_pbr_nearkMask')
def _speedtree_9_near_mask(slot):
    if frozenset(slot['retail'][0]['textures']) != _SPEEDTREE_TEXTURES or reads_vector(slot, 'EnvBlendColor'):
        return None
    return 'speedtree_tested_ps_main', ['SpeedTree9AlphaNearMask', alpha_test(slot)], ['D4_S_pigmentSampler=s2']


@translator('scene_def_gbuff_layered_2_directional_blend_physicalTranslucency_flutter')
def _env_layered_2_flutter(slot):
    return 'env_layered_translucent_ps_main', ['EnvLayered2Flutter', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_fuzzy')
def _env_layered_2_fuzzy(slot):
    return 'env_layered_ps_main', ['EnvLayered2Fuzzy', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic_dissolve')
def _env_layered_2_vat_dissolve(slot):
    return ('env_layered_ps_main', ['EnvLayered2VatDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


@translator('scene_def_global_layered_directional_worldZEmissive_masking_boundingBox')
def _env_layered_1_world_z_box(slot):
    return 'env_layered_ps_main', ['EnvLayered1WorldZEmissiveBox', alpha_test(slot), facing(slot)]


TEXTURE_ROLES.update({i: 'tex%d' % i for i in (114,) if i not in TEXTURE_ROLES})


@translator('scene_def_gbuff_layered_3_directional_blend_skipLayer2')
def _env_layered_3_skip_layer_2(slot):
    return 'env_layered_ps_main', ['EnvLayered3SkipLayer2', alpha_test(slot), facing(slot)]


#: `_colorGradient_pbrTex_vertexAnim`'s sets by permutation, read from each pixel program.
_VFX_GRADIENT_ANIM_UV_SETS = {
    0: dict(normal=0, roughness=1, noise1=2, metal=6, mask=8, color=9, shape=10, shapeAlt=12, dissolve=14),
    6: dict(normal=0, roughness=1, noise1=2, metal=6, mask=8, distortion=9, color=10, shape=11, shapeAlt=13, dissolve=15),
    9: dict(noise1=0, noise2=1, distortion=6, color=7, shape=9, shapeAlt=11, normal=12, roughness=13, metal=14, mask=15,
            dissolve=16),
}


@translator('vfx_actor_gBuffer_uber_lit_pbr_colorGradient_pbrTex_vertexAnim')
def _vfx_actor_uber_gradient_anim(slot):
    sets = _VFX_GRADIENT_ANIM_UV_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    return ('env_basic_ps_main', ['VfxActorUberGradientAnim<%s, %s, %s, VfxPbrMapped>' % vfx_actor_policies(slot),
                                  alpha_test(slot), facing(slot)], vfx_pairs(sets, slot) + _VFX_DITHERED_SAMPLERS)


@translator('vfx_actor_unique_gBuffer_layeredDissolve_lit_pbr', 'vfx_actor_unique_townPortal_scrollOfTownPortal')
def _vfx_layered_dissolve(slot):
    portal = 'true' if 'townPortal' in slot['retail'][0]['shader'] else 'false'
    return ('env_basic_ps_main', ['VfxLayeredDissolve<%s>' % portal, alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_vfxNoiseSampler=s4'])


@translator('vfx_houdiniVAT_gBuffer_gradient_lit')
def _vfx_houdini_vat_gradient(slot):
    return ('env_view_ps_main', ['VfxHoudiniVatGradient', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_VFX_FRESNEL=%d' % last_texcoord(slot)])


@translator('vfx_actor_unique_rogueArrow')
def _vfx_rogue_arrow(slot):
    sets = dict(normal=0, roughness=1, ao=2, color=3, metal=4, dissolve=5, mask=6)
    return ('env_basic_ps_main', ['VfxRogueArrow', alpha_test(slot), facing(slot)],
            vfx_pairs(sets, slot) + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                                     'D4_S_vfxNoiseSampler=s3'])


@translator('vfx_actor_hollow_tendrils_multiRibbons')
def _vfx_hollow_tendrils(slot):
    return ('env_basic_ps_main', ['VfxHollowTendrils', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_vfxNoiseSampler=s4'])


TEXTURE_ROLES.update({i: 'tex%d' % i for i in (4,) if i not in TEXTURE_ROLES})


@translator('vfx_actor_gbuffer_sphereMap_lit_pbr')
def _vfx_sphere_map(slot):
    sets = dict(metal=0, ao=1, normal=2, dissolve=3, mask=4, roughness=5)
    return ('env_basic_ps_main', ['VfxSphereMap', alpha_test(slot), facing(slot)],
            vfx_pairs(sets, slot) + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                                     'D4_S_vfxNoiseSampler=s3'])


# ---- P32 VFX (fork D) ----
# The last `vfx_actor_gbuffer` families (graphs/vfx/simple.slang).

@translator('vfx_actor_gbuffer_unique_lit_pbr_dissolveByTexture')
def _vfx_dissolve_by_texture(slot):
    return ('env_basic_ps_main', ['VfxDissolveByTexture', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2', 'D4_S_vfxNoiseSampler=s3'])


@translator('vfx_actor_unique_dreg_caster_tick_vertexAnimated')
def _vfx_dreg_caster_tick(slot):
    return ('env_basic_ps_main', ['VfxDregCasterTick', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2'])


@translator('vfx_actor_gbuffer_simple_lit_pbr_pbrTex_skinEnabled')
def _vfx_simple_pbr_tex(slot):
    if set(slot['retail'][0]['textures']) != {47, 93, 11, 86, 40, 112, 120, 116, 94, 151, 91}:
        return None
    sets = dict(normal=0, ao=1, roughness=2, color=3, metal=4, colorMask=5, dissolve=6, mask=7)
    return ('env_basic_ps_main', ['VfxSimplePbrTex', alpha_test(slot), facing(slot)],
            vfx_pairs(sets, slot) + _VFX_DITHERED_SAMPLERS[:3] + ['D4_S_point=s3', 'D4_S_vfxNoiseSampler=s4'])


@translator('vfx_actor_unique_batPlume')
def _vfx_bat_plume(slot):
    return 'env_basic_ps_main', ['VfxBatPlume', alpha_test(slot), facing(slot)], _VFX_TESTED_SAMPLERS


@translator('vfx_actor_gBuffer_uber_lit_pbr_heightmask_skinEnabled')
def _vfx_height_mask(slot):
    return ('env_basic_ps_main', ['VfxHeightMask', alpha_test(slot), facing(slot)],
            _VFX_DITHERED_SAMPLERS[:4] + ['D4_S_vfxNoiseSampler=s4'])


@translator('vfx_actor_gbuffer_uber_lit_pbr_dissolveNormal_Lip')
def _vfx_actor_uber_lip(slot):
    # TEXCOORD7 holds the border's V, not the actor's values; the sets start at TEXCOORD9.
    sets = dict(normal=2, roughness=3, noise1=4, noise2=5, metal=6, mask=7, distortion=8, color=9, shape=10,
                colorMask=11, shapeAlt=12, dissolve=13)
    return ('env_basic_ps_main', ['VfxActorUberLip<VfxActorSkinned, VfxNoiseTwo, VfxDistortionMapped>',
                                  alpha_test(slot), facing(slot)], vfx_pairs(sets, slot) + _VFX_TESTED_SAMPLERS)


@translator('vfx_hatred_trail')
def _vfx_hatred_trail(slot):
    return ('env_basic_ps_main', ['VfxHatredTrail', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3'])


@translator('vfx_ferro_fluid_puddle')
def _vfx_ferro_fluid_puddle_flat(slot):
    return 'env_view_ps_main', ['VfxFerroFluidPuddleFlat', alpha_test(slot), facing(slot)], _VFX_DITHERED_SAMPLERS


# ---- P32 env_layered, SpeedTree (fork B) ----

@translator('prop_def_gbuff_layered_2_directional_blend_HSVcontrol')
def _env_layered_2_prop_hsv_control(slot):
    return 'env_layered_ps_main', ['EnvLayered2PropHsvControl', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_detailNormal')
def _env_layered_2_detail(slot):
    return 'env_layered_ps_main', ['EnvLayered2Detail', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_directional_blend_detailNormal_alphatest')
def _env_layered_2_detail_alphatest(slot):
    return 'env_layered_ps_main', ['EnvLayered2DetailAlphaTest', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_low_quality')
def _env_layered_1_low_quality(slot):
    return 'env_layered_ps_main', ['EnvLayered1LowQuality', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_directional_blend_fuzzy_masking_nearMask')
def _env_layered_1_fuzzy_near_mask(slot):
    return 'env_layered_ps_main', ['EnvLayered1FuzzyNearMask', alpha_test(slot), facing(slot)]


@translator('IGC_BLD1200_groundPetalFX_scene_def_gbuff_layered_directional_blend_edgeTranslucency')
def _env_layered_1_petal_ice(slot):
    return ('env_layered_translucent_ps_main', ['EnvLayered1PetalEdgeTranslucency', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble_distanceRender_distortion')
def _env_layered_2_distance_render(slot):
    return ('env_layered_ps_main', ['EnvLayered2DistanceRender', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s2'])


@translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_skittering')
def _env_layered_2_hatred_skittering(slot):
    return ('env_layered_ps_main', ['EnvLayered2HatredSkittering', alpha_test(slot), facing(slot)],
            ['D4_S_skitterSampler=s2', 'D4_S_skitterColorSampler=s3'])


@translator('scene_def_gbuff_layered_2_directional_blend_shadow')
def _env_layered_2_shadow(slot):
    return 'env_layered_ps_main', ['EnvLayered2Shadow', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_layered_2_directional_blend_shadow')
def _env_layered_2_prop_shadow(slot):
    return 'env_layered_ps_main', ['EnvLayered2PropShadow', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_layered_2_mask_blend_vertAnim')
def _env_layered_mask_blend_vert_anim(slot):
    # The pixel program is the props' mask blend's.
    return 'env_layered_ps_main', ['EnvLayered2MaskBlend', alpha_test(slot), facing(slot)]


@translator('prop_def_gsoft_layered_2_WorldZGradient')
def _env_layered_2_prop_world_z(slot):
    return 'env_layered_soft_ps_main', ['EnvLayered2PropWorldZGradient', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_layered_2_directional_blend_edgeTranslucency')
def _env_layered_2_prop_ice(slot):
    return ('env_layered_translucent_ps_main', ['EnvLayered2PropEdgeTranslucency', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


# The tree shaders' other permutations (graphs/speedtree/static.slang), after the built ones.
def _after(shader, fn):
    built = TRANSLATORS.pop(shader)
    translator(shader)(lambda slot: built(slot) or fn(slot))


_after('scene_def_gbuff_tree_8_alpha_pbr', lambda slot: (
    'speedtree_tested_ps_main', ['SpeedTree8AlphaStaticUnblended', alpha_test(slot)])
    if slot['retail'][0]['perm'] == 0 and frozenset(slot['retail'][0]['textures']) == {1, 3, 17, 40, 62, 104, 109}
    else None)


@translator('scene_def_gbuff_tree_8_opaque_pbr')
def _speedtree_8_opaque_static(slot):
    textures = frozenset(slot['retail'][0]['textures'])
    if textures == {1, 3, 40, 62, 104} and not reads_vector(slot, 'EnvBlendColor'):
        return 'speedtree_ps_main', ['SpeedTreeOpaqueStatic']
    if textures == {1, 3, 40, 62} and reads_vector(slot, 'EnvBlendColor'):
        return 'speedtree_ps_main', ['SpeedTreeOpaqueStaticBlend']
    return None


@translator('speed_tree_9_opaque_pbr_nearMask')
def _speedtree_9_opaque_near_mask(slot):
    if frozenset(slot['retail'][0]['textures']) != _SPEEDTREE_TEXTURES or reads_vector(slot, 'EnvBlendColor'):
        return None
    return 'speedtree_tested_ps_main', ['SpeedTreeOpaqueNearMask', alpha_test(slot)], ['D4_S_pigmentSampler=s2']


_after('speed_tree_9_alpha_pbr_nearkMask', lambda slot: (
    'speedtree_tested_ps_main', ['SpeedTree9AlphaBlendNearMask', alpha_test(slot)], ['D4_S_pigmentSampler=s2'])
    if frozenset(slot['retail'][0]['textures']) == _SPEEDTREE_TEXTURES and reads_vector(slot, 'EnvBlendColor')
    else None)


@translator('speed_tree_8_alpha_pbr_Standard_DoubleSided_EmissiveTranslucency')
def _speedtree_8_emissive_translucency(slot):
    if frozenset(slot['retail'][0]['textures']) != _SPEEDTREE_TEXTURES - {104} or not reads_vector(slot, 'EnvBlendColor'):
        return None
    return ('speedtree_faced_ps_main', ['SpeedTree8AlphaEmissiveTranslucency', alpha_test(slot), facing(slot)],
            ['D4_S_pigmentSampler=s2'])


# ---- P31 env_basic (fork A) ----

@translator('igc_actor_gbuff_lit_pbr_2sided_Subsurface', 'igc_actor_gbuff_lit_pbr_2sided_Subsurface_Alpha')
def _env_igc_actor_subsurface(slot):
    sets = 'IgcActorSubsurfaceAlpha' if slot['retail'][0]['shader'].endswith('_Alpha') else 'IgcActorSubsurfaceOpaque'
    return ('actor_subsurface_ps_main', ['EnvIgcActorSubsurface<%s>' % sets, 'IgcActorSubsurfaceTranslucency<%s>' % sets,
                                         alpha_test(slot), facing(slot), clip_volume(slot)])


@translator('prop_def_gbuff_basic_bluenoise_vertanim_banner_doublesided_alphatest')
def _env_prop_banner_blue_noise(slot):
    return ('env_basic_ps_main', ['EnvPropBannerBlueNoise', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_emissive_pulsing_layered_2_mask_blend')
def _env_pulsing_mask_blend(slot):
    return ('env_basic_ps_main', ['EnvScenePulsingMaskBlend', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('prop_def_gbuff_multimat')
def _env_prop_multimat(slot):
    return 'env_basic_ps_main', ['EnvPropMultiMat', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_multimat_translucent', 'prop_def_gbuff_multimat_translucent',
            'prop_def_gbuff_multimat_emissive_translucent', 'scene_def_gbuff_multimat_emissive_translucent')
def _env_multimat_translucent(slot):
    shader = slot['retail'][0]['shader']
    layout = ('MultiMatTranslucentEmissive' if '_emissive_' in shader else
              'MultiMatTranslucentScene' if shader.startswith('scene_') else 'MultiMatTranslucentProp')
    return 'env_layered_translucent_ps_main', ['EnvMultiMatTranslucent<%s>' % layout, alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_goldtest_multimat')
def _env_prop_gold_test(slot):
    return ('env_basic_ps_main', ['EnvPropGoldTest', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('igc_actor_gbuff_lit_pbr_emissive', 'igc_actor_gbuff_lit_pbr_2sided_emissive', 'igc_bloodswipe_NKU')
def _env_igc_actor_emissive(slot):
    graph = 'EnvIgcBloodSwipe' if slot['retail'][0]['shader'] == 'igc_bloodswipe_NKU' else 'EnvIgcActorEmissive'
    return 'env_basic_ps_main', [graph, alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_emissive_mult', 'scene_def_gbuff_emissive_mult_mask_alphatest',
            'scene_def_gbuff_emissive_nomult')
def _env_emissive_mult(slot):
    graph = {'scene_def_gbuff_emissive_mult': 'EnvSceneMult',
             'scene_def_gbuff_emissive_mult_mask_alphatest': 'EnvSceneMultMaskOpaque',
             'scene_def_gbuff_emissive_nomult': 'EnvSceneEmissiveNoMult'}[slot['retail'][0]['shader']]
    return ('env_basic_ps_main', [graph, alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('prop_def_gbuff_basic_emissive_pulsing_vertanim_breathing')
def _env_prop_emissive_steady(slot):
    return 'env_view_ps_main', ['EnvPropEmissiveSteady', alpha_test(slot), facing(slot)], ['D4_S_gradientSampler=s2']


@translator('prop_def_gbuff_basic_emissive_vertAnim_vat_rigid_body_dynamic')
def _env_prop_emissive_vat(slot):
    return 'env_view_ps_main', ['EnvPropEmissiveVat', alpha_test(slot), facing(slot)], ['D4_S_gradientSampler=s2']


@translator('prop_def_gbuff_basic_daylight_compensated_emiss')
def _env_prop_daylight_emissive(slot):
    return ('env_view_ps_main', ['EnvPropDaylightEmissive', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2'])


@translator('scene_def_gbuff_basic_translucent')
def _env_scene_basic_translucent(slot):
    return 'env_layered_translucent_ps_main', ['EnvSceneBasicTranslucent', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_gem_chargeable', 'prop_def_gbuff_gem_vertAnim_vat_rigid_body_dynamic',
            'prop_def_gbuff_gem_vertAnim_vat_rigid_body_dynamic_noAnim')
def _env_gem_plain(slot):
    vat = slot['retail'][0]['shader'] == 'prop_def_gbuff_gem_vertAnim_vat_rigid_body_dynamic'
    return ('env_view_translucent_ps_main', ['EnvGemPlain<%s>' % ('GemPlainAt10' if vat else 'GemPlainAt7'),
                                             alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_triplanar_noAlbedo_dirShrink')
def _env_triplanar_shrink(slot):
    return 'env_view_ps_main', ['EnvTriplanarShrink', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_emissive_flicker_dissolve')
def _env_prop_flicker_dissolve(slot):
    return ('env_view_ps_main', ['EnvPropFlickerDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


@translator('prop_def_gbuff_basic_vertanim_noise_dissolve')
def _env_prop_noise_dissolve(slot):
    return ('env_basic_ps_main', ['EnvPropNoiseDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_rampSampler=s4'])


# ---- P31 env_basic (fork A2) ----

@translator('prop_def_gbuff_physicalTranslucency_dissolve')
def _env_prop_translucency_dissolve(slot):
    return ('env_layered_translucent_ps_main', ['EnvPropTranslucencyDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('prop_def_gbuff_basic_vertanim_pulse')
def _env_prop_pulse(slot):
    return 'env_basic_ps_main', ['EnvPropDyedFlash<PropLayoutAt%d>' % (last_texcoord(slot) - 2), alpha_test(slot),
                                 facing(slot)]


@translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_lilith_arena')
def _env_prop_lilith_arena(slot):
    return 'env_basic_ps_main', ['EnvPropLilithArena', alpha_test(slot), facing(slot)]


@translator('vfx_actor_unique_gBuffer_vertexOffset_growth_hellPortal')
def _env_growth_portal(slot):
    return 'env_basic_ps_main', ['EnvGrowthPortal', alpha_test(slot), facing(slot)], ['D4_S_exposureSampler=s1']


@translator('scene_absoluteBasic')
def _env_scene_absolute_basic(slot):
    return 'env_view_ps_main', ['EnvSceneAbsoluteBasic', alpha_test(slot), facing(slot)]


@translator('IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3')
def _env_igc_blood_vat(slot):
    return 'env_view_translucent_ps_main', ['EnvIgcBloodVat', alpha_test(slot), facing(slot)], ['D4_S_point=s0']


@translator('prop_def_gbuff_glass_scroll_emissive', 'scene_def_gbuff_glass_scroll_emissive')
def _env_glass_scroll(slot):
    return ('env_layered_translucent_ps_main', ['EnvGlassScroll', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_basic_fuzzy_masking_boundingBox')
def _env_scene_fuzzy_box_mask(slot):
    return 'env_basic_ps_main', ['EnvSceneFuzzyBoxMask', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_fuzzy_vertanim_banner')
def _env_scene_fuzzy_banner(slot):
    return 'env_basic_ps_main', ['EnvSceneFuzzySets<PropLayoutAt%d>' % (last_texcoord(slot) - 1), alpha_test(slot),
                                 facing(slot)]


@translator('scene_def_gbuff_vtex')
def _env_scene_vtex(slot):
    return ('env_view_ps_main', ['EnvSceneVtex', alpha_test(slot), facing(slot)],
            ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_cacheSampler=s3'])


@translator('prop_def_gbuff_blenddir_vtex', 'scene_def_gbuff_blenddir_vtex')
def _env_blend_dir_vtex(slot):
    return ('env_basic_ps_main', ['EnvBlendDirVtex', alpha_test(slot), facing(slot)],
            ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_cacheSampler=s3'])


@translator('scene_def_gbuff_triplanar')
def _env_triplanar(slot):
    return 'env_view_ps_main', ['EnvTriplanar', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_masking_nearMask')
def _env_prop_near_mask(slot):
    return 'env_basic_ps_main', ['EnvPropNearMask', alpha_test(slot), facing(slot)]


@translator('scene_opaque_emissive_mult_pbr')
def _env_scene_emissive_mult_pbr(slot):
    return ('env_basic_ps_main', ['EnvSceneEmissiveMultPbr', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2'])


@translator('scene_def_gbuff_basic_to_emissive_mult_mask')
def _env_scene_to_emissive(slot):
    return ('env_basic_ps_main', ['EnvSceneToEmissiveMultMask', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('IGC_genericMote')
def _env_igc_generic_mote(slot):
    return 'env_view_ps_main', ['EnvIgcGenericMote', alpha_test(slot), facing(slot)]


@translator('IGC_emission_timeOfDay')
def _env_igc_emission_time_of_day(slot):
    return 'env_view_ps_main', ['EnvIgcEmissionTimeOfDay', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_vertAnim_worldpivotswing')
def _env_scene_world_pivotswing(slot):
    # The cut ends the interpolants, after the two UV sets.
    return ('env_basic_ps_main', ['EnvSceneWorldPivotSwing<PropLayoutAt%d>' % (last_texcoord(slot) - 2), alpha_test(slot),
                                  facing(slot)])


@translator('goatman_corrupted')
def _env_goatman_corrupted(slot):
    return 'env_layered_translucent_ps_main', ['EnvGoatmanCorrupted', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_va_sub')
def _env_prop_va_sub_plain(slot):
    # prop_def_gbuff_va_sub_normalized's pixel program; only its constants move.
    return 'env_basic_ps_main', ['EnvPropVaSub', alpha_test(slot), facing(slot)]


@translator('prop_chest_resplendent')
def _env_prop_chest_resplendent(slot):
    return ('env_basic_ps_main', ['EnvPropChestResplendent', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('prop_def_gbuff_basic_iridescence')
def _env_prop_iridescence(slot):
    return ('env_basic_ps_main', ['EnvPropIridescence', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


@translator('prop_def_gbuff_blenddir_vertanim_banner_alphatest_doubleSided')
def _env_prop_blend_dir_banner(slot):
    return 'env_basic_ps_main', ['EnvPropBlendDirBanner', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_blenddir_vertAnim_vat_rigid_body_dynamic')
def _env_prop_blend_dir_vat(slot):
    # The three UV sets end the interpolants, after any the vertex animation adds.
    return ('env_basic_ps_main', ['EnvPropBlendDirSets<PropLayoutAt%d>' % (last_texcoord(slot) - 2), alpha_test(slot),
                                  facing(slot)])


@translator('prop_def_gbuff_emissive_pulsing_vertanim_banner_alphatest_doublesided')
def _env_prop_pulsing_banner(slot):
    return ('env_basic_ps_main', ['EnvPropPulsingBanner', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3',
             'D4_MATTEX_NOISE=%d' % mattex_row(slot)])


@translator('igc_character_gbuff_lit_pbr_vat')
def _env_igc_character_vat(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcCharacterVat', 'IgcCharacterVatTranslucency', alpha_test(slot),
                                         facing(slot), clip_volume(slot)])


@translator('scene_def_gbuff_basic_emissive_vertanim_breathing')
def _env_scene_emissive_breathing(slot):
    return ('env_view_ps_main', ['EnvSceneEmissiveBreathing', alpha_test(slot), facing(slot)],
            ['D4_S_point=s1', 'D4_S_gradientSampler=s2'])


@translator('scene_def_gbuff_hatred')
def _env_scene_hatred(slot):
    # The flowing permutation alone (the flow map, tex88).
    if 88 not in slot['retail'][0]['textures']:
        return None
    return 'env_basic_ps_main', ['EnvSceneHatredFlow', alpha_test(slot), facing(slot)]


@translator('actor_2sided_alphatest_pbr_Andariel')
def _env_actor_andariel(slot):
    return ('env_basic_ps_main', ['EnvActorAndariel', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('igc_character_gbuff_lit_pbr_erode')
def _env_igc_character_erode(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcCharacterErode', 'IgcCharacterErodeTranslucency', 'AlphaTestLessEqual',
                                         facing(slot), clip_volume(slot)])


@translator('Hair_pbr_rnd')
def _env_hair_rnd(slot):
    turn = 'HairFacingAlways' if declares(slot, 'SV_IsFrontFace') else 'HairFacingNone'
    turn = 'HairFacingTwoSided' if reads(slot, 'cb2', 10) else turn
    test = 'AlphaTestGreaterEqual' if reads(slot, 'cb1', 71) else 'AlphaTestOff'
    return 'env_hair_ps_main', ['EnvHairRnd', test, turn], ['D4_S_exposureSampler=s1']


# ---- P32 env_basic (fork A1) ----

@translator('IGC_inarius_debug_pbr', 'Character_Blockout', '_auto_test')
def _env_flat_small(slot):
    graph = {'IGC_inarius_debug_pbr': 'EnvIgcDebug', 'Character_Blockout': 'EnvCharacterBlockout',
             '_auto_test': 'EnvAutoTest'}[slot['retail'][0]['shader']]
    return 'env_view_ps_main', [graph, alpha_test(slot), facing(slot)]


@translator('npc_fakeshadow_vertexalpha_dither_skin')
def _env_npc_fake_shadow(slot):
    return 'env_view_ps_main', ['EnvNpcFakeShadow', 'AlphaTestGreaterEqual', facing(slot)]


@translator('SFD_blood_scalar_map_reveal')
def _env_blood_scalar_reveal(slot):
    return 'env_view_ps_main', ['EnvBloodScalarReveal', alpha_test(slot), facing(slot)]


TEXTURE_ROLES.update({i: 'tex%d' % i for i in (233,) if i not in TEXTURE_ROLES})


@translator('Hero_Eye')
def _env_hero_eye(slot):
    return ('env_basic_ps_main', ['EnvHeroEye', alpha_test(slot), facing(slot)],
            ['D4_S_eyeSampler=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('igc_donan_hair_pbr', 'igc_donan_hair_pbr_deathstage')
def _env_hair_donan(slot):
    stage = 'DonanHairDeathStage' if slot['retail'][0]['shader'].endswith('_deathstage') else 'DonanHairAlive'
    test = 'AlphaTestGreaterEqual' if reads(slot, 'cb1', 71) else 'AlphaTestOff'
    return 'env_hair_ps_main', ['EnvHairDonan<%s>' % stage, test, _hair_facing(slot)]


@translator('IGC_LSC_lilith_shieldwingdissolve_opaque_subsurface_pbr', 'IGC_LSC_1070_daggerformation_opaque_subsurface_pbr')
def _env_igc_dissolve(slot):
    layout = 'IgcDissolveDaggers' if '_daggerformation_' in slot['retail'][0]['shader'] else 'IgcDissolveShieldWing'
    return ('env_layered_translucent_ps_main', ['EnvIgcDissolve<%s>' % layout, alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('igc_BLD1140_blood_tears_fx_character_gbuff_lit_pbr')
def _env_igc_blood_tears(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcCharacterBloodTears', 'IgcBloodTearsTranslucency', alpha_test(slot),
                                         facing(slot), clip_volume(slot)])


@translator('igc_nfn_2080_gbuff_lit_pbr', 'igc_nfn_tears_static_gbuff_lit_pbr')
def _env_igc_nfn_tears(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcNfnTears', 'IgcNfnTearsTranslucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)])


@translator('IGC_NFN_2080_tears_opaque_subsurface_pbr')
def _env_igc_blood_tears_subsurface(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcBloodTearsSubsurface', 'IgcBloodTearsSubsurfaceTranslucency',
                                         alpha_test(slot), facing(slot), clip_volume(slot)])


@translator('actor_2sided_alphatest_pbr_dissolve_Andariel')
def _env_actor_andariel_dissolve(slot):
    return ('env_basic_ps_main', ['EnvActorAndarielDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_dissolveSampler=s3', 'D4_S_dissolveNoiseSampler=s4'])


@translator('actor_opaque_pbr_alphatest_dissolve')
def _env_actor_pbr_dissolve(slot):
    return ('env_basic_ps_main', ['EnvActorPbrDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_point=s1', 'D4_S_dissolveNoiseSampler=s2', 'D4_S_dissolveSampler=s3'])


@translator('actor_opaque_pbr_erode')
def _env_actor_pbr_erode(slot):
    return ('env_basic_ps_main', ['EnvActorPbrErode', 'AlphaTestLessEqual', facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('igc_character_gbuff_lit_pbr_erode_mask')
def _env_igc_character_erode_mask(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcCharacterErodeMask', 'IgcCharacterErodeTranslucency',
                                         'AlphaTestLessEqual', facing(slot), clip_volume(slot)])


@translator('igc_snow_def_gbuff_basic_subsurface')
def _env_igc_snow(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcSnow', 'IgcSnowTranslucency', alpha_test(slot), facing(slot),
                                         clip_volume(slot)])


@translator('igc_prop_gbuff_lit_pbr_detail')
def _env_igc_prop_detail(slot):
    return 'actor_ps_main', ['EnvIgcPropDetail', alpha_test(slot), facing(slot), clip_volume(slot)]


@translator('IGC_opaque_subsurface_pbr_HSV')
def _env_igc_hsv(slot):
    return 'env_layered_translucent_ps_main', ['EnvIgcHsv', alpha_test(slot), facing(slot)]


@translator('IGC_BLB_1220_FX_igc_actor_gbuff_lit_pbr_2sided_neyrelle')
def _env_igc_sleeve_burn(slot):
    return 'env_basic_ps_main', ['EnvIgcSleeveBurn', alpha_test(slot), facing(slot)]


@translator('actor_opaque_transmissive_fresnel_mask')
def _env_actor_transmissive_fresnel_mask(slot):
    return 'env_view_ps_main', ['EnvActorTransmissiveFresnelMask', alpha_test(slot), facing(slot)], ['D4_S_point=s1']


@translator('igc_actor_gbuff_lit_pbr_2sided_Subsurface_vat', 'EPL_1130_actor_gbuff_lit_pbr_2sided_Subsurface_vat')
def _env_igc_actor_ember(slot):
    layout = 'IgcEmberEpl' if slot['retail'][0]['shader'].startswith('EPL_') else 'IgcEmberIgc'
    return ('actor_subsurface_ps_main', ['EnvIgcActorEmber<%s>' % layout, 'IgcActorEmberTranslucency<%s>' % layout,
                                         alpha_test(slot), facing(slot), clip_volume(slot)])


# ---- P32 env_basic (fork A2) ----

@translator('prop_def_gbuff_basic_bluenoise_alphatest_doublesided_vertAnim_noise_directional')
def _env_prop_noise_directional(slot):
    return ('env_basic_ps_main', ['EnvPropDyedFlashBlueNoise<PropLayoutNoiseDirectional>', alpha_test(slot),
                                  facing(slot)])


@translator('prop_def_gbuff_basic_emissive_plusing_vertAnim_vat_soft_body_deformation',
            'prop_def_gbuff_basic_emissive_pulsing_vertAnim_vat_soft_body_deformation_noAnim')
def _env_prop_pulsing_soft(slot):
    sets = 'PulseSoftStill' if slot['retail'][0]['shader'].endswith('_noAnim') else 'PulseSoftAnimated'
    return ('env_basic_ps_main', ['EnvPropPulsingSoft<%s>' % sets, alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2'])


@translator('prop_def_gbuff_basic_emissive_vertAnim_vat_soft_body_deformation')
def _env_prop_soft_emissive(slot):
    return 'env_basic_ps_main', ['EnvPropDyedDayNight<PropLayoutAt8>', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_bluenoise_vertanim_banner_doubleSided_alphatest_masking_nearMask')
def _env_banner_blue_noise_near_mask(slot):
    if 87 in slot['retail'][0]['textures']:
        return None
    return ('env_layered_translucent_ps_main', ['EnvBannerBlueNoiseNearMask', alpha_test(slot), facing(slot)])


@translator('scene_def_gbuff_basic_fuzzy_vertanim_banner_masking_nearMask')
def _env_scene_fuzzy_banner_near_mask(slot):
    return 'env_basic_ps_main', ['EnvSceneFuzzyNearMask<PropLayoutAt%d>' % (last_texcoord(slot) - 1), alpha_test(slot),
                                 facing(slot)]


@translator('prop_def_gbuff_basic_fuzzy_vertanim_banner')
def _env_prop_fuzzy_banner(slot):
    return 'env_basic_ps_main', ['EnvPropFuzzySets<PropLayoutAt%d>' % (last_texcoord(slot) - 1), alpha_test(slot),
                                 facing(slot)]


@translator('prop_def_gbuff_va_soft_doublesided')
def _env_prop_va_soft(slot):
    return 'env_view_ps_main', ['EnvPropVaSoft', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertexAnim_multipivot_flutter')
def _env_prop_multipivot_flutter(slot):
    # The scene's graph; the props' program only moves its constants.
    return 'env_view_ps_main', ['EnvSceneMultipivot<PropLayoutAt9>', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertexAnim_multipivot')
def _env_prop_multipivot(slot):
    # The scene buoyancy's surface: no strip tint, no hit flash.
    return 'env_basic_ps_main', ['EnvSceneDyed<PropLayoutAt%d>' % (last_texcoord(slot) - 1), alpha_test(slot),
                                 facing(slot)]


@translator('prop_def_gbuff_basic_vertexAnim_buoyancy')
def _env_prop_buoyancy(slot):
    return 'env_basic_ps_main', ['EnvPropDyedFlashPlain<PropLayoutAt%d>' % (last_texcoord(slot) - 1), alpha_test(slot),
                                 facing(slot)]


@translator('prop_def_gbuff_va_flat')
def _env_prop_va_flat(slot):
    return 'env_view_ps_main', ['EnvPropVaFlat', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_vertAnim_sway')
def _env_scene_sway(slot):
    return 'env_basic_ps_main', ['EnvSceneDyedSway', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertanim_pulse_proximity')
def _env_prop_pulse_proximity(slot):
    # TEXCOORD10 is the proximity fade, after the three sets.
    return 'env_basic_ps_main', ['EnvPropDyedProximity<PropLayoutAt7>', alpha_test(slot), facing(slot)]


@translator('scene_def_global_vertanim_flutter_proximity_wellOfOblivion')
def _env_well_of_oblivion(slot):
    return 'env_basic_ps_main', ['EnvSceneNoHsvDayNight<PropLayoutAt%d>' % (last_texcoord(slot) - 2), alpha_test(slot),
                                 facing(slot)]


@translator('scene_def_gbuff_basic_vertanim_banner_forcesim_alphatest')
def _env_banner_forcesim(slot):
    return 'env_layered_translucent_ps_main', ['EnvBannerForceSim', alpha_test(slot), facing(slot)]


@translator('prop_opaque_scale_vertAnim')
def _env_prop_scale(slot):
    return ('env_basic_ps_main', ['EnvPropScaleVertAnim', alpha_test(slot), facing(slot)],
            ['D4_S_material=s1', 'D4_S_scaleAlphaSampler=s0'])


@translator('scene_def_gsoft_parallaxocclusion_vertAnim_vat_rigid_body_dynamic')
def _env_pom_vat(slot):
    return ('env_basic_ps_main', ['EnvParallaxOcclusionVat', alpha_test(slot), facing(slot)],
            ['D4_S_pomSampler=s2'])


@translator('scene_def_gbuff_basic_vertanim_banner_alphatest_iridescence')
def _env_banner_iridescence(slot):
    return ('env_layered_translucent_ps_main', ['EnvBannerIridescence', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


# ---- P32 env_basic (fork A3) ----

@translator('scene_def_gbuff_emitAmbient_grad')
def _env_scene_emit_ambient_grad(slot):
    return 'env_view_ps_main', ['EnvSceneEmitAmbientGrad', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_emitAmbient_Sun')
def _env_scene_emit_ambient_sun(slot):
    return 'env_view_ps_main', ['EnvSceneEmitAmbientSun', alpha_test(slot), facing(slot)]


@translator('OVERRIDE_invisibleWithShadows')
def _env_invisible_with_shadows(slot):
    return 'env_view_ps_main', ['EnvInvisibleWithShadows', alpha_test(slot), facing(slot)]


@translator('editor_portal_dither')
def _env_editor_portal_dither(slot):
    if slot['retail'][0]['textures'] != [40, 1]:
        return None
    return 'env_view_ps_main', ['EnvEditorPortalDither', alpha_test(slot), facing(slot)]


@translator('prop_opaque_emissive_mult_pbr')
def _env_prop_emissive_mult_pbr(slot):
    return ('env_basic_ps_main', ['EnvPropEmissiveMultPbr', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2'])


@translator('scene_def_gbuff_emissive_mult_campfire')
def _env_scene_emissive_mult_campfire(slot):
    return ('env_basic_ps_main', ['EnvSceneEmissiveMultCampfire', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2'])


@translator('scene_def_gbuff_emissive_nomult_doublesided')
def _env_scene_emissive_nomult(slot):
    return ('env_basic_ps_main', ['EnvSceneEmissiveNoMultDoubleSided', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


# The Hatred scenery's permutation without the flow map; the flowing one stays P31's.
_env_scene_hatred_flow = TRANSLATORS.pop('scene_def_gbuff_hatred')


@translator('scene_def_gbuff_hatred')
def _env_scene_hatred_any(slot):
    if slot['retail'][0]['textures'] == [40, 81, 63, 1, 3, 86, 62]:
        return 'env_basic_ps_main', ['EnvSceneHatredPlain', alpha_test(slot), facing(slot)]
    return _env_scene_hatred_flow(slot)


@translator('scene_debug_emissive')
def _env_scene_debug_emissive(slot):
    return ('env_view_ps_main', ['EnvSceneDebugEmissive', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_gradientSampler=s2'])


@translator('scene_def_gbuff_screenSpace_emissive_uvscale')
def _env_scene_screen_space_emissive(slot):
    return ('env_view_ps_main', ['EnvSceneScreenSpaceEmissive', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2'])


@translator('prop_def_gbuff_emissive_mult_mask_alphaTest_doublesided')
def _env_prop_mult_mask_two_sided(slot):
    return ('env_basic_ps_main', ['EnvPropMultMaskTwoSided', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


# The tornado dissolve's map (graphs/env/prop/tornado.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (42,) if i not in TEXTURE_ROLES})


@translator('prop_def_gbuff_emissive_mult_mask_tornado')
def _env_prop_tornado(slot):
    return ('env_basic_ps_main', ['EnvPropTornado', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('prop_def_gbuff_emissive_mult_mask_tornado_dissolve')
def _env_prop_tornado_dissolve(slot):
    return ('env_basic_ps_main', ['EnvPropTornadoDissolve', alpha_test(slot), facing(slot)],
            ['D4_S_dissolveSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_gradientSampler=s4'])


@translator('prop_def_gbuff_basic_chargeable')
def _env_prop_chargeable(slot):
    return ('env_basic_ps_main', ['EnvPropChargeable', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('prop_def_gbuff_basic_chargeable_UV1AlphaGradient')
def _env_prop_chargeable_gradient(slot):
    return ('env_basic_ps_main', ['EnvPropChargeableGradient', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


@translator('prop_def_gbuff_basic_scroll_emissive')
def _env_prop_scroll_emissive(slot):
    return ('env_basic_ps_main', ['EnvPropScrollEmissive<PropLayoutAt%d>' % (last_texcoord(slot) - 2), alpha_test(slot),
                                  facing(slot)], ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_basic_bluenoise_alphatest_emissive')
def _env_scene_blue_noise_emissive(slot):
    return ('env_view_ps_main', ['EnvSceneBlueNoiseEmissive', alpha_test(slot), facing(slot)],
            ['D4_S_point=s1', 'D4_S_gradientSampler=s2'])


@translator('scene_def_gbuff_basic_to_emissive_mult_mask_alphatest', 'prop_def_gbuff_basic_to_emissive_mult_mask')
def _env_to_emissive_faded(slot):
    return ('env_basic_ps_main', ['EnvToEmissiveMultMaskFaded', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3'])


@translator('scene_def_gbuff_basic_to_emissive_mult_mask_skinned')
def _env_scene_to_emissive_skinned(slot):
    return ('env_basic_ps_main', ['EnvSceneToEmissiveSkinned', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


TEXTURE_ROLES.update({i: 'tex%d' % i for i in (193, 199) if i not in TEXTURE_ROLES})


@translator('procgen_firechain_opaque')
def _env_procgen_firechain(slot):
    return ('env_basic_ps_main', ['EnvProcgenFireChain', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2', 'D4_S_vfxNoiseSampler=s3'])


@translator('scene_def_gbuff_hatred_dissolve_world')
def _env_scene_hatred_world(slot):
    return ('env_basic_ps_main', ['EnvSceneHatredDissolveWorld<HatredPlain, HatredWorldAt11>', alpha_test(slot),
                                  facing(slot)], ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


@translator('prop_def_gbuff_hatred_dissolve_world_sine')
def _env_hatred_world_sine(slot):
    if 88 not in slot['retail'][0]['textures']:
        return None
    return ('env_basic_ps_main', ['EnvHatredDissolveWorldSine<HatredFlow, HatredWorldAt12>', alpha_test(slot),
                                  facing(slot)], ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2'])


@translator('scene_def_gbuff_emissive_translucent_candles')
def _env_scene_candles_translucent(slot):
    return ('env_layered_translucent_ps_main', ['EnvSceneCandlesTranslucent', alpha_test(slot), facing(slot)],
            ['D4_S_point=s1', 'D4_S_gradientSampler=s2'])


# ---- P32 env_basic (fork A4) ----

@translator('scene_def_gbuff_multimat_masking_nearMask')
def _env_scene_multimat_near_mask(slot):
    return 'env_basic_ps_main', ['EnvSceneMultiMatNearMask', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_heraldry', 'scene_def_gbuff_heraldry')
def _env_heraldry(slot):
    return 'env_basic_ps_main', ['EnvHeraldry', alpha_test(slot), facing(slot)], ['D4_S_heraldrySampler=s1']


@translator('prop_def_gbuff_basic_masking_local_height')
def _env_prop_local_height_mask(slot):
    return 'env_basic_ps_main', ['EnvPropLocalHeightMask', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_masking_boundingBox')
def _env_prop_box_mask(slot):
    return 'env_basic_ps_main', ['EnvPropBoxMask', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_bluenoise_alphatest_masking_nearMask')
def _env_scene_blue_noise_near_mask(slot):
    return 'env_basic_ps_main', ['EnvSceneBlueNoiseNearMask', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_aniso_vertcolor')
def _env_scene_aniso_vertcolor(slot):
    return 'env_aniso_view_ps_main', ['EnvSceneAnisoVertColor', alpha_test(slot), _hair_facing(slot)]


@translator('scene_def_gbuff_parallax')
def _env_scene_parallax(slot):
    return 'env_basic_ps_main', ['EnvSceneParallax', alpha_test(slot), facing(slot)]


@translator('vfx_scene_def_gbuff_basic')
def _env_vfx_scene_basic(slot):
    graph = 'EnvVfxSceneEmissive' if 86 in slot['retail'][0]['textures'] else 'EnvVfxSceneBasic'
    return 'env_basic_ps_main', [graph, alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_translucency')
def _env_scene_translucency(slot):
    return 'env_layered_translucent_ps_main', ['EnvSceneTranslucency', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_bluenoise_alphatest_distort')
def _env_scene_blue_noise_distort(slot):
    return ('env_basic_ps_main', ['EnvSceneBlueNoiseDistort', alpha_test(slot), facing(slot)],
            ['D4_S_uvNoiseSampler=s2'])


@translator('prop_def_gbuff_basic_distancefade')
def _env_prop_distance_fade(slot):
    return 'env_basic_ps_main', ['EnvPropDistanceFade', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_blenddir_uvscale')
def _env_blend_dir_uvscale(slot):
    return 'env_basic_ps_main', ['EnvBlendDirUvScale', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_shiftingSands')
def _env_scene_shifting_sands(slot):
    return 'env_basic_ps_main', ['EnvSceneShiftingSands', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_glass_simple')
def _env_glass_simple(slot):
    return ('env_view_translucent_ps_main', ['EnvGlassSimple', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2'])


@translator('prop_def_gbuff_basic_subsurface_alphatest', 'scene_def_gbuff_basic_subsurface_alphatest')
def _env_subsurface_fresnel(slot):
    return 'env_layered_translucent_ps_main', ['EnvSubsurfaceFresnel', alpha_test(slot), facing(slot)]


@translator('scene_def_gbuff_basic_shadow')
def _env_scene_shadow(slot):
    return 'env_basic_ps_main', ['EnvSceneShadow', alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_bluenoise_alphatest_hellcloth')
def _env_prop_hellcloth(slot):
    return ('env_basic_ps_main', ['EnvPropHellcloth', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s2', 'D4_S_uvNoiseSampler=s3'])


@translator('prop_def_gbuff_layered_2_directional_blend_vtex')
def _env_layered_vtex_prop(slot):
    return ('env_view_ps_main', ['EnvLayered2VtexProp', alpha_test(slot), facing(slot)],
            ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_cacheSampler=s3'])


@translator('prop_def_gbuff_basic_vtexMask')
def _env_prop_vtex_mask(slot):
    return ('env_basic_ps_main', ['EnvPropVtexMask', alpha_test(slot), facing(slot)],
            ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_cacheSampler=s3'])


# ---- P32 leftovers (fork L1) ----

@translator('prop_def_gbuff_custom_iridescence')
def _env_prop_custom_iridescence(slot):
    # The gradient's noise (texture 98) has its UV transform in CBMatTex.
    k = slot['retail'][0]['textures'].index(98)
    return ('env_basic_ps_main', ['EnvPropCustomIridescence', alpha_test(slot), facing(slot)],
            ['D4_MATTEX_IRIDESCENT_NOISE=%d' % (4 * k)])


@translator('scene_def_gbuff_snow')
def _env_scene_snow(slot):
    return 'env_view_translucent_ps_main', ['EnvSceneSnow', alpha_test(slot), facing(slot)]


@translator('procgen_apparitions_monster_opaque_pbr')
def _env_procgen_apparition(slot):
    # The colour ramp's sampler first, then the maps', the exposure's and the variation mask's.
    return ('env_view_ps_main', ['EnvProcgenApparition', alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_variationSampler=s3'])


@translator('duriel_body_intro')
def _env_duriel_body_intro(slot):
    return ('env_basic_ps_main', ['EnvDurielBodyIntro', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_dissolveNoiseSampler=s3'])


# The rain droplets' permutation (66) adds two maps to the blended alpha tree.
_after('speed_tree_8_alpha_pbr', lambda slot: (
    'speedtree_ps_main', ['SpeedTreeAlphaHydrophobic'], ['D4_S_pigmentSampler=s2'])
    if slot['retail'][0]['perm'] == 66 and frozenset(slot['retail'][0]['textures']) == _SPEEDTREE_TEXTURES | {52, 106}
    else None)


# ---- P32 leftovers (fork L2) ----

@translator('IGC_prop_def_gbuff_basic_doublesided_BLACtest')
def _env_igc_prop_blac(slot):
    return 'env_basic_ps_main', ['EnvIgcPropBlacTest', alpha_test(slot), facing(slot)]


@translator('igc_prop_def_gbuff_basic_ws_vertex_noise_vat')
def _env_igc_prop_vat_noise(slot):
    return 'env_basic_ps_main', ['EnvIgcPropVatNoise', alpha_test(slot), facing(slot)]


@translator('IGC_NBB_1130_FX_neyrelle_IGC_opaque_subsurface_pbr')
def _env_igc_neyrelle_subsurface(slot):
    return 'env_layered_translucent_ps_main', ['EnvIgcNeyrelleSubsurface', alpha_test(slot), facing(slot)]


@translator('IGC_NBB_1130_FX_neyrelle_igc_character_gbuff_lit_pbr')
def _env_igc_neyrelle_character(slot):
    return ('actor_subsurface_ps_main', ['EnvIgcNeyrelleCharacter', 'IgcNeyrelleCharacterTranslucency', alpha_test(slot),
                                         facing(slot), clip_volume(slot)])


@translator('IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided')
def _env_igc_neyrelle_sleeve(slot):
    return ('env_basic_ps_main', ['EnvIgcNeyrelleSleeve', alpha_test(slot), facing(slot)],
            ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3'])


# ---- P32 leftovers (fork L3) ----

@translator('SLY_fxRnd_IGC_hero_opaque_subsurface_pbr')
def _actor_igc_fx_rnd_detail(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('actor_subsurface_ps_main', ['IgcFxHeroDetail<IgcFxHeroSubsurfaceLayout>',
                                         'IgcFxHeroTranslucency<IgcFxHeroSubsurfaceLayout>', alpha_test(slot),
                                         facing(slot), clip_volume(slot)], actor_defines(slot))


@translator('IGC_BLB_1180_FX_igc_character_gbuff_lit_pbr_neyrelle_arm_closeup',
            'IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle')
def _actor_igc_neyrelle_blb(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    graph, layout = (('IgcNeyrelleArm', 'IgcNeyrelleArmLayout') if slot['retail'][0]['shader'].endswith('_arm_closeup')
                     else ('IgcNeyrelleBlbSubsurface', 'IgcNeyrelleBlbSubsurfaceLayout'))
    return ('actor_subsurface_ps_main', [graph, 'IgcNeyrelleBlbTranslucency<%s>' % layout, alpha_test(slot), facing(slot),
                                         clip_volume(slot)], actor_defines(slot))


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
    """Every `mat(Name)`, `matOn(Name)` and `matOff(Name)` the module reads: a zero in
    types/material_defaults.slang, and a define in each slot whose shader has it."""
    global _USED
    if _USED is None:
        _USED = set()
        for f in MODULE_DIR.rglob('*.slang'):
            _USED |= set(re.findall(r'\bmat(?:On|Off)?\(\s*(\w+)\s*\)', f.read_text('utf-8')))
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


_GRAPH_FILES: dict | None = None


def graph_files() -> dict:
    """Each graph type (graphs/) -> the file that defines it."""
    global _GRAPH_FILES
    if _GRAPH_FILES is None:
        _GRAPH_FILES = {}
        for f in sorted((MODULE_DIR / 'graphs').rglob('*.slang')):
            if f.name == 'all.slang':
                continue
            rel = f.relative_to(MODULE_DIR).as_posix()[:-len('.slang')]
            for name in re.findall(r'^(?:public )?(?:struct|interface|enum|typealias) (\w+)', f.read_text('utf-8'), re.M):
                assert _GRAPH_FILES.setdefault(name, rel) == rel, (name, rel)
    return _GRAPH_FILES


def slot_graphs(specialize) -> str:
    """The define that loads only the graph files a slot's -specialize names (d4_shaders.slang).
    Each graph file includes what it uses from another, so the slot type-checks a few files
    instead of all of graphs/."""
    files = sorted({graph_files()[n] for s in specialize for n in re.findall(r'\w+', s) if n in graph_files()})
    return 'D4_SLOT_GRAPHS=' + ''.join('__include "%s";' % f for f in files)


def spec_of(bundle: str, slot: dict) -> Spec | None:
    spec = _spec_of(bundle, slot)
    if spec is not None:
        spec.defines = list(spec.defines) + [slot_graphs(spec.specialize)]
    return spec


def _spec_of(bundle: str, slot: dict) -> Spec | None:
    if bundle.endswith('_frame'):
        return frame_spec(bundle, slot)
    if bundle.startswith('vs'):
        spec = vertex_spec(slot)
        if spec is not None and bundle.endswith('_forward'):
            spec.defines += engine_texture_defines(slot)
        return spec
    table = {'_prepass': PREPASS_TRANSLATORS, '_forward': FORWARD_TRANSLATORS}.get(bundle[bundle.index('_'):],
                                                                                 TRANSLATORS)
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
    if bundle.endswith('_forward'):
        defines += engine_texture_defines(slot)
    return Spec(entry, specialize, defines)


# ---- forward translators (D4_VFX_PLAN.md in Flakes) ------------------------------------
# The pixel programs of shaders off the G-buffer layer, keyed by shader as the G-buffer's
# are. Their vertex programs are the vertex translators'.

FORWARD_TRANSLATORS: dict = {}


def forward_translator(*shaders):
    def wrap(fn):
        for s in shaders:
            assert s not in FORWARD_TRANSLATORS, s
            FORWARD_TRANSLATORS[s] = fn
        return fn
    return wrap


#: The engine's textures a forward program reads beside its material's, by slot id: the
#: scene's depth (39), the sun's cascades (142, 143, 238, 239), the fog (134, 225-227) and
#: the local lights' grid (66-76, 153, 249) [inferred]. They take the frame's names
#: (types/frame_textures.slang, `pass<id>`).
ENGINE_TEXTURES = frozenset({39, 66, 67, 69, 70, 71, 72, 73, 74, 75, 76, 134, 142, 143, 153, 225, 226, 227, 238,
                             239, 249})


def engine_texture_defines(slot: dict) -> list:
    return ['D4_T_pass%d=t%d' % (sid, k) for k, sid in enumerate(slot['retail'][0]['textures'])
            if sid in ENGINE_TEXTURES]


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


# The textures the vertex animations read in the vertex program (graphs/vertex/actor/motion.slang).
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
# The scene pieces that animate their vertices (graphs/vertex/env/layered_uvs.slang).
for (_graph, _anim), _shaders in {
    ('Layered2WobbleUvs', 'VertexWobble'): ('scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble',),
    ('Layered2AlbedoOnlyWobbleUvs', 'VertexWobble'): (
        'scene_def_gbuff_layered_2_directional_blend_albedoOnly_vertAnim_wobble',),
    ('UvSetsRaw', 'VertexLinearBloat'): ('scene_def_gbuff_layered_directional_blend_edgeTranslucency_linearBloat',),
}.items():
    vertex_translator(*_shaders)((lambda g, a: lambda slot: ('instanced_anim_vs_main', [g, normal_frame(slot), a]))(
        _graph, _anim))

# ---- P23 env_basic vertex (fork A) ---------------------------------------------------
# The basic-template variants' routings (graphs/vertex/env/uvs.slang); a count is the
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
# The VFX ubers' vertex halves (graphs/vertex/vfx/uvs.slang): the rigid actors on the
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
# The wind noise (graphs/vertex/wind_noise.slang) and the unskinned root's poses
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
# The environment's animations and their routings (graphs/vertex/env/motion.slang).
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
# The BelialFade scene pieces' vertex half (graphs/env/belial_fade.slang).
for _graph, _shaders in {
    'Layered2SoftBlendUvs': ('scene_def_gbuff_layered_2_directional_blend_BelialFade',),
    'UvSetsRaw': ('scene_def_gbuff_layered_2_mask_blend_BelialFade',),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: (
        'instanced_anim_vs_main', [g, normal_frame(slot), 'VertexBelialCollapse']))(_graph))
# The layered blends' own vertex halves (graphs/vertex/env/layered_effect_uvs.slang).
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
    layout = 'EnvHairLerpedSetsLayout' if slot['retail'][0]['shader'].endswith('_CNR_lerp') else 'EnvHairOneSetLayout'
    test = 'AlphaTestGreaterEqual' if reads(slot, 'cb1', 71) else 'AlphaTestOff'
    return 'env_hair_ps_main', ['EnvHairIgc<%s>' % layout, test, _hair_facing(slot)]


@translator('scene_def_gbuff_basic_vertAnim_wobble', 'prop_def_gbuff_basic_vertanim_breathing',
            'prop_def_gbuff_basic_vertAnim_wobble', 'scene_def_gbuff_basic_vertanim_rotate_z',
            'scene_goldenimage_def_gbuff_basic', 'scene_def_gbuff_basic_tilingScaleBB',
            'scene_def_gbuff_basic_vertanim_rotate_z_alphatest_doublesided')
def _env_scene_no_hsv(slot):
    # Two UV sets end the interpolants, after any the vertex animation adds.
    shader = slot['retail'][0]['shader']
    sets = 'PropLayoutTiledBB' if shader.endswith('_tilingScaleBB') else 'PropLayoutAt%d' % (last_texcoord(slot) - 1)
    if shader.endswith('_alphatest_doublesided'):
        return 'env_layered_translucent_ps_main', ['EnvSceneNoHsvTranslucent<%s>' % sets, alpha_test(slot), facing(slot)]
    return 'env_basic_ps_main', ['EnvSceneNoHsv<%s>' % sets, alpha_test(slot), facing(slot)]


@translator('prop_def_gbuff_basic_vertanim_banner_alphatest', 'prop_def_gbuff_basic_vertanim_banner_alphatest_doublesided')
def _env_prop_banner(slot):
    return 'env_layered_translucent_ps_main', ['EnvPropBanner', alpha_test(slot), facing(slot)]


# The eye's iris ramp (graphs/env/character/eye.slang).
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
    return 'env_basic_ps_main', ['EnvPropDyedFlashTwice<PropLayoutAt%d>' % (last_texcoord(slot) - 2), alpha_test(slot),
                                 facing(slot)]


@translator('prop_def_gbuff_basic_darken', 'prop_def_gbuff_basic_blendshape')
def _env_prop_darken(slot):
    graph = 'EnvPropDarken' if slot['retail'][0]['shader'].endswith('_darken') else 'EnvPropDyedFlash'
    return 'env_basic_ps_main', ['%s<PropLayoutAt%d>' % (graph, last_texcoord(slot) - 2), alpha_test(slot), facing(slot)]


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
    graph = 'EnvHatredDissolveWorld<%s>' % ('HatredFlow, HatredWorldAt12' if flow else 'HatredPlain, HatredWorldAt11')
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
    return 'env_view_ps_main', ['EnvSceneMultipivot<PropLayoutAt9>', alpha_test(slot), facing(slot)]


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
    layout = 'VtexProp' if slot['retail'][0]['shader'].startswith('prop_') else 'VtexScene'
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
    sets = 'PropLayoutCoinStill' if slot['retail'][0]['shader'].endswith('_noAnim') else 'PropLayoutCoinAnimated'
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
# The env_basic shaders' vertex halves (graphs/vertex/env/effect_uvs.slang). A routing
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
    """A scene piece whose step runs again on last frame's clock (graphs/vertex/env/prop_motion.slang)."""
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
# BelialFade's collapse (graphs/env/belial_fade.slang); the emissive's program has none.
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
# The P30 actor families' vertex halves (graphs/vertex/actor/effect_uvs.slang and
# graphs/vertex/actor/creature_motion.slang). ActorUvs as it stands:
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
# A new animation (graphs/vertex/actor/creature_motion.slang).
vertex_translator('hero_opaque_twoEmissive_vertanim_pivotMove_Breathe')(
    lambda slot: ('object_anim_vs_main', [_actor_uvs(slot), 'VertexPivotMoveBreathe']))


# ---- P31 vertex (fork B) ----
# P31's layered blends and trees (graphs/vertex/env/layered_box_uvs.slang where the list
# cannot route them).
vertex_translator('scene_def_gbuff_layered_directional_blend_fuzzy_masking_boundingBox')(
    lambda slot: ('instanced_vs_main', [_env_list('BoxI u0 - u1 -'), normal_frame(slot)]))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_fuzzy')(
    lambda slot: ('instanced_vs_main', [_env_list('u0 - u1 - 0 [0] 1 2 [1] -'), normal_frame(slot)]))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_physicalTranslucency_flutter')(
    lambda slot: _instanced_anim(slot, _env_list('u0 - I16 0 1 2 [2] 3 4 [3] -'), 'VertexBannerAt<1>'))
vertex_translator('scene_def_gbuff_2layer_flowmap_blend_vertAnim_hatred')(
    lambda slot: _instanced_anim(slot, 'Layered2HatredUvs<false>', 'VertexHatredNoise'))
vertex_translator('prop_def_gbuff_2layer_flowmap_blend_vertAnim_hatred')(
    lambda slot: ('object_anim_vs_main', [_env_list('u0 - | 0 [0] 1 2 [1] -'), 'VertexPropHatredNoise']))
vertex_translator('scene_def_global_layered_directional_worldZEmissive_masking_boundingBox')(
    _instanced('Layered1WorldZBoxUvs'))
vertex_translator('prop_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic_dissolve')(
    lambda slot: _vat(slot, _env_list('P BoxO u0 - u1 - u2 - u3 - 0 1 [1] 2 3 [2]'), 'VatRigid<%s, VatNoSettle>'))
vertex_translator('speed_tree_8_opaque_pbr_layered')(lambda slot: ('speedtree_vs_main', [_tree_uvs(slot), 'Tree8Wind']))
# P31's actor effects (graphs/vertex/vfx/routed_uvs.slang where the pairs list cannot route them).
vertex_translator('vfx_houdiniVAT_gBuffer_gradient_lit')(
    lambda slot: ('object_pose_vs_main', ['VfxHoudiniVatUvs', 'VfxSimulationPose']))
vertex_translator('vfx_actor_unique_rogueArrow')(
    lambda slot: ('instanced_vs_main', ['VfxActorListUvs<VfxActorInstance, VfxFresnelEmissive, %d, %d, %d>'
                                        % _wind_pairs('0 1 2 3 4 5 6'), normal_frame(slot)]))
vertex_translator('vfx_actor_gbuffer_sphereMap_lit_pbr')(
    lambda slot: ('instanced_vs_main', ['VfxActorListUvs<VfxActorInstance, VfxFresnelNone, %d, %d, %d>'
                                        % _wind_pairs('0 1 2 3 4 5'), normal_frame(slot)]))
vertex_translator('vfx_actor_unique_gBuffer_layeredDissolve_lit_pbr', 'vfx_actor_unique_townPortal_scrollOfTownPortal')(
    lambda slot: ('object_vs_main', ['VfxActorRoutedUvs<VfxActorSkinnedSpace, VfxFresnelEmissive, %s, 14>'
                                     % _env_list('P | 0 [1] 2 3 4 5 6 7 1 -')]))

#: `_colorGradient_pbrTex_vertexAnim` by permutation, as _VFX_ACTOR_WIND: the wind noise's
#: transforms and the pairs as the program packs them.
_VFX_GRADIENT_WIND = {
    0: ((4, 3, 9), '0 1 2 3 [3] 4 5 [4] 6 7 8 9 [8] [9] 10'),
    6: ((4, 3, 10), '0 1 2 3 4 [3] 5 [4] 6 7 8 9 10 [9] [10] 11'),
    9: ((3, 2, 6), '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 9 10 11 12'),
}


@vertex_translator('vfx_actor_gBuffer_uber_lit_pbr_colorGradient_pbrTex_vertexAnim')
def _vfx_gradient_wind(slot):
    transforms, pairs = _VFX_GRADIENT_WIND[slot['retail'][0]['perm']]
    anim = _wind_anim(slot, transforms, False)
    assert 'WindNoiseSkinned' in anim, slot
    graph = 'VfxActorListUvs<VfxActorMovedSpace<VfxActorSkinnedSpace, %s>, VfxFresnelColorEmissiveAlpha, %d, %d, %d>' % (
        anim, *_wind_pairs(pairs))
    return 'object_anim_vs_main', [graph, anim]


# ---- P31 env_basic vertex (fork E) ----
# P31's env_basic shaders' vertex halves: fork E's P30 list where it routes them,
# else graphs of their own (graphs/vertex/env/effect_uvs.slang, graphs/vertex/env/prop_motion.slang).
_ENV_BASIC_VS_P31 = {
    ('prop_def_gbuff_goldtest_multimat', 'prop_def_gbuff_multimat'): '0 1 2 -',
    ('scene_def_gbuff_emissive_pulsing_layered_2_mask_blend',): 'u0 - I16',
    ('igc_actor_gbuff_lit_pbr_2sided_Subsurface',): 'u0 - u1 - 0 1 2 3 4 5 6 -',
    ('scene_def_gbuff_multimat_emissive_translucent', 'prop_def_gbuff_multimat_emissive_translucent'): 'P 0 1 2 3',
    ('scene_absoluteBasic', 'scene_def_gbuff_triplanar'): '',
    ('scene_opaque_emissive_mult_pbr',): '0 1 2 3 4 5 6 7',
    ('scene_def_gbuff_emissive_nomult',): 'P 0 1 2 3 4 5 6 -',
    ('prop_def_gbuff_glass_scroll_emissive', 'scene_def_gbuff_emissive_translucent_candles',
     'scene_def_gbuff_glass_scroll_emissive'): 'P 0 1 2 [2] [1] 3 4 5 6 -',
    ('igc_actor_gbuff_lit_pbr_2sided_Subsurface_Alpha', 'igc_prop_gbuff_lit_pbr_detail'): 'u0 - u1 - 0 1 2 3 4 5 6 7',
    ('prop_def_gbuff_gem_vertAnim_vat_rigid_body_dynamic_noAnim',): '0 1',
    ('igc_character_gbuff_lit_pbr_erode',): 'u0 - 0 1 2 3 4 5 6 7 8 9 10 11',
    ('goatman_corrupted',): '0 1 2 3 4 5 6 7',
}
_ENV_BASIC_VS_COLOR_P31 = {
    ('scene_def_gbuff_emissive_mult',): 'P 0 1 2 -',
    ('scene_def_gbuff_basic_to_emissive_mult_mask', 'scene_def_gbuff_basic_to_emissive_mult_mask_alphatest'):
        'P 0 [1] [0] 2 3 4',
}
for _lead, _table in (('RawNone', _ENV_BASIC_VS_P31), ('RawLinearColor', _ENV_BASIC_VS_COLOR_P31)):
    for _shaders, _routing in _table.items():
        vertex_translator(*_shaders)((lambda g: lambda slot: (
            ('object_vs_main', [g]) if _skinned(slot) else ('instanced_vs_main', [g, normal_frame(slot)])))(
            _env_list(_routing, _lead)))
vertex_translator('prop_chest_resplendent')(lambda slot: ('object_vs_main', [_env_list('0 1 2 3', first=8)]))
# Unskinned, at rest.
vertex_translator('IGC_emission_timeOfDay')(
    lambda slot: ('object_pose_vs_main', [_env_list('0 1'), 'ObjectRestPose<NoVertexAnim>']))
# The rigid-body VATs: the emissive and blenddir read no last pose; the lilith arena adds heights.
vertex_translator('prop_def_gbuff_basic_emissive_vertAnim_vat_rigid_body_dynamic',
                  'prop_def_gbuff_blenddir_vertAnim_vat_rigid_body_dynamic')(
    lambda slot: _vat(slot, 'VatBasicUvs', 'VatNoLast<VatRigid<%s, VatNoSettle>>'))
vertex_translator('prop_def_gbuff_gem_vertAnim_vat_rigid_body_dynamic')(
    lambda slot: _vat(slot, _env_list('u1 - u2 - u3 - 0 1'), 'VatRigid<%s, VatNoSettle>'))
vertex_translator('prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_lilith_arena')(
    lambda slot: _vat(slot, 'LilithArenaUvs<%s>' % _env_list('P u1 - u2 - u3 - 0 [1] [0] 2 3 -', 'RawLinearColor'),
                      'VatRigid<%s, VatNoSettle>'))
# The blue-noise prop banner: no wind.
vertex_translator('prop_def_gbuff_basic_bluenoise_vertanim_banner_doublesided_alphatest')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 [1] [0] 2 3 -', first=8), 'VertexPropBannerAt<0>']))
# Breathing and the pulse with more sets; the flicker's seed.
vertex_translator('prop_def_gbuff_basic_emissive_pulsing_vertanim_breathing')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 [1] [0] 2 3 - SeedO'), 'VertexPropBreathing']))
vertex_translator('scene_def_gbuff_basic_emissive_vertanim_breathing')(
    lambda slot: _instanced_anim(slot, _env_list('0 [1] [0] 2 3 - SeedI'), 'VertexBreathing'))
vertex_translator('prop_def_gbuff_basic_vertanim_pulse')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 [1] [0] 2 3 -'), 'VertexPulse']))
# The dissolves' position and box (PropDissolveUvs's), then their sets.
vertex_translator('prop_def_gbuff_basic_emissive_flicker_dissolve')(
    lambda slot: ('object_vs_main', [_env_list('P BoxO 0 [1] [0] 2 3 4 SeedO')]))
vertex_translator('prop_def_gbuff_physicalTranslucency_dissolve')(
    lambda slot: ('object_vs_main', [_env_list('P BoxO 0 1 [2] [1] 3 4 5 -')]))
# The banners: the props' flow on a scene piece, swelling once a loop; the scene flutter on props.
vertex_translator('scene_def_gbuff_basic_fuzzy_vertanim_banner')(
    lambda slot: _instanced_anim(slot, _env_list('I16 0 [1] [0] 2'), 'VertexFuzzyBanner'))
vertex_translator('prop_def_gbuff_blenddir_vertanim_banner_alphatest_doubleSided')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 1 [2] [0] 3 4', first=8), 'VertexPropFlutter<1>']))
vertex_translator('prop_def_gbuff_emissive_pulsing_vertanim_banner_alphatest_doublesided')(
    lambda slot: ('object_anim_vs_main', [_env_list('u0 - | 0 1 2 -'), 'VertexPropBanner']))
vertex_translator('scene_def_gbuff_basic_vertAnim_worldpivotswing')(
    lambda slot: _instanced_anim(slot, 'PivotSwingListUvs<%s>' % _env_list('I16 0 [1] [0] 2'), 'VertexWorldPivotSwing'))
# The hatred's magnet; its permutation 8 alone (64: the vertex animation).
vertex_translator('scene_def_gbuff_hatred')(
    lambda slot: _instanced_anim(slot, 'HatredFlickerUvs<%s>' % _env_list('u0 - I16 0 -'), 'VertexHatredMagnet')
    if slot['retail'][0]['perm'] == 8 else None)
vertex_translator('prop_def_gbuff_gem_chargeable')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 1'), 'VertexGemCharge']))
vertex_translator('scene_def_gbuff_triplanar_noAlbedo_dirShrink')(
    lambda slot: _instanced_anim(slot, 'TriplanarTangentUvs<%s, %s>' % (_env_list(''), normal_frame(slot)), 'VertexDirShrink'))
vertex_translator('IGC_genericMote')(
    lambda slot: ('object_pose_vs_main', ['FlippedNormalUvs<%s>' % _env_list('0 -', first=8), 'ObjectRestPose<VertexMote>']))
# prop_def_gbuff_multimat_va_sub's pose (min and scale scalars) with more sets.
vertex_translator('prop_def_gbuff_va_sub')(
    lambda slot: ('object_pose_vs_main', [_env_list('0 1 2 [2] [1] 3 4 5'), 'SubObjectUnitPose']))
# Fork F's wind noise, as _WIND_NOISE reads it.
_WIND_NOISE['prop_def_gbuff_basic_vertanim_noise_dissolve'] = (
    'WindNoisePositionRaw', 9, (2, 1, 3), True, '0 1 [1] 2 [2] 3 4 [3]')
vertex_translator('prop_def_gbuff_basic_vertanim_noise_dissolve')(_wind_noise)
vertex_translator('vfx_actor_unique_gBuffer_vertexOffset_growth_hellPortal')(
    lambda slot: ('object_pose_vs_main', ['VfxDissolveUvs<%s>' % _env_list('P u0 - - - N 0 1 2 3'),
                                          'ObjectRestPose<VertexGrowthPivot>']))
vertex_translator('IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3')(
    lambda slot: ('object_pose_vs_main', ['VatLookupColorUvs<%s>' % _env_list('u0 -'), 'VatLookupPose']))
_WIND_NOISE['Hair_pbr_rnd'] = ('WindNoiseUv0Raw', 8, (4, 2, 5), False, '0 1 2 3 [2] 4 [4] 5 [5]')
vertex_translator('Hair_pbr_rnd')(_wind_noise)
vertex_translator('igc_character_gbuff_lit_pbr_vat')(
    lambda slot: _vat(slot, _env_list('u0 - u1 - 0 1 2 3 4 5 6 7 8 9 10 11'), 'VatSoftBody<%s>'))


# ---- P31 actor vertex (fork F) ----
# P31's actor families' vertex halves: ActorUvs and the env list where they route them, else
# graphs/vertex/actor/effect_uvs.slang and graphs/vertex/actor/creature_motion.slang.
vertex_translator(
    'hero_opaque_alphatest_cloth_bloodFlow', 'hero_opaque_cloth_bloodFlow', 'hero_opaque_flowGem', 'npc_opaque_cloth',
    'igc_SLY_fxRnD_monster_opaque_subsurface_pbr', 'mount_opaque_alphatest_emissiveFlow', 'mount_opaque_emissiveFlow',
    'boss_butcher_opaque_alphatest', 'IGC_hero_opaque_subsurface_pbr_bloodLerp', 'IGC_opaque_subsurface_pbr_doubleSided',
)(lambda slot: ('object_vs_main', [_actor_uvs(slot)]))
for _shaders, (_routing, _lead, _first) in {
    ('item_opaque_alphatest_emissiveFlow', 'item_opaque_emissiveFlow'): ('P u0 - 0 1 2 3 4 5 6 7 8 9 10 11', 'RawNone', 7),
    ('item_opaque_alphatest_waterFlow', 'item_opaque_waterFlow'): ('P u0 - 0 1 2 3 [2] 4 5 6 7 8 9 10 11 -', 'RawNone', 7),
    ('boss_seahagDeathSkin_opaque_skin_dissolveWipe',):
        ('[0] 1 2 3 4 5 6 [7] 8 [8] 9 10 11 12 13 -', 'ActorRawNormalAt<11>', 12),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: ('object_vs_main', [g]))(_env_list(_routing, _lead, _first)))
# The eye's twitch (its mask through transform 7) after the sets; a fresnel or the celestial's
# origin after them; the liquid's fill height.
for _shaders, _graph in {
    ('item_opaque_alphatest_twitch', 'item_opaque_twitch'): 'ActorTwitchUvs<%s, 7, 13>' % _env_list('P u0 - 0 1 2 3 4 5 6 7'),
    ('mount_opaque_alphatest_twitch', 'mount_opaque_twitch'): 'ActorTwitchUvs<ActorUvs<10, 8>, 7, 15>',
    ('monster_opaque_alphatest_emissiveUV1', 'monster_opaque_emissiveUV1'): 'ActorFresnelUvs<%s, ActorFresnelMaskEmissive, 17>'
        % _env_list('P u0 - - - N 0 1 2 3 4 [4] 5 6 7 [6] 8 -'),
    ('mount_opaque_vfxLayer_ditherBlur',): 'ActorFresnelUvs<ActorUvs<11, 14>, ActorFresnelPlain, 19>',
    ('mount_opaque_pbr_celetial_ditherBlur',): 'CelestialOriginUvs<ActorUvs<10, 14>>',
    ('prop_def_gbuff_LiquidFill',): 'LiquidFillUvs',
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: ('object_vs_main', [g]))(_graph))


def _set_list(routing: str, lead: str, first: int = 8) -> str:
    """ActorSetList: halves from TEXCOORD `first`, `k` transform k on uv0, `[k]` on uv1, `{k}` on uv2, `-` zeros."""
    halves = [0 if t == '-' else 1 + 3 * int(t.strip('[]{}')) + {'[': 1, '{': 2}.get(t[0], 0) for t in routing.split()]
    assert len(halves) % 2 == 0 and len(halves) <= 25 and max(halves) < 64, routing
    codes = [sum(c << (6 * j) for j, c in enumerate(halves[at:at + 5])) for at in range(0, 25, 5)]
    return 'ActorSetList<%s, %d, %d, %s>' % (lead, first, len(halves), ', '.join(map(str, codes)))


# The wind noise on more actors: the vampire's dissolve; the wandering death's along the normal
# alone, on three UV sets, then the pulse; the hollow's, then the noise directional.
vertex_translator('boss_vampire_vertAnim_dissolve')(lambda slot: ('object_anim_vs_main', [
    _env_list('[0] 1 2 3 4 [3] 5 [5] 6 [6] 7 [7] 8 [8] 9 10 [10] 0 11 -', 'ActorRawNormalAt<10>', 11),
    _wind_anim(slot, (5, 3, 8), False)]))
for _shaders, (_routing, _lead, _anim) in {
    ('worldboss_wanderingDeath',): ('0 1 2 3 4 [3] [4] {3} {4} 5 6 [6] 7 8 [7] [8] {8} 9 10 11 [11] 12',
                                    'ActorRawPosition<0>', 'VertexWindNoiseNormal<4, 3, 8>'),
    ('worldboss_wanderingDeath_rockifyed',): ('0 1 [0] [1] {0} {1} 2 3 [3] 4 5 [4] [5] {5} 6 7 8 9 [9] -',
                                              'ActorRawPosition<18>', 'VertexWindNoiseNormal<1, 0, 5>'),
}.items():
    vertex_translator(*_shaders)((lambda g, a: lambda slot: ('object_anim_vs_main', [g, 'VertexAnimThen<%s, VertexPulse>' % a]))(
        _set_list(_routing, _lead), _anim))
vertex_translator('hollow_monster_opaque_pbr_vertAnim_noise_directional')(lambda slot: ('object_anim_vs_main', [
    _env_list('0 1 2 3 4 [2] [4] 5 6 7 8 9 [9] 10 11 12 13 14', 'ActorRawNormalAt<11>', 12),
    'VertexAnimThen<%s, VertexNoiseDirectionalOn<4, 2, 1>>' % _wind_anim(slot, (4, 2, 9), True)]))
# Unskinned, swelling by a noise (texture 105).
vertex_translator('HollowSwarmerSeed_sdr')(lambda slot: ('object_pose_vs_main', ['SwarmerSeedUvs', 'SwarmerSeedPose']))
# The hollow's tendrils, built from texture 240's seeds (graphs/vertex/vfx/tendrils.slang).
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (240,) if i not in TEXTURE_ROLES})
vertex_translator('vfx_actor_hollow_tendrils_multiRibbons')(
    lambda slot: ('object_pose_vs_main', ['VfxTendrilUvs', 'VfxTendrilPose']))


# ---- P32 vertex (fork B) ----
# P32's layered blends and the opaque tree's other permutation (graphs/vertex/env/layered_gradient_uvs.slang
# where the list cannot route them).
vertex_translator('scene_def_gbuff_layered_2_directional_blend_detailNormal_alphatest')(
    lambda slot: ('instanced_vs_main', [_env_list('u0 - 0 1 2 [1] 3 [3]'), normal_frame(slot)]))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_detailNormal')(
    lambda slot: ('instanced_vs_main', [_env_list('u0 - 0 1 [1] 2 [2] -'), normal_frame(slot)]))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_skittering')(
    lambda slot: _instanced_anim(slot, 'Layered2HatredUvs<false>', 'VertexHatredNoise'))
vertex_translator('scene_def_gbuff_layered_2_mask_blend_vertAnim')(
    lambda slot: _instanced_anim(slot, 'Layered1VertAnimUvs<true>', 'VertexBannerAt<0>'))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble_distanceRender_distortion')(
    lambda slot: ('object_anim_vs_main', [_env_list('u0 - - - 0 [0] 1 2 [1] 3'), 'VertexWobbleSeeded<ColorSwingObject>']))
vertex_translator('scene_def_gbuff_layered_2_directional_blend_shadow')(
    lambda slot: ('object_pose_vs_main', [_env_list('P u0 - 0 [0] 1 2 [1] -'), 'ObjectRestPose<NoVertexAnim>']))
vertex_translator('prop_def_gbuff_layered_2_directional_blend_shadow')(
    lambda slot: ('object_pose_vs_main', ['PropShadowStartUvs<%s>' % _env_list('P u0 - 0 [0] 1 2 [1] -', 'RawLinearColor'),
                                          'ObjectRestPose<NoVertexAnim>']))
vertex_translator('prop_def_gsoft_layered_2_WorldZGradient')(lambda slot: ('object_vs_main', ['Layered2PropWorldZGradientUvs']))
# The opaque tree's permutation 2 writes TEXCOORD8 alone: the position, then uv0's transform.
_tree_8_vs = VERTEX_TRANSLATORS.pop('scene_def_gbuff_tree_8_opaque_pbr')
vertex_translator('scene_def_gbuff_tree_8_opaque_pbr')(
    lambda slot: _tree_8_vs(slot) or ('instanced_vs_main', [_env_list('P 0 -'), normal_frame(slot)]))


# ---- P32 VFX vertex (fork D) ----
# The last `vfx_actor_gbuffer` families' vertex halves (graphs/vertex/vfx/list_uvs.slang where
# graphs/vertex/vfx/uvs.slang's cannot route them).
vertex_translator('vfx_actor_gBuffer_uber_lit_pbr_heightmask_skinEnabled')(lambda slot: (
    'object_vs_main', ['VfxActorIndexedUvs<VfxActorSkinnedSpace, VfxFresnelColorEmissiveAlpha, 8, 5, 0>']))
vertex_translator('vfx_actor_gbuffer_simple_lit_pbr_pbrTex_skinEnabled')(lambda slot: (
    'object_vs_main', ['VfxActorIndexedUvs<VfxActorSkinnedSpace, VfxFresnelEmissive, 8, 8, 0>']))
vertex_translator('vfx_actor_gbuffer_unique_lit_pbr_dissolveByTexture')(lambda slot: (
    'instanced_vs_main', ['VfxActorListUvs<VfxActorInstance, VfxFresnelAlphaEmissive, %d, %d, %d>' %
                          _wind_pairs('0 [0] 1'), normal_frame(slot)]))
vertex_translator('vfx_actor_gbuffer_uber_lit_pbr_dissolveNormal_Lip')(lambda slot: (
    'object_vs_main', ['VfxActorUv0ListUvs<VfxActorSkinnedSpace, VfxFresnelAlphaEmissive, %d, %d, %d>' %
                       _wind_pairs('0 1 2 3 4 5 6 7 8 9 [8] 10')]))
vertex_translator('vfx_actor_unique_batPlume')(lambda slot: (
    'object_anim_vs_main', ['VfxActorUv0ListUvs<VfxActorSkinnedSpace, VfxFresnelNone, %d, %d, %d>' %
                            _wind_pairs('0 1 2 3 4 5 [5] 6'), 'VfxBatPlumePulse']))


def _trail_uvs(pairs: str) -> str:
    """VfxTrailUvs of a pair list as _VFX_ROPE_VS_PAIRS spells it."""
    codes = [int(c.rstrip('p')) * 2 + c.endswith('p') for c in pairs.split()]
    assert len(codes) <= 14, pairs
    packed = [sum(c << (4 * j) for j, c in enumerate(codes[at:at + 7])) for at in (0, 7)]
    return 'VfxTrailUvs<%d, %d, %d>' % (len(codes), *packed)


vertex_translator('vfx_hatred_trail')(lambda slot: ('vfx_rope_vs_main', [_trail_uvs('0p 1 1p 2 2p 3 3p 4 5 4p 0')]))
vertex_translator('vfx_actor_unique_dreg_caster_tick_vertexAnimated')(lambda slot: (
    'object_anim_vs_main', ['VfxActorUv01ListUvs<VfxActorMovedSpace<VfxActorSkinnedSpace, VfxDregTickWalk>, '
                            'VfxFresnelEmissive, %d, %d, %d>' % _wind_pairs('0 1 2 3 4 5'), 'VfxDregTickWalk']))
vertex_translator('vfx_ferro_fluid_puddle')(lambda slot: (
    'instanced_anim_vs_main', ['VfxFerroFlatUvs<%d, %d, %d>' % _wind_pairs('0 1 2 3 [2] 4 5'), normal_frame(slot),
                               'VfxFerroFlatSpikes']))


# ---- P32 env_basic vertex (fork E1) ----
# P32's env_basic shaders' vertex halves: fork E's list where it routes them, else
# graphs of their own (graphs/vertex/env/effect_uvs.slang, graphs/vertex/env/prop_motion.slang).
_ENV_BASIC_VS_P32 = {
    ('scene_def_gbuff_snow',): 'u0 - 0 1 2 [2] [1] 3 4 5',
    ('prop_def_gbuff_basic_chargeable', 'prop_def_gbuff_basic_scroll_emissive'): 'P 0 [1] [0] 2 3 -',
    ('igc_donan_hair_pbr',): 'u0 - 0 1 2 3 4 [5] 6 [6]',
    ('_auto_test', 'scene_def_gbuff_emitAmbient_grad', 'npc_fakeshadow_vertexalpha_dither_skin'): 'u0 -',
    ('igc_BLD1140_blood_tears_fx_character_gbuff_lit_pbr',): 'u0 - 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 -',
    ('IGC_NBB_1130_FX_neyrelle_igc_character_gbuff_lit_pbr',): 'P u0 - 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 -',
    ('scene_debug_emissive',): '0 [1] [0] 2 3 -',
    ('igc_nfn_2080_gbuff_lit_pbr', 'igc_nfn_tears_static_gbuff_lit_pbr'): 'u0 - 0 1 2 3 4 5 6 7 8 9 10 11 12 13',
    ('actor_opaque_pbr_erode',): '0 1 2 3 4 5 6 -',
    ('procgen_apparitions_monster_opaque_pbr',): 'P u0 - u1 - 0 1 2 3 4 -',
    ('IGC_LSC_1070_daggerformation_opaque_subsurface_pbr',): 'P BoxO u0 - u1 - 0 1 2 3 4 5 6 7',
    ('scene_def_gbuff_parallax',): '0 1 2 [2] [1] 3 4 5',
    ('IGC_NBB_1130_FX_neyrelle_IGC_opaque_subsurface_pbr',): 'P u0 - 0 1 2 3 4 5 6 7 8 9 10 -',
    ('prop_def_gbuff_layered_2_directional_blend_vtex',): 'u0 - 0 [0]',
    ('IGC_NFN_2080_tears_opaque_subsurface_pbr',): 'u0 - 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15',
    ('IGC_BLB_1220_FX_igc_actor_gbuff_lit_pbr_2sided_neyrelle',): 'u0 - 0 1 2 3 4 -',
}
_ENV_BASIC_VS_COLOR_P32 = {
    ('prop_def_gbuff_basic_to_emissive_mult_mask',): 'P 0 [1] [0] 2 3 4',
    ('prop_def_gbuff_basic_vtexMask',): 'u0 - 0 [1] [0] 2 3 -',
    ('prop_def_gbuff_emissive_mult_mask_tornado',): 'P 0 1 2 3 4 -',
    ('prop_def_gbuff_emissive_mult_mask_tornado_dissolve',): 'P 0 1 2 3 4 5',
}
for _lead, _table in (('RawNone', _ENV_BASIC_VS_P32), ('RawLinearColor', _ENV_BASIC_VS_COLOR_P32)):
    for _shaders, _routing in _table.items():
        vertex_translator(*_shaders)((lambda g: lambda slot: (
            ('object_vs_main', [g]) if _skinned(slot) else ('instanced_vs_main', [g, normal_frame(slot)])))(
            _env_list(_routing, _lead)))
vertex_translator('IGC_LSC_lilith_shieldwingdissolve_opaque_subsurface_pbr')(
    lambda slot: ('object_vs_main', [_env_list('P BoxO u0 - 0 1 2 3 4 5 6 7 8 -')]))
# P30's and P31's animations on more shaders: the noise through transforms 3 and 2; the
# masked blue-noise banner; the fuzzy banner on a prop.
vertex_translator('prop_def_gbuff_basic_bluenoise_alphatest_doublesided_vertAnim_noise_directional')(
    lambda slot: ('object_anim_vs_main', [_env_list('P u0 - u1 - 0 [0] [1] 2 3 4 5 -'), 'VertexNoiseDirectionalAt<3, 2>']))
vertex_translator('scene_def_gbuff_basic_bluenoise_vertanim_banner_doubleSided_alphatest_masking_nearMask')(
    lambda slot: _instanced_anim(slot, 'BannerBlueNoiseUvs<%d>' % _transform_count(slot), 'VertexBanner'))
vertex_translator('prop_def_gbuff_basic_fuzzy_vertanim_banner')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 [1] [0] 2', first=8), 'VertexPropFuzzyBanner']))
vertex_translator('prop_def_gbuff_basic_masking_local_height')(
    lambda slot: ('object_vs_main', ['LocalHeightMaskUvs<%s>' % _env_list('0 [1] [0] 2')]))
vertex_translator('scene_def_gbuff_blenddir_uvscale')(_instanced('BlendDirUvScaleUvs'))
# One bone at full weight, on the unskinned root.
vertex_translator('scene_def_gbuff_basic_to_emissive_mult_mask_skinned')(
    lambda slot: ('object_pose_vs_main', [_env_list('0 1 [2] [0] 3 4 5 6'), 'RigidBonePose']))
# The normal turned to face the other way, as IGC_genericMote's.
vertex_translator('IGC_inarius_debug_pbr')(
    lambda slot: ('object_anim_vs_main', ['FlippedNormalUvs<%s>' % _env_list('u0 - N 0 [0] 1 [1]'), 'VertexInariusNoise']))
vertex_translator('procgen_firechain_opaque')(
    lambda slot: ('object_vs_main', ['CylinderAxisUvs<%s>' % _env_list('P BoxO 0 [1] [0] -')]))
# Its normal goes through view . world: the normal matrix only brings the magnet in.
vertex_translator('scene_def_gbuff_hatred_dissolve_world')(
    lambda slot: ('instanced_anim_vs_main', ['HatredWorldInstanceUvs<%s, 11>' % _env_list('BoxI I16 [0] 1 0 -'),
                                             'WorldViewFrame', 'VertexHatredDissolveInstanced']))
vertex_translator('scene_def_gbuff_basic_vertAnim_sway')(
    lambda slot: _instanced_anim(slot, _env_list('I16 0 1 2 [2] [1] 3 4 5'), 'VertexSway'))
vertex_translator('scene_def_global_vertanim_flutter_proximity_wellOfOblivion')(
    lambda slot: _instanced_anim(slot, _env_list('I16 0 [1] [0] 2 3 -'), 'VertexFlutterProximity'))
vertex_translator('prop_def_gbuff_heraldry')(
    lambda slot: ('object_vs_main', ['HeraldryUvs<%s>' % _env_list('0 1 2 3 4 5 6 7 8 9 10 11')]))
vertex_translator('igc_actor_gbuff_lit_pbr_2sided_Subsurface_vat')(
    lambda slot: _vat(slot, _env_list('u0 - u1 - 0 1 2 3 4 5 6 7'), 'VatSoftBody<%s>'))
vertex_translator('scene_def_gbuff_basic_vertanim_banner_forcesim_alphatest')(
    lambda slot: ('object_pose_vs_main', [_env_list('P - - 0 1 2 [2] [1] 3 4 5'), 'ObjectRestPose<VertexBannerForceSim>']))
vertex_translator('prop_def_gbuff_basic_vertexAnim_buoyancy')(
    lambda slot: ('object_anim_vs_main', [_env_list('0 [1] [0] 2'), 'VertexPropBuoyancy']))
vertex_translator('prop_def_gbuff_basic_vertanim_pulse_proximity')(
    lambda slot: ('object_anim_vs_main', ['PulseProximityUvs<%s>' % _env_list('0 [1] [0] 2 3 -'), 'VertexPulse']))
vertex_translator('scene_def_gsoft_parallaxocclusion_vertAnim_vat_rigid_body_dynamic')(
    lambda slot: _vat(slot, _env_list('u1 - u2 - u3 - 0 1 2 [1] [2] 3 4 5'), 'VatRigid<%s, VatNoSettle>'))
vertex_translator('IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided')(
    lambda slot: _vat(slot, 'VatSoftColorUvs<%s>' % _env_list('u1 - 0 1 2 [3] [2] 4 5 6 7 -'), 'VatSoftBody<%s>'))


# ---- P32 actor vertex (fork F1) ----
# P32's actor families' vertex halves: ActorUvs and the env list where they route them, else
# graphs/vertex/actor/effect_uvs.slang and graphs/vertex/actor/creature_motion.slang.
vertex_translator(
    'mount_opaque_pbr_cloth_fuzzy_dithered', 'mount_opaque_vfxLayer', 'monster_opaque_bandages',
    'igc_nec_skeleton_opaque_pbr', 'SLY_fxRnd_IGC_hero_opaque_pbr',
)(lambda slot: ('object_vs_main', [_actor_uvs(slot)]))
# The vertex colour (linear) on COLOR0 in place of the fade.
vertex_translator('procgen_monster_opaque', 'vfx_actor_unique_mephisto', 'IGC_doublesided_pbr_erode',
                  'monster_opaque_randomVariation')(
    lambda slot: ('object_vs_main', [_actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs')]))
# Past TEXCOORD19, or with uv0 alone, uv1 and the box, or zeros after.
for _shaders, (_routing, _lead, _first) in {
    ('IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle',): (' '.join(map(str, range(22))), 'ActorRawNormalAt<10>', 11),
    ('SLY_fxRnd_IGC_opaque_subsurface_pbr',): (' '.join(map(str, range(19))) + ' -', 'ActorRawNormalAt<10>', 11),
    ('IGC_BLB_1180_FX_igc_character_gbuff_lit_pbr_neyrelle_arm_closeup',):
        ('u0 - ' + ' '.join(map(str, range(21))) + ' -', 'RawNone', 7),
    ('item_opaque_pbr_unique_wings',): ('P u0 - u1 - ' + ' '.join(map(str, range(15))) + ' - - -', 'RawNone', 7),
    ('IGC_LSC3130_opaque_subsurface_pbr_doubleSided',): (' '.join(map(str, range(13))) + ' -', 'ActorBoxRaw<12>', 13),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: ('object_vs_main', [g]))(_env_list(_routing, _lead, _first)))
vertex_translator('worldboss_treasurebeast_portal')(
    lambda slot: ('object_vs_main', ['ActorPlaneSideUvs<%s, 14>' % _actor_uvs(slot)]))
# The pulse; its push carried at TEXCOORD19 too.
vertex_translator('item_opaque_pbr_bloodFlow')(lambda slot: ('object_anim_vs_main', [_anim_uvs(slot), 'VertexPulse']))
vertex_translator('hero_opaque_alphatest_colorNoise_emissive_vertanim_pulse', 'hero_opaque_colorNoise_emissive_vertanim_pulse')(
    lambda slot: ('object_anim_vs_main', ['PulseOffsetUvs<%s, 19>' % _actor_uvs(slot), 'VertexPulse']))
# The wind noise (fork F's) on more actors; the hair's masked by texture 109.
_WIND_NOISE.update({
    'boss_malignantTube_vertanim_opaque': ('WindNoiseActorRaw', 11, (4, 2, 9), True,
                                           '0 1 2 3 [2] 4 [4] 5 6 7 [6] 8 9 [8] [9] 10 11 12 [12] 13'),
    'boss_malignantTube_vertanim_opaque_alphatest': ('WindNoiseActorRaw', 11, (4, 2, 9), True,
                                                     '0 1 2 3 [2] 4 [4] 5 6 7 [6] 8 9 [8] [9] 10 11 12 [12] 13'),
    'mount_opaque_pbr_hollow': ('WindNoiseActorRaw', 11, (4, 2, 9), True,
                                '0 1 2 3 [2] 4 [4] 5 6 7 8 9 10 [9] 11 12 13 14 15 16 17 18'),
})
vertex_translator('boss_malignantTube_vertanim_opaque', 'boss_malignantTube_vertanim_opaque_alphatest',
                  'mount_opaque_pbr_hollow')(_wind_noise)
vertex_translator('hero_opaque_alphatest_cloth_vertAnim')(lambda slot: ('object_anim_vs_main', [
    _env_list('0 1 2 3 [2] 4 [4] 5 6 7 [7] 8 9 10 11 12', 'ActorRawNormalAt<11>', 12), _wind_anim(slot, (4, 2, 7), False)]))
vertex_translator('hero_hair_barbarianWrath')(lambda slot: ('object_anim_vs_main', [
    _env_list('0 1 2 3 4 5 [4] [5] [6] 7 8 [8] [9] -', 'ActorRawNormalAt<10>', 11), _wind_anim(slot, (5, 4, 8), False)]))
vertex_translator('mount_hair_vertanim')(lambda slot: ('object_anim_vs_main', [
    _env_list('0 1 2 [1] 3 [3] 4 5 6 7 8 [8] 9 10 11 12 13 -', 'ActorRawNormalAt<11>', 12),
    'VertexWindNoiseMask2<WindNoiseSkinned, 3, 1, 8>']))
# The brambles' turn about each branch's pivot (texture 98 and 97).
vertex_translator('brambles_monster_opaque_pbr')(lambda slot: ('object_anim_vs_main', [
    'BramblesUvs<%s, 14>' % _env_list('0 1 2 3 4 -', 'ActorRawNormalAt<10>', 11), 'VertexBrambles']))
vertex_translator('brambles_monster_opaque_pbr_layeredDissolve')(lambda slot: ('object_anim_vs_main', [
    'BramblesUvs<%s, 15>' % _env_list('0 [1] 2 3 4 5 6 1', 'ActorRawNormalAt<10>', 11), 'VertexBrambles']))
vertex_translator('IGC_opaque_subsurface_pbr_vat')(lambda slot: _vat(slot, _actor_uvs(slot), 'VatSoftBody<%s>'))
# The hatred monster's swipe and noise (the vertex colour on COLOR0 in place of the fade).
vertex_translator('hatred_monster_opaque_pbr')(lambda slot: ('object_anim_vs_main', [
    'HatredMonsterUvs<%s>' % _actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs'), 'VertexHatredMonster']))
# The malignant tube's throb, then the wind noise.
vertex_translator('malignant_tube_vertex_offset_opaque_pbr')(lambda slot: ('object_anim_vs_main', [
    'MalignantTubeUvs<%s>' % _env_list('0 1 [1] 2 [2] 3 4 5 [5] -', 'ActorRawNormalAt<10>', 11),
    'VertexAnimThen<VertexMalignantPulse, %s>' % _wind_anim(slot, (2, 1, 5), False)]))


# ---- P32 env_basic vertex (fork E2) ----
# The last env_basic shaders' vertex halves: fork E's list where it routes them, else
# graphs of their own (graphs/vertex/env/effect_uvs.slang, graphs/vertex/env/prop_motion.slang).
_ENV_BASIC_VS_E2 = {
    ('scene_def_gbuff_basic_bluenoise_alphatest_distort',): '0 1 [2] [1] 3 -',
    ('scene_def_gbuff_glass_simple',): '0 1 2 [2] [1] 3 4 5 6 - SeedI',
    ('scene_def_gbuff_emissive_mult_campfire',): 'P 0 1 2 3 4 5 6 7',
    ('OVERRIDE_invisibleWithShadows',): '',
    ('prop_def_gbuff_basic_chargeable_UV1AlphaGradient',): 'u1 - 0 [1] [0] 2 3 -',
    ('editor_portal_dither',): '0 -',
    ('actor_opaque_pbr_alphatest_dissolve', 'prop_opaque_emissive_mult_pbr'): '0 1 2 3 4 5 6 7',
    ('prop_def_gbuff_basic_masking_boundingBox',): 'BoxO 0 [1] [0] 2',
    ('actor_2sided_alphatest_pbr_dissolve_Andariel',): 'P 0 1 2 3 4 -',
    ('igc_character_gbuff_lit_pbr_erode_mask',): 'u0 - 0 1 2 3 4 5 6 7 8 9 10 11 12 -',
    ('scene_def_gbuff_basic_shadow',): 'P 0 [1] [0] 2',
    ('igc_snow_def_gbuff_basic_subsurface',): '0 1 2 3 4 5 6 7 8 9',
    ('SFD_blood_scalar_map_reveal',): '0 1',
    ('prop_def_gbuff_custom_iridescence',): 'P u0 - 0 1 [2] [0] 3 4',
    ('prop_def_gbuff_basic_emissive_pulsing_vertAnim_vat_soft_body_deformation_noAnim',): '| 0 1 2 3 4 5 6 7',
    ('EPL_1130_actor_gbuff_lit_pbr_2sided_Subsurface_vat',): 'u0 - 0 1 2 3 4 5 6 7',
    ('duriel_body_intro',): 'P 0 1 2 3 4 5',
    ('scene_def_gbuff_emissive_nomult_doublesided',): 'P I16 0 -',
    ('IGC_prop_def_gbuff_basic_doublesided_BLACtest',): '0 1 2 3 4 -',
    ('Character_Blockout',): 'u0 -',
    ('scene_def_gbuff_shiftingSands',): '0 1 2 [2] [1] 3 4 5 6 7',
}
_ENV_BASIC_VS_COLOR_E2 = {
    ('scene_def_gbuff_aniso_vertcolor',): 'u0 - 0 1 2 [2] [1] 3 4 5',
    ('igc_donan_hair_pbr_deathstage',): 'u0 - 0 1 2 3 4 [5] 6 [6]',
}
for _lead, _table in (('RawNone', _ENV_BASIC_VS_E2), ('RawLinearColor', _ENV_BASIC_VS_COLOR_E2)):
    for _shaders, _routing in _table.items():
        vertex_translator(*_shaders)((lambda g: lambda slot: (
            ('object_vs_main', [g]) if _skinned(slot) else ('instanced_vs_main', [g, normal_frame(slot)])))(
            _env_list(_routing, _lead)))
# Its permutation 2 alone (0 is another shader's program).
vertex_translator('vfx_scene_def_gbuff_basic')(
    lambda slot: ('instanced_vs_main', [_env_list('0 1 2 [2] [1] 3 4 5 6 7 8 -'), normal_frame(slot)])
    if any(r['shader'] == 'vfx_scene_def_gbuff_basic' and r['perm'] == 2 for r in slot['retail']) else None)
vertex_translator('prop_def_gbuff_basic_emissive_vertAnim_vat_soft_body_deformation')(
    lambda slot: _vat(slot, 'VatSoftUvs', 'VatSoftBody<%s>'))
vertex_translator('prop_def_gbuff_basic_emissive_plusing_vertAnim_vat_soft_body_deformation')(
    lambda slot: _vat(slot, _env_list('u1 - | 0 1 2 3 4 5 6 7'), 'VatSoftBody<%s>'))
vertex_translator('scene_def_gbuff_basic_vertanim_banner_alphatest_iridescence')(
    lambda slot: _instanced_anim(slot, _env_list('u0 - I16 0 1 2 3 [1] [3] 4 5 6 -'), 'VertexBanner'))
vertex_translator('scene_def_gbuff_basic_fuzzy_vertanim_banner_masking_nearMask')(
    lambda slot: _instanced_anim(slot, _env_list('I16 0 [1] [0] 2'), 'VertexFuzzyBanner'))
# The hatred's permutation 0: the same program as 8, without uv0 raw (the flicker at TEXCOORD9).
_hatred_vs = VERTEX_TRANSLATORS.pop('scene_def_gbuff_hatred')
vertex_translator('scene_def_gbuff_hatred')(
    lambda slot: _instanced_anim(slot, 'HatredFlickerAtUvs<%s, 9>' % _env_list('I16 0 -'), 'VertexHatredMagnet')
    if slot['retail'][0]['perm'] == 0 else _hatred_vs(slot))
# The baked simulations: offsets at uv1 (texture 45); fork F's simulation with its step.
vertex_translator('prop_def_gbuff_va_soft_doublesided')(
    lambda slot: ('object_pose_vs_main', [_env_list('0 1 2 [2] [1] 3 4 5', 'RawLinearColor'), 'VaSoftPose']))
vertex_translator('prop_def_gbuff_va_flat')(lambda slot: ('object_pose_vs_main', [_env_list(''), 'VfxSimulationPose']))
# The props' banner flow on an unskinned object.
vertex_translator('actor_opaque_transmissive_fresnel_mask')(lambda slot: (
    'object_pose_vs_main', [_env_list('0 1 2 3 4 -', 'RawLinearColor', 8), 'ObjectRestPose<VertexPropBanner>']))
vertex_translator('prop_def_gbuff_basic_vertexAnim_multipivot_flutter')(lambda slot: (
    'object_pose_vs_main', [_env_list('u3 - | 0 [1] [0] 2'), 'ObjectRestPose<VertexPropMultipivotFlutter>']))
vertex_translator('scene_def_gbuff_heraldry')(lambda slot: (
    'instanced_vs_main', ['HeraldryUvs<%s>' % _env_list('0 1 2 3 4 5 6 7 8 9 10 11'), normal_frame(slot)]))
vertex_translator('igc_prop_def_gbuff_basic_ws_vertex_noise_vat')(
    lambda slot: _vat(slot, 'VatSoftColorBlendUvs<%s>' % _env_list('u1 - 0 [1] [0] 2'), 'VatSoftBody<%s>'))
# The world hatred dissolve's program, its values at other rows.
vertex_translator('prop_def_gbuff_hatred_dissolve_world_sine')(VERTEX_TRANSLATORS['prop_def_gbuff_hatred_dissolve_world'])
vertex_translator('prop_def_gbuff_basic_vertexAnim_multipivot')(lambda slot: (
    'object_pose_vs_main', [_env_list('| 0 [1] [0] 2'), 'ObjectRestPose<VertexPropMultipivotForce>']))
vertex_translator('prop_opaque_scale_vertAnim')(
    lambda slot: ('object_pose_vs_main', [_env_list('0 1 2 3'), 'ObjectRestPose<VertexScaleFlow>']))
# Fork F's wind noise; transform 3 is on uv1 alone, past what WindNoiseUvs packs.
vertex_translator('prop_def_gbuff_basic_bluenoise_alphatest_hellcloth')(lambda slot: (
    'object_anim_vs_main', [_env_list('P | 0 1 2 [3] [1] 4 [4] 5 [5] 6 7 8 9 [7] 10 -'), _wind_anim(slot, (5, 4, 7), False)]))
vertex_translator('scene_def_gbuff_screenSpace_emissive_uvscale')(_instanced('ScreenSpaceUvScaleUvs'))


# ---- P32 actor vertex (fork F2) ----
# The last actor families' vertex halves: ActorUvs and the env list where they route them, else
# graphs/vertex/actor/effect_uvs.slang and graphs/vertex/actor/creature_motion.slang.
vertex_translator(
    'IGC_opaque_subsurface_pbr_erode', 'item_opaque_vfxLayer', 'item_opaque_parallax_textureLerp',
    'igc_nec_golem_opaque_subsurface_pbr_colorLerp', 'hero_hair_ditherBlur',
)(lambda slot: ('object_vs_main', [_actor_uvs(slot)]))
vertex_translator('treasure_goblin_obol', 'treasure_goblin_gelatinous')(
    lambda slot: ('object_vs_main', [_actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs')]))
# Zeros past the transforms; the flicker's seed after them; a transform on uv1 among the pairs;
# past TEXCOORD19; transform 0 on uv1 first and on uv0 last.
for _shaders, (_routing, _lead, _first) in {
    ('mount_opaque_colorNoise_emissive', 'mount_opaque_pbr_colorNoise_emissive_ditherBlur'):
        (' '.join(map(str, range(14))) + ' - -', 'ActorRawNormalAt<11>', 12),
    ('item_opaque_alphatest_emissiveFlicker', 'item_opaque_emissiveFlicker'): ('P u0 - u1 - 0 1 2 3 4 5 6 - SeedO', 'RawNone', 7),
    ('mount_opaque_alphatest_waterFlow',): ('0 1 2 3 [2] 4 5 6 7 8', 'ActorRawNormalAt<10>', 11),
    ('monster_opaque_waterFlow',): ('0 1 2 3 4 [3] 5 6 7 8', 'ActorRawNormalAt<11>', 12),
    ('SLY_fxRnd_IGC_hero_opaque_subsurface_pbr',): (' '.join(map(str, range(22))), 'ActorRawNormalAt<10>', 11),
    ('npc_hair_layeredDissolve',): ('[0] 1 2 3 4 5 6 0', 'ActorRawNormalAt<10>', 11),
}.items():
    vertex_translator(*_shaders)((lambda g: lambda slot: ('object_vs_main', [g]))(_env_list(_routing, _lead, _first)))
# Fork F's liquid fill with uv0 and the normal elsewhere; the rim fresnels.
vertex_translator('hero_human_LiquidFill')(lambda slot: ('object_vs_main', ['LiquidFillAtUvs<8, 10, 11>']))
vertex_translator('prop_def_gbuff_SandFill')(lambda slot: ('object_vs_main', ['LiquidFillAtUvs<0, 0, 8>']))
vertex_translator('mount_hair_celestial')(
    lambda slot: ('object_vs_main', ['ActorFresnelUvs<%s, ActorFresnelCelestialRim, 17>' % _actor_uvs(slot)]))
vertex_translator('IGC_SLA_amalgam_monster_opaque_subsurface_pbr')(
    lambda slot: ('object_vs_main', ['ActorFresnelTexMaskUvs<%s, VfxFresnelEmissive, 6, 18>' % _actor_uvs(slot)]))
# The pulse; permutation 12 carries the pulsed vertex's fresnel at TEXCOORD20.
vertex_translator('mount_opaque_vfxLayer_dithered')(lambda slot: ('object_anim_vs_main', [
    'ActorFresnelAtUvs<%s, VfxActorMovedSpace<VfxActorSkinnedSpace, VertexPulse>, ActorFresnelPlain, 20>'
    % _anim_uvs(slot) if declares_texcoord(slot, 20) else _anim_uvs(slot), 'VertexPulse']))
# The noise directional through transforms of its own; the lava's carries the colour raw too.
vertex_translator('hero_armorHair_vfxLayer_dithered_vertAnim_noise_directional')(
    lambda slot: ('object_anim_vs_main', [_anim_uvs(slot), 'VertexNoiseDirectionalAt<3, 1>']))
vertex_translator('procgen_lava_monster_opaque_pbr')(lambda slot: ('object_anim_vs_main', [
    'ActorColorAtUvs<%s, 15>' % _actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs'), 'VertexNoiseDirectionalAt<3, 2>']))
vertex_translator('vines_monster_opaque_pbr')(
    lambda slot: ('object_anim_vs_main', ['ActorColorAtUvs<%s, 15>' % _actor_uvs(slot), 'VertexVines']))
vertex_translator('boss_duriel_abdomen')(lambda slot: ('object_anim_vs_main', [_actor_uvs(slot), 'VertexDurielAbdomen']))
vertex_translator('IGC_doublesided_pbr_erode_vat')(
    lambda slot: _vat(slot, _actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs'), 'VatSoftBody<%s>'))
_WIND_NOISE.update({
    'seahag_hair_pbr_vertexAnimation': ('WindNoiseActorRaw', 11, (4, 2, 6), False, '0 1 2 3 [2] 4 [4] 5 6 [6]'),
    'monster_opaque_hollowSwipe': _WIND_NOISE['hollow_monster_opaque'],
})
vertex_translator('seahag_hair_pbr_vertexAnimation', 'monster_opaque_hollowSwipe')(_wind_noise)


# ---- V3 forward (fork S) ----
# `vfx_actor_blend_uber_unlit`'s programs, the model surfaces an effect blends over the scene
# (roots/vfx/actor_blend_*.slang, graphs/vfx/actor_blend.slang): the skinned uber and its
# instanced `_vertexAnim` forms.

#: The skinned uber's pairs by permutation, as its vertex program packs them (3 and 6 share one).
_VFX_BLEND_VS_PAIRS = {0: '0 1 2 3 [3] 4 5 6', 3: '0 1 2 3 4 5 6 [5] 7', 6: '0 1 2 3 4 5 6 [5] 7',
                       9: '0 1 2 3 4 5 6 7 [6] 8'}
#: `_vertexAnim`'s by permutation, as _VFX_ACTOR_WIND: the transforms of textures 100, 99 and
#: 108 (the wind noise's), and the pairs.
_VFX_BLEND_ANIM_WIND = {
    0: ((3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [6] [7] 9'),
    1: ((4, 3, 8), '0 1 2 3 4 [3] [4] 5 6 7 8 9 [7] [8] 10'),
    2: ((3, 2, 8), '0 1 2 3 [2] [3] 4 5 6 7 8 9 [7] [8] 10'),
    3: ((4, 3, 9), '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [8] [9] 11'),
}
_VFX_BLEND_SHADERS = ('vfx_actor_blend_uber_unlit', 'vfx_actor_blend_uber_unlit_noDOF', 'store_vfx_actor_blend_uber_unlit_01')
_VFX_BLEND_ANIM_SHADERS = ('vfx_actor_blend_uber_unlit_vertexAnim', 'vfx_actor_blend_uber_unlit_vertexAnim_noDOF',
                           'vfx_actor_blend_uber_unlit_vertexAnim_twoSided',
                           'vfx_actor_blend_uber_unlit_vertexAnim_twoSided_noDOF')

vertex_translator(*_VFX_BLEND_SHADERS)(lambda slot: (
    'actor_blend_vs_main', ['VfxActorListUvs<VfxActorSkinnedSpace, VfxFresnelAlphaEmissive, %d, %d, %d>' %
                            _wind_pairs(_VFX_BLEND_VS_PAIRS[slot['retail'][0]['perm']])]))


@vertex_translator(*_VFX_BLEND_ANIM_SHADERS)
def _vfx_blend_anim_vs(slot):
    transforms, pairs = _VFX_BLEND_ANIM_WIND[slot['retail'][0]['perm']]
    anim = 'VfxInstanceWindNoise<%d, %d, %d>' % transforms
    return 'actor_blend_instanced_vs_main', [
        'VfxActorListUvs<VfxActorMovedSpace<VfxActorInstance, %s>, ActorFresnelPlain, %d, %d, %d>' % (
            anim, *_wind_pairs(pairs)), anim]


#: The skinned uber's UV sets by permutation, read from its pixel programs.
_VFX_BLEND_UV_SETS = {
    0: dict(noise1=1, color=2, shape=3, shapeAlt=4, colorMask=5, dissolve=6, mask=7),
    3: dict(noise1=1, noise2=2, mask=3, color=4, shape=5, colorMask=6, shapeAlt=7, dissolve=8),
    6: dict(noise1=1, mask=2, distortion=3, color=4, shape=5, colorMask=6, shapeAlt=7, dissolve=8),
    9: dict(noise1=1, noise2=2, mask=3, distortion=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9),
}


@forward_translator(*_VFX_BLEND_SHADERS)
def _vfx_blend_ps(slot):
    sets = _VFX_BLEND_UV_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    textures = slot['retail'][0]['textures']
    noise = 'VfxNoiseTwo' if 98 in textures else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in textures else 'VfxDistortionOff'
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    return ('vfx_forward_ps_main', ['VfxActorBlendUnlit<VfxActorSkinned, %s, %s, VfxFormAlphaTest, VfxBlendFogVolume>' %
                                    (noise, distortion), alpha_test(slot)],
            defines + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s4',
                       'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6'])


#: `_vertexAnim`'s UV sets by permutation, read from its pixel programs.
_VFX_BLEND_ANIM_UV_SETS = {
    0: dict(noise1=1, mask=6, color=7, shape=8, colorMask=10, shapeAlt=11, dissolve=13),
    1: dict(noise1=1, noise2=2, mask=7, color=8, shape=9, colorMask=11, shapeAlt=12, dissolve=14),
    2: dict(noise1=1, mask=6, distortion=7, color=8, shape=9, colorMask=11, shapeAlt=12, dissolve=14),
    3: dict(noise1=1, noise2=2, mask=7, distortion=8, color=9, shape=10, colorMask=12, shapeAlt=13, dissolve=15),
}


@forward_translator(*_VFX_BLEND_ANIM_SHADERS)
def _vfx_blend_anim_ps(slot):
    # The instance's values ride TEXCOORD7 (VfxActorVertex); no froxel volume, only the fog.
    sets = _VFX_BLEND_ANIM_UV_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    textures = slot['retail'][0]['textures']
    noise = 'VfxNoiseTwo' if 98 in textures else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in textures else 'VfxDistortionOff'
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    return ('vfx_forward_ps_main', ['VfxActorBlendUnlit<VfxActorVertex, %s, %s, VfxFormAlphaTest, VfxBlendFogPlain>' %
                                    (noise, distortion), alpha_test(slot)],
            defines + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
                       'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


# ---- V3 forward (fork V) ----
# The particle and trail vertex programs (roots/vfx/particle_vs.slang, roots/vfx/trail_vs.slang,
# graphs/vertex/vfx/particle.slang).

def _particle_uvs(slot: dict) -> str:
    """VfxParticleUvs over the UV sets the program reads off the record (TEXCOORD0 on), and
    whether it reads the auxiliary alpha (COLOR1.w)."""
    reads = {(t[0], t[1]) for t in slot['measured']['streams'] if t[4]}
    sets = sum(('TEXCOORD', k) in reads for k in range(6))
    assert all(('TEXCOORD', k) in reads for k in range(sets)), slot['slot']
    return 'VfxParticleUvs<%d, %d>' % (sets, ('COLOR', 1) in reads)


vertex_translator(
    'vfx_particle_blend_uber_unlit', 'vfx_particle_blend_uber_unlit_HLM', 'vfx_particle_blend_uber_unlit_noAA',
    'vfx_particle_blend_uber_unlit_noDOF', 'vfx_particle_blend_uber_unlit_noUVDist',
    'vfx_particle_blend_uber_unlit_twoSided', 'vfx_particle_blend_uber_unlit_twoSided_noAA',
    'vfx_particle_blend_uber_unlit_twoSided_noDOF', 'vfx_particle_opaque_uber_unlit_noAA',
    'DEPRECATED_particle_add_uber_fogged',
)(lambda slot: ('vfx_particle_vs_main', [_particle_uvs(slot), 'VfxParticleUnlit']))
vertex_translator('vfx_particle_blend_uber_lit', 'vfx_particle_blend_uber_lit_noAA', 'vfx_particle_blend_uber_lit_noDOF')(
    lambda slot: ('vfx_particle_vs_main', [_particle_uvs(slot), 'VfxParticleLit']))

#: The forward trail's pairs by permutation, as _VFX_ROPE_VS_PAIRS spells them (3 and 5, 2 and
#: 4 share a program).
_VFX_TRAIL_VS_PAIRS = {
    0: '0 1p 0p 2 2p 3 4 3p 4p 1',
    1: '0p 1 1p 2 2p 3 3p 0',
    2: '0p 1 1p 2 2p 3 3p 4 5 4p 5p 0',
    3: '0 1p 0p 2 2p 3 3p 4 4p 1',
    6: '0p 1 1p 2 2p 3 3p 4 4p 5 5p 6 6p 0',
    7: '0p 1 1p 2 2p 3 3p 4 4p 5 5p 0',
}


def _trail_uvs(slot: dict) -> str:
    codes = [int(c.rstrip('p')) * 2 + c.endswith('p') for c in _VFX_TRAIL_VS_PAIRS[slot['retail'][0]['perm']].split()]
    packed = [sum(c << (4 * j) for j, c in enumerate(codes[at:at + 7])) for at in (0, 7, 14)]
    return 'VfxRopeUvs<%d, %d, %d, %d>' % (len(codes), *packed)


vertex_translator('vfx_ropeOrTrail_blend_uber_unlit')(lambda slot: ('vfx_trail_vs_main', [_trail_uvs(slot)]))


# ---- V3 forward (fork P) ----
# The particle and trail pixel programs (roots/vfx/particle_ps.slang, graphs/vfx/particle.slang,
# graphs/vfx/trail.slang).

_VFX_PARTICLE_PS_SHADERS = (
    'vfx_particle_blend_uber_unlit', 'vfx_particle_blend_uber_unlit_HLM', 'vfx_particle_blend_uber_unlit_noAA',
    'vfx_particle_blend_uber_unlit_noDOF', 'vfx_particle_blend_uber_unlit_noUVDist',
    'vfx_particle_blend_uber_unlit_twoSided', 'vfx_particle_blend_uber_unlit_twoSided_noAA',
    'vfx_particle_blend_uber_unlit_twoSided_noDOF', 'vfx_particle_opaque_uber_unlit_noAA',
    'DEPRECATED_particle_add_uber_fogged', 'vfx_particle_blend_uber_lit', 'vfx_particle_blend_uber_lit_noAA',
    'vfx_particle_blend_uber_lit_noDOF',
)


@forward_translator(*_VFX_PARTICLE_PS_SHADERS)
def _vfx_particle_ps(slot):
    # The permutation's switches by its maps; its UV pairs packed from TEXCOORD7 in this order,
    # the values after them and the vertex fresnel after those.
    r = slot['retail'][0]
    textures = r['textures']
    noise = 'VfxParticleNoiseTwo' if 98 in textures else 'VfxParticleNoiseOne' if 97 in textures else 'VfxParticleNoiseNone'
    names = (['distortion'] * (105 in textures) + ['noise1'] * (97 in textures) + ['noise2'] * (98 in textures) +
             ['color', 'shape'] + ['dissolve'] * (94 in textures))
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 1))
    graph = 'VfxParticleForward<%s, %s, %s, %s>' % (
        'VfxParticleDistortionMapped' if 105 in textures else 'VfxParticleDistortionOff', noise,
        'VfxParticleDissolveOn' if 94 in textures else 'VfxParticleDissolveOff',
        'VfxParticleShadeLit' if '_lit' in r['shader'] else 'VfxParticleShadeUnlit')
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            defines + ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2',
                       'D4_S_vfxNoiseSampler=s3'])


#: The forward trail's sets by permutation (bit 0 colour gradient, 1 distortion map, 2 noise 2):
#: each map's (per-meter, base) pairs, as _VFX_ROPE_UV_SETS, read from its pixel programs.
_VFX_TRAIL_UV_SETS = {
    0: dict(dissolve=(1, 9), noise1=(4, 3), color=(7, 5), shape=(8, 6)),
    1: dict(dissolve=(0, 7), noise1=(4, 3), shape=(6, 5)),
    2: dict(distortion=(6, 5), dissolve=(0, 11), color=(9, 7), shape=(10, 8), noise1=(4, 3)),
    3: dict(distortion=(6, 5), dissolve=(1, 9), shape=(8, 7), noise1=(4, 3)),
    4: dict(noise2=(6, 5), noise1=(4, 3), dissolve=(0, 11), color=(9, 7), shape=(10, 8)),
    5: dict(noise2=(6, 5), noise1=(4, 3), dissolve=(1, 9), shape=(8, 7)),
    6: dict(distortion=(8, 7), noise2=(6, 5), noise1=(4, 3), dissolve=(0, 13), color=(10, 9), shape=(12, 11)),
    7: dict(distortion=(8, 7), noise2=(6, 5), noise1=(4, 3), dissolve=(0, 11), shape=(10, 9)),
}


@forward_translator('vfx_ropeOrTrail_blend_uber_unlit')
def _vfx_trail_ps(slot):
    perm = slot['retail'][0]['perm']
    sets = _VFX_TRAIL_UV_SETS.get(perm)
    if sets is None:
        return None
    defines = []
    for name, (pm, base) in sets.items():
        defines += ['D4_VFX_PAIR_%sPM=%d' % (name, pm), 'D4_VFX_PAIR_%s=%d' % (name, base)]
    graph = 'VfxTrailForward<%s, %s, %s>' % ('VfxNoiseTwo' if perm & 4 else 'VfxNoiseOne',
                                             'VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff',
                                             'VfxRopeColorGradient' if perm & 1 else 'VfxRopeColorMapped')
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            defines + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3'])
