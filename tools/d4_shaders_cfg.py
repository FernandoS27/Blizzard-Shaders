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


def pass_name(r: dict) -> str:
    """The pass a retail row is of, as d4_shaders.json, _params.json and the translators
    name it (d4_perm_manifest.params_key): the shader's name, then /pass<n> past pass 0."""
    return r['shader'] if not r.get('pass') else '%s/pass%d' % (r['shader'], r['pass'])


def params_key(slot: dict) -> str:
    """The slot's pass's key in _params.json."""
    return pass_name(slot['retail'][0])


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
    # Its back faces turn only where the draw is two-sided, as the cinematics' hair's.
    return ('env_hair_ps_main', ['MountHairVfx', 'AlphaTestGreaterEqual', 'Hair' + facing(slot)], defines)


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
    disagree are an error. A translator may decline a program its graphs do not cover,
    and may add defines of its own (the s-registers of its graph's samplers)."""
    specs = {}
    for r in slot['retail']:
        fn = VERTEX_TRANSLATORS.get(pass_name(r))
        spec = fn(slot) if fn is not None else None
        if spec is not None:
            entry, specialize, *extra = spec
            specs.setdefault((entry, tuple(specialize), tuple(extra[0] if extra else ())), []).append(pass_name(r))
    if not specs:
        return None
    if len(specs) > 1:
        raise ValueError('vertex slot %d: its shaders disagree: %s' % (slot['slot'], specs))
    entry, specialize, extra = next(iter(specs))
    return Spec(entry, list(specialize), stream_defines(slot) + transport_defines(slot, out=True) +
                texture_defines(slot) + material_defines(slot) + list(extra))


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
    table = {'_prepass': PREPASS_TRANSLATORS, '_forward': FORWARD_TRANSLATORS,
             '_decal': DECAL_TRANSLATORS}.get(bundle[bundle.index('_'):], TRANSLATORS)
    fn = table.get(params_key(slot))
    if fn is None:
        return None
    # A translator may add defines of its own: the s-registers of its graph's samplers.
    # It may also decline a permutation its graphs do not cover (None).
    spec = fn(slot)
    if spec is None:
        return None
    entry, specialize, *extra = spec
    defines = transport_defines(slot) + texture_defines(slot) + material_defines(slot) + (extra[0] if extra else [])
    if bundle.endswith(('_forward', '_decal')):
        defines += engine_texture_defines(slot)
    if bundle.endswith('_decal'):
        defines += decal_defines(slot)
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
#: the local lights' grid (66-76, 153, 249) [inferred], and what the lit trails' lighting
#: reads besides (83, 85, 136-139, 146, 147); the water's refraction copies (9, 131) and
#: ripples (20). They take the frame's names (types/frame_textures.slang, `pass<id>`).
ENGINE_TEXTURES = frozenset({9, 20, 39, 66, 67, 69, 70, 71, 72, 73, 74, 75, 76, 83, 85, 131, 134, 136, 137, 138, 139,
                             142, 143, 146, 147, 153, 225, 226, 227, 238, 239, 249})


def engine_texture_defines(slot: dict) -> list:
    return ['D4_T_pass%d=t%d' % (sid, k) for k, sid in enumerate(slot['retail'][0]['textures'])
            if sid in ENGINE_TEXTURES]


# ---- pre-pass translators -----------------------------------------------------------
# A shader's depth pre-pass, keyed by its name (pass_name). Its vertex programs are the
# vertex translators'.

PREPASS_TRANSLATORS: dict = {
    'speed_tree_8_alpha_pbr/pass1': lambda slot: ('speedtree_prepass_ps_main', ['SpeedTree8LeafDepth'],
                                                  ['D4_S_pigmentSampler=s2']),
    'speed_tree_8_alpha_BelialFade/pass1': lambda slot: ('speedtree_prepass_ps_main', ['SpeedTree8LeafDepthBelialFade'],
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
frame_translator('vs', *_LIGHTS, 'ibl_splitsum_generate', 'PostFX ToneMap DisplayMap', 'v15 PostFX Distortion',
                 'PostFX Motion Blur Dilate', 'PostFX Object Motion Blur')(
    lambda slot: ('frame_screen_vs_main', []))
frame_translator('vs', 'PostFX Distortion Copy')(lambda slot: ('frame_screen_offset_vs_main', []))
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
    'v15 PostFX Distortion': 'distortion_ps_main',
    'PostFX Distortion Copy': 'distortion_copy_ps_main',
    'PostFX Motion Blur Dilate': 'motion_blur_dilate_ps_main',
    'PostFX Object Motion Blur': 'object_motion_blur_ps_main',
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
    'Tree8Wind': ('speed_tree_8_alpha_BelialFade', 'speed_tree_8_alpha_BelialFade/pass1', 'speed_tree_8_alpha_pbr',
                  'speed_tree_8_alpha_pbr/pass1', 'speed_tree_8_alpha_pbr_Standard_DoubleSided_EmissiveTranslucency',
                  'speed_tree_8_opaque_pbr'),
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


def _forward_trail_uvs(slot: dict) -> str:
    codes = [int(c.rstrip('p')) * 2 + c.endswith('p') for c in _VFX_TRAIL_VS_PAIRS[slot['retail'][0]['perm']].split()]
    packed = [sum(c << (4 * j) for j, c in enumerate(codes[at:at + 7])) for at in (0, 7, 14)]
    return 'VfxRopeUvs<%d, %d, %d, %d>' % (len(codes), *packed)


vertex_translator('vfx_ropeOrTrail_blend_uber_unlit')(lambda slot: ('vfx_trail_vs_main', [_forward_trail_uvs(slot)]))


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


# ---- V4 G-buffer particles ----
# The particle programs of the G-buffer layer (`ps_gbuffer_particle`): the effects' template
# (roots/vfx/particle_gbuffer_ps.slang) over a graph each. Their vertex programs are the
# vertex translators'.

@translator('particle_pbr')
def _particle_pbr(slot):
    return 'vfx_particle_gbuffer_ps_main', ['ParticlePbrGBuffer', alpha_test(slot), facing(slot)]


# ---- V4 G-buffer particles (fork V) ----
# The G-buffer particle vertex programs (roots/vfx/particle_gbuffer_vs.slang,
# graphs/vertex/vfx/particle_gbuffer.slang): the UV sets each reads off the record, the corner's
# UV where the shader is polar or goop, and the shader's tail.

def _particle_gbuffer_vs(slot: dict, polar: int, tail: str) -> tuple:
    reads = {(t[0], t[1]) for t in slot['measured']['streams'] if t[4]}
    sets = sum(('TEXCOORD', k) in reads for k in range(8))
    assert all(('TEXCOORD', k) in reads for k in range(sets)), slot['slot']
    return 'vfx_particle_gbuffer_vs_main', ['VfxParticleGBufferUvs<%d, %d, %s>' % (sets, polar, tail)]


vertex_translator(
    'vfx_particle_gBuffer_uber_lit', 'vfx_particle_gBuffer_uber_lit_dissolveNormal',
    'vfx_particle_gBuffer_uber_lit_dissolveNormal_emissive', 'vfx_particle_gBuffer_uber_lit_dithered',
    'vfx_particle_gBuffer_uber_lit_noUVDist_pbrTex', 'vfx_particle_gbuffer_uber_lit_alphaSwipe',
    'vfx_particle_gbuffer_uber_lit_noAA', 'vfx_particle_gbuffer_uber_lit_noAA_doubleSided',
    'vfx_particle_gbuffer_uber_lit_pbrTex',
)(lambda slot: _particle_gbuffer_vs(slot, 0, 'VfxParticleTailNone'))
vertex_translator('vfx_particle_gBuffer_uber_lit_polar', 'vfx_particle_gBuffer_uber_lit_dissolveNormal_polarUV')(
    lambda slot: _particle_gbuffer_vs(slot, 1, 'VfxParticleTailNone'))
vertex_translator('particle_pbr')(lambda slot: _particle_gbuffer_vs(slot, 0, 'VfxParticlePbrTail'))
vertex_translator('vfx_hollow_goop_liquid_proc_particle')(
    lambda slot: _particle_gbuffer_vs(slot, 1, 'VfxGoopParticleTail<0>'))
vertex_translator('vfx_hollow_goop_puddle_proc_particle')(
    lambda slot: _particle_gbuffer_vs(slot, 1, 'VfxGoopParticleTail<1>'))


# ---- V4 G-buffer particles (fork P) ----
# The VFX uber's G-buffer particles (graphs/vfx/particle_gbuffer.slang): the forward particle's
# switches by the maps the permutation reads, the form's policies by shader, its UV pairs packed
# from TEXCOORD7 in the shader's order (each where the permutation reads its map), the values
# after them.

#: Each map's UV pair, in the order the shaders pack them; color, shape and dissolve always.
_VFX_GBUFFER_PAIR_MAPS = {'normal': 47, 'distortion': 105, 'noise1': 97, 'noise2': 98, 'roughness': 62, 'metal': 63,
                          'emissive': 201, 'swipe': 16}
_VFX_GBUFFER_PAIRS = ['normal', 'distortion', 'noise1', 'noise2', 'color', 'shape', 'dissolve']
#: The lit forms: (pair order, colour, normal, PBR, swipe).
_VFX_GBUFFER_FORMS = {
    'vfx_particle_gBuffer_uber_lit': (_VFX_GBUFFER_PAIRS, 'Plain', 'Mapped', 'Constant', 'None'),
    'vfx_particle_gbuffer_uber_lit_noAA': (_VFX_GBUFFER_PAIRS, 'Plain', 'Mapped', 'Constant', 'None'),
    'vfx_particle_gbuffer_uber_lit_noAA_doubleSided': (_VFX_GBUFFER_PAIRS, 'Plain', 'Mapped', 'Constant', 'None'),
    'vfx_particle_gBuffer_uber_lit_dissolveNormal': (_VFX_GBUFFER_PAIRS, 'Plain', 'Dissolved', 'Constant', 'None'),
    'vfx_particle_gBuffer_uber_lit_dissolveNormal_emissive': (
        ['normal', 'distortion', 'noise1', 'emissive', 'noise2', 'color', 'shape', 'dissolve'], 'Emissive', 'Dissolved',
        'Constant', 'None'),
    'vfx_particle_gbuffer_uber_lit_pbrTex': (_VFX_GBUFFER_PAIRS + ['roughness'], 'Plain', 'Mapped', 'Roughness', 'None'),
    'vfx_particle_gBuffer_uber_lit_noUVDist_pbrTex': (
        ['normal', 'metal', 'noise1', 'noise2', 'color', 'shape', 'dissolve', 'roughness'], 'Plain', 'Mapped', 'Maps',
        'None'),
    'vfx_particle_gbuffer_uber_lit_alphaSwipe': (
        ['normal', 'swipe', 'distortion', 'noise1', 'noise2', 'color', 'shape', 'dissolve'], 'Plain', 'Mapped',
        'Constant', 'Mapped'),
}


def _vfx_particle_gbuffer_pairs(order, textures, maps=_VFX_GBUFFER_PAIR_MAPS, corner=0) -> list:
    names = [n for n in order if maps.get(n, 0) in textures or n not in maps]
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    # The forward layout's values sit before its fresnel; a polar form's corner before them.
    return defines + ['D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + corner + 1)]


def _vfx_particle_gbuffer_switches(textures) -> str:
    noise = 'VfxParticleNoiseTwo' if 98 in textures else 'VfxParticleNoiseOne' if 97 in textures else 'VfxParticleNoiseNone'
    return '%s, %s' % ('VfxParticleDistortionMapped' if 105 in textures else 'VfxParticleDistortionOff', noise)


@translator(*_VFX_GBUFFER_FORMS)
def _vfx_particle_gbuffer(slot):
    textures = slot['retail'][0]['textures']
    order, color, normal, pbr, swipe = _VFX_GBUFFER_FORMS[slot['retail'][0]['shader']]
    if color == 'Emissive':
        color += '<%s>' % ('true' if 98 in textures else 'false')
    graph = ('VfxParticleGBuffer<VfxParticleFormUber<VfxParticleShapePlain>, %s, VfxParticleColor%s, '
             'VfxParticleNormal%s<VfxParticleNormalUv>, VfxParticlePbr%s, VfxParticleSwipe%s>') % (
        _vfx_particle_gbuffer_switches(textures), color, normal, pbr, swipe)
    return ('vfx_particle_gbuffer_ps_main', [graph, alpha_test(slot), facing(slot)],
            _vfx_particle_gbuffer_pairs(order, textures) + _VFX_GBUFFER_SAMPLERS)


_VFX_GBUFFER_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
                         'D4_S_vfxNoiseSampler=s4']
#: The polar forms: (colour at its polar point, normal); their normal map is 3.
_VFX_GBUFFER_POLAR = {
    'vfx_particle_gBuffer_uber_lit_polar': (True, 'Mapped'),
    'vfx_particle_gBuffer_uber_lit_dissolveNormal_polarUV': (False, 'Dissolved'),
}


@translator(*_VFX_GBUFFER_POLAR)
def _vfx_particle_gbuffer_polar(slot):
    textures = slot['retail'][0]['textures']
    if 97 not in textures:
        return None  # no permutation reads the polar forms without noise 1
    polar_color, normal = _VFX_GBUFFER_POLAR[slot['retail'][0]['shader']]
    # `_polar`'s normal adds its turns before the offset.
    graph = ('VfxParticleGBuffer<VfxParticleFormPolar<%s>, %s, %s, VfxParticleColorPlain, '
             'VfxParticleNormal%s<VfxParticleNormalPolar<%s>>, VfxParticlePbrConstant, VfxParticleSwipeNone>') % (
        'true' if polar_color else 'false', 'VfxParticleDistortionPolar' if 105 in textures else 'VfxParticleDistortionOff',
        'VfxParticlePolarNoiseTwo' if 98 in textures else 'VfxParticlePolarNoiseOne', normal,
        'true' if polar_color else 'false')
    order = ['distortion', 'noise1', 'noise2', 'color', 'normal', 'shape', 'dissolve']
    return ('vfx_particle_gbuffer_ps_main', [graph, alpha_test(slot), facing(slot)],
            _vfx_particle_gbuffer_pairs(order, textures, dict(_VFX_GBUFFER_PAIR_MAPS, normal=3), 1) +
            _VFX_GBUFFER_SAMPLERS)


@translator('vfx_particle_gBuffer_uber_lit_dithered')
def _vfx_particle_gbuffer_dithered(slot):
    # Its alpha is 0 or 1, tested against a half: the program reads no reference.
    textures = slot['retail'][0]['textures']
    return ('vfx_particle_gbuffer_ps_main',
            ['VfxParticleGBufferDithered<%s>' % _vfx_particle_gbuffer_switches(textures), 'VfxParticleAlphaTestHalf',
             facing(slot)],
            _vfx_particle_gbuffer_pairs(_VFX_GBUFFER_PAIRS, textures) +
            ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_vfxShapeSampler=s3',
             'D4_S_vfxNoiseSampler=s4'])


# ---- V4 G-buffer particles (fork T) ----
# The hollow's goop particles (graphs/vfx/goop_particle.slang) on the effects' template.

@translator('vfx_hollow_goop_liquid_proc_particle', 'vfx_hollow_goop_puddle_proc_particle')
def _vfx_goop_particle(slot):
    graph = 'GoopLiquidParticle' if 'liquid' in slot['retail'][0]['shader'] else 'GoopPuddleParticle'
    return ('vfx_particle_gbuffer_ps_main', [graph, alpha_test(slot), facing(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3'])


# ---- V5 round 1 (fork V) ----
# The polar particles' vertex programs (roots/vfx/particle_vs.slang over
# graphs/vertex/vfx/particle_polar.slang), and the lit trails' (roots/vfx/trail_vs.slang over
# VfxRopeUvs). `vfx_ropeOrTrail_blend_uber_lit_pbr` and its `_motionBlur` share the unlit
# trail's programs, whose translator names them.

def _particle_polar_vs(slot: dict, light: str) -> tuple:
    reads = {(t[0], t[1]) for t in slot['measured']['streams'] if t[4]}
    sets = sum(('TEXCOORD', k) in reads for k in range(8))
    assert all(('TEXCOORD', k) in reads for k in range(sets)), slot['slot']
    return 'vfx_particle_vs_main', ['VfxParticlePolarUvs<%d>' % sets, light]


vertex_translator('vfx_particle_blend_uber_unlit_polar')(lambda slot: _particle_polar_vs(slot, 'VfxParticleUnlit'))
vertex_translator('vfx_particle_blend_uber_lit_polar')(lambda slot: _particle_polar_vs(slot, 'VfxParticleLitDimmed'))

#: The lit trails' pairs by shader and permutation, as _VFX_TRAIL_VS_PAIRS spells them.
_VFX_LIT_TRAIL_VS_PAIRS = {
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 0): '0p 1 1p 2 3 2p 3p 4 4p 5 6 5p 6p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 1): '0 1p 0p 2 3 2p 3p 4 4p 5 5p 1',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 2): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 7 6p 7p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 3): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 5): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 6): '0p 1 2 1p 2p 3 3p 4 5 4p 5p 6 7 6p 7p 8 8p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 7): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 7 7p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_noDOF', 3): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_noDOF', 5): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_noDOF', 7): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 7 7p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_noiseAdditive', 3): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 7 7p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_translucent', 1): '0 1p 0p 2 3 2p 3p 4 4p 5 5p 1',
    ('vfx_ropeOrTrail_blend_uber_lit_pbr_Alpha2Add', 3): '0p 1 1p 2 2p 3 3p 4 4p 5 0',
}


@vertex_translator(*sorted({shader for shader, _ in _VFX_LIT_TRAIL_VS_PAIRS}))
def _lit_trail_vs(slot):
    (pairs,) = {_VFX_LIT_TRAIL_VS_PAIRS[(r['shader'], r['perm'])] for r in slot['retail']
                if (r['shader'], r['perm']) in _VFX_LIT_TRAIL_VS_PAIRS}
    codes = [int(c.rstrip('p')) * 2 + c.endswith('p') for c in pairs.split()]
    if max(codes) < 16:
        packed = [sum(c << (4 * j) for j, c in enumerate(codes[at:at + 7])) for at in (0, 7, 14)]
        return 'vfx_trail_vs_main', ['VfxRopeUvs<%d, %d, %d, %d>' % (len(codes), *packed)]
    # A ninth transform: five bits a code (graphs/vertex/vfx/trail_lit.slang).
    packed = [sum(c << (5 * j) for j, c in enumerate(codes[at:at + 6])) for at in (0, 6, 12)]
    assert len(codes) <= 18, slot['slot']
    return 'vfx_trail_vs_main', ['VfxRopeWideUvs<%d, %d, %d, %d>' % (len(codes), *packed)]


# ---- V5 round 1 (fork P) ----
# The VFX uber's forward polar particles (graphs/vfx/particle_polar.slang): the G-buffer polar
# form's maps and switches by the maps the permutation reads, its UV pairs in the G-buffer
# polar order (the normal's always packed, though unread), the corner before the values.

@forward_translator('vfx_particle_blend_uber_unlit_polar', 'vfx_particle_blend_uber_lit_polar')
def _vfx_particle_polar_ps(slot):
    r = slot['retail'][0]
    textures = r['textures']
    noise = ('VfxParticlePolarNoiseTwo' if 98 in textures else 'VfxParticlePolarNoiseOne' if 97 in textures else
             'VfxParticleNoiseNone')
    graph = 'VfxParticlePolarForward<%s, %s, %s>' % (
        'VfxParticleDistortionPolar' if 105 in textures else 'VfxParticleDistortionOff', noise,
        'VfxParticleShadeLit' if '_lit' in r['shader'] else 'VfxParticleShadeUnlit')
    maps = {n: t for n, t in _VFX_GBUFFER_PAIR_MAPS.items() if n != 'normal'}
    order = ['distortion', 'noise1', 'noise2', 'color', 'normal', 'shape', 'dissolve']
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            _vfx_particle_gbuffer_pairs(order, textures, maps, 1) +
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
             'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


# ---- V5 round 1 (fork L) ----
# The lit trails' pixel programs (graphs/vfx/trail_lit.slang, lit per pixel by
# nodes/vfx/pixel_lighting.slang) under roots/vfx/particle_ps.slang: the unlit trail's sets by
# permutation (_VFX_TRAIL_UV_SETS) and the normal map's, on the pair the dissolve's per-meter one
# leaves. The probes' cubes share the noise maps' sampler, the fog's scene depth the exposure's.

_VFX_LIT_TRAIL_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
                           'D4_S_pass2=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_passShadow=s6', 'D4_S_pass4=s7']


#: The other forms' (per-meter, base) sets by form and permutation: `_pbrTex`'s (and `_noDOF`'s)
#: with the emissive mask's and roughness's, `_Alpha2Add`'s with its second alpha's (base only).
_VFX_LIT_TRAIL_SETS = {
    ('_pbrTex', 0): 'shape 12 10 color 11 9 dissolve 0 13 mask 8 7 noise1 6 4 normal 2 1 roughness 5 3',
    ('_pbrTex', 1): 'shape 10 9 dissolve 1 11 mask 8 7 noise1 6 4 normal 2 0 roughness 5 3',
    ('_pbrTex', 2): 'shape 14 12 color 13 11 dissolve 0 15 mask 8 7 noise1 6 4 normal 2 1 roughness 5 3 '
                    'distortion 10 9',
    ('_pbrTex', 3): 'shape 12 11 dissolve 0 13 mask 8 7 noise1 6 4 normal 2 1 roughness 5 3 distortion 10 9',
    ('_pbrTex', 5): 'shape 12 11 dissolve 0 13 mask 10 9 noise1 6 4 noise2 8 7 normal 2 1 roughness 5 3',
    ('_pbrTex', 6): 'shape 10 8 color 9 7 dissolve 0 17 mask 16 15 noise1 3 1 noise2 4 2 normal 13 11 '
                    'roughness 14 12 distortion 6 5',
    ('_pbrTex', 7): 'shape 14 13 dissolve 0 15 mask 10 9 noise1 6 4 noise2 8 7 normal 2 1 roughness 5 3 '
                    'distortion 12 11',
    ('_pbrTex_noiseAdditive', 3): 'shape 14 13 dissolve 0 15 mask 10 9 noise1 6 4 noise2 8 7 normal 2 1 '
                                  'roughness 5 3 distortion 12 11',
    ('_Alpha2Add', 3): 'shape 8 7 dissolve 0 10 noise1 4 3 normal 2 1 distortion 6 5 alpha2 9 9',
}


@forward_translator('vfx_ropeOrTrail_blend_uber_lit_pbr', 'vfx_ropeOrTrail_blend_uber_lit_pbr_motionBlur',
                    'vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex', 'vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_noDOF',
                    'vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_noiseAdditive',
                    'vfx_ropeOrTrail_blend_uber_lit_pbr_pbrTex_translucent',
                    'vfx_ropeOrTrail_blend_uber_lit_pbr_Alpha2Add')
def _vfx_lit_trail_ps(slot):
    r = slot['retail'][0]
    perm = r['perm']
    form = r['shader'][len('vfx_ropeOrTrail_blend_uber_lit_pbr'):].replace('_noDOF', '')
    if form in ('', '_motionBlur'):
        sets = _VFX_TRAIL_UV_SETS.get(perm)
        sets = sets and dict(sets, normal=(2, 1 - sets['dissolve'][0]))
    else:
        # `_translucent` keeps `_pbrTex`'s sets.
        words = _VFX_LIT_TRAIL_SETS.get((form.replace('_translucent', ''), perm), '').split()
        sets = {words[k]: (int(words[k + 1]), int(words[k + 2])) for k in range(0, len(words), 3)}
    if not sets:
        return None
    defines = []
    for name, (pm, base) in sets.items():
        defines += ['D4_VFX_PAIR_%sPM=%d' % (name, pm), 'D4_VFX_PAIR_%s=%d' % (name, base)]
    noise = 'VfxTrailNoise<%s>' % ('VfxNoiseTwo' if perm & 4 else 'VfxNoiseOne')
    color = 'VfxRopeColorGradient' if perm & 1 else 'VfxRopeColorMapped'
    alpha2 = 'VfxTrailAlpha2None'
    if form == '_pbrTex_noiseAdditive':
        noise = 'VfxTrailNoiseLarger'
    elif form == '_Alpha2Add':
        color, alpha2 = 'VfxTrailColorGradientAdd', 'VfxTrailAlpha2Add'
    graph = 'VfxTrailLitForward<%s, %s, %s, %s, %s, %s, %s>' % (
        noise, 'VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff', color,
        'VfxTrailDyeStart' if form == '_motionBlur' else 'VfxTrailDyeAlong',
        'VfxTrailMapsTextured' if form.startswith('_pbrTex') else 'VfxTrailMapsConstant', alpha2,
        'VfxTrailLightThrough' if form == '_pbrTex_translucent' else 'VfxTrailLightFront')
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)], defines + _VFX_LIT_TRAIL_SAMPLERS)


# ---- V5 round 2 (integrator) ----
# The environment's lit particles run the lit uber particle's pixel programs, perm for perm,
# with its texture ids; their name sorts first in the shared slots.
forward_translator('environmentVFX_particle_blend_lit_noShadow', 'IGC_environmentVFX_particle_blend_lit_noShadow_noDoF',
                   'vfx_particle_transparent_lit_noShadows_environment')(_vfx_particle_ps)


# ---- V5 round 2 (fork T) ----
# The remaining trails. `_unlit_pbr_motionBlur` (despite its name) runs the `_motionBlur` lit
# trail's pixel programs, and `resurrect_trail_soulGlow` those with its glow in a second target
# (roots/vfx/forward_glow_ps.slang); their vertex programs are the unlit trail's. `_noDOF` and
# `_flipbookVerticalScroll` are unlit trails (graphs/vfx/trail_forms.slang); `_twoAlpha` a lit
# one of its own on Roughness 1 (graphs/vfx/trail_lit_forms.slang); the world-space trail reads
# its maps at the pixel's world xy (graphs/vfx/trail_world.slang). The pixel programs of
# `_flowmap` and `_spiritRealm_chromaticAberration` are fork T2's (its block below).

def _as_shader(slot: dict, shader: str) -> dict:
    """@p slot with its first shader read as @p shader (its material's layout is its own)."""
    return dict(slot, retail=[dict(slot['retail'][0], shader=shader)] + slot['retail'][1:])


forward_translator('vfx_ropeOrTrail_blend_uber_unlit_pbr_motionBlur')(
    lambda slot: _vfx_lit_trail_ps(_as_shader(slot, 'vfx_ropeOrTrail_blend_uber_lit_pbr_motionBlur')))


@forward_translator('resurrect_trail_soulGlow')
def _soul_glow_ps(slot):
    # The `_motionBlur` trail's graph and sets (its dye's first colour), its normal map on the
    # material's sampler and its glow in a second target (roots/vfx/forward_glow_ps.slang).
    spec = _vfx_lit_trail_ps(_as_shader(slot, 'vfx_ropeOrTrail_blend_uber_lit_pbr_motionBlur'))
    if spec is None:
        return None
    _, (graph, test), defines = spec
    graph = graph.replace('VfxTrailLitForward<', 'VfxTrailLitGlowForward<')
    graph = graph.replace('VfxTrailMapsConstant,', 'VfxTrailMapsConstantMaterial,')
    return 'vfx_forward_glow_ps_main', [graph, test], defines

#: The other trails' vertex pairs, as _VFX_LIT_TRAIL_VS_PAIRS spells them (its translator packs
#: them).
_VFX_LIT_TRAIL_VS_PAIRS.update({
    ('vfx_ropeOrTrail_blend_uber_unlit_flipbookVerticalScroll', 1): '0p 1 2 1p 2p 3 3p 0',
    ('vfx_ropeOrTrail_blend_uber_unlit_flipbookVerticalScroll', 3): '0p 1 1p 2 2p 3 3p 4 4p 0',
    ('vfx_ropeOrTrail_blend_uber_lit_twoAlpha', 1): '0p 1p 2 2p 3 3p 4 4p 5 6 5p 7 7p 0 1',
    ('vfx_ropeOrTrail_blend_uber_lit_twoAlpha', 3): '0p 1 1p 2 2p 3 3p 4 4p 5 6 5p 6p 7 7p 8 0',
})
vertex_translator('vfx_ropeOrTrail_blend_uber_unlit_flipbookVerticalScroll',
                  'vfx_ropeOrTrail_blend_uber_lit_twoAlpha')(_lit_trail_vs)

#: The world-space trails' pairs; the object's place in the world follows them
#: (graphs/vertex/vfx/trail_world.slang).
_VFX_WORLD_TRAIL_VS_PAIRS = {
    ('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex', 2): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 7 7p 0',
    ('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex', 3): '0p 1 2 1p 2p 3 3p 4 5 5p 6 7 6p 7p 8 8p 0',
    ('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex', 5): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
    ('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex', 6): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
    ('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex', 7): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 7 7p 0',
    ('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex_flowmap', 15): '0p 1 1p 2 3 2p 3p 4 4p 5 5p 6 6p 0',
}
_VFX_LIT_TRAIL_VS_PAIRS.update(_VFX_WORLD_TRAIL_VS_PAIRS)


@vertex_translator('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex', 'vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex_flowmap')
def _world_trail_vs(slot):
    if not all((r['shader'], r['perm']) in _VFX_WORLD_TRAIL_VS_PAIRS for r in slot['retail']):
        return None
    entry, (uvs,) = _lit_trail_vs(slot)
    count = int(uvs[uvs.index('<') + 1:uvs.index(',')])
    return entry, ['VfxRopeWorldUvs<%s, %d>' % (uvs, 8 + (count + 1) // 2)]


def _pair_defines(sets: dict) -> list:
    defines = []
    for name, (pm, base) in sets.items():
        defines += ['D4_VFX_PAIR_%sPM=%d' % (name, pm), 'D4_VFX_PAIR_%s=%d' % (name, base)]
    return defines


@forward_translator('vfx_ropeOrTrail_blend_uber_unlit_noDOF')
def _vfx_trail_nodof_ps(slot):
    # The unlit trail (graphs/vfx/trail_forms.slang) on the lit `_pbrTex` trail's vertex
    # programs and sets, its glow the emissive mask's.
    perm = slot['retail'][0]['perm']
    words = _VFX_LIT_TRAIL_SETS.get(('_pbrTex', perm), '').split()
    sets = {words[k]: (int(words[k + 1]), int(words[k + 2])) for k in range(0, len(words), 3)}
    if not sets:
        return None
    graph = 'VfxTrailFormForward<%s, %s, %s, VfxTrailMapsTextured, VfxTrailShapeMoved>' % (
        'VfxNoiseTwo' if perm & 4 else 'VfxNoiseOne', 'VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff',
        'VfxRopeColorGradient' if perm & 1 else 'VfxRopeColorMapped')
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            _pair_defines(sets) + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                                   'D4_S_vfxNoiseSampler=s3'])


#: The flipbook trail's sets by permutation (bit 1 noise 2; both read the colour gradient and
#: the distortion map).
_VFX_FLIPBOOK_TRAIL_SETS = {
    1: dict(dissolve=(0, 7), distortion=(3, 1), noise1=(4, 2), shape=(6, 5)),
    3: dict(dissolve=(0, 9), noise1=(2, 1), noise2=(4, 3), distortion=(6, 5), shape=(8, 7)),
}


@forward_translator('vfx_ropeOrTrail_blend_uber_unlit_flipbookVerticalScroll')
def _vfx_flipbook_trail_ps(slot):
    perm = slot['retail'][0]['perm']
    sets = _VFX_FLIPBOOK_TRAIL_SETS.get(perm)
    if sets is None:
        return None
    graph = ('VfxTrailFormForward<%s, VfxRopeDistortionFlipbook, VfxRopeColorGradient, VfxTrailMapsConstant, '
             'VfxTrailShapeFlipbook>' % ('VfxNoiseTwo' if perm & 2 else 'VfxNoiseOne'))
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            _pair_defines(sets) + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                                   'D4_S_vfxNoiseSampler=s3'])


#: The navmesh seen from above [inferred], which the world-space trail reads at the pixel's
#: world xy (types/textures.slang).
TEXTURE_ROLES[211] = 'navmeshMap'

#: The world-space trail's (per-meter, base) sets by permutation (bit 1 noise 2, 2 the
#: distortion, 4 the colour gradient). A map's world transform is its base set's
#: (_VFX_WORLD_TRAIL_VS_PAIRS); the colour map has a base set alone.
_VFX_WORLD_TRAIL_SETS = {
    2: 'dissolve 0 14 normal 2 1 roughness 5 3 noise1 6 4 mask 8 7 distortion 10 9 color 11 11 shape 13 12',
    3: 'dissolve 0 16 noise1 3 1 noise2 4 2 distortion 6 5 color 7 7 shape 9 8 normal 12 10 roughness 13 11 '
       'mask 15 14',
    5: 'dissolve 0 13 normal 2 1 roughness 5 3 noise1 6 4 noise2 8 7 mask 10 9 shape 12 11',
    6: 'dissolve 0 13 normal 2 1 roughness 5 3 noise1 6 4 mask 8 7 distortion 10 9 shape 12 11',
    7: 'dissolve 0 15 normal 2 1 roughness 5 3 noise1 6 4 noise2 8 7 mask 10 9 distortion 12 11 shape 14 13',
}


@forward_translator('vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex')
def _vfx_world_trail_ps(slot):
    r = slot['retail'][0]
    perm = r['perm']
    words = _VFX_WORLD_TRAIL_SETS.get(perm, '').split()
    if not words:
        return None
    sets = {words[k]: (int(words[k + 1]), int(words[k + 2])) for k in range(0, len(words), 3)}
    codes = _VFX_WORLD_TRAIL_VS_PAIRS[(r['shader'], perm)].split()
    defines = _pair_defines(sets) + ['D4_VFX_WORLD_AT=%d' % (8 + (len(codes) + 1) // 2)]
    defines += ['D4_VFX_WORLD_%s=%d' % (name, int(codes[base].rstrip('p'))) for name, (_, base) in sets.items()
                if name not in ('distortion', 'shape')]
    gradient = perm & 4
    graph = 'VfxTrailWorldForward<%s, %s, %s>' % (
        'VfxNoiseTwo' if perm & 1 else 'VfxNoiseOne', 'VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff',
        'VfxTrailWorldColorGradient' if gradient else 'VfxTrailWorldColorMapped')
    # The gradient has a sampler of its own before the noise maps'; no depth is read.
    samplers = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4']
    samplers += (['D4_S_gradientSampler=s5', 'D4_S_vfxNoiseSampler=s6', 'D4_S_passShadow=s7'] if gradient else
                 ['D4_S_vfxNoiseSampler=s5', 'D4_S_passShadow=s6'])
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


#: The two-alpha trail's (per-meter, base) sets by permutation (bit 2 the distortion); its blend
#: mask has a base set alone, the emissive mask is `mask`.
_VFX_TWO_ALPHA_TRAIL_SETS = {
    1: 'dissolve 0 13 alpha2 1 14 normal 3 2 noise1 5 4 noise2 7 6 alphaBlend 9 9 mask 10 8 shape 12 11',
    3: 'dissolve 0 16 noise1 2 1 noise2 4 3 distortion 6 5 shape 8 7 alpha2 11 9 normal 12 10 mask 14 13 '
       'alphaBlend 15 15',
}


@forward_translator('vfx_ropeOrTrail_blend_uber_lit_twoAlpha')
def _vfx_two_alpha_trail_ps(slot):
    perm = slot['retail'][0]['perm']
    words = _VFX_TWO_ALPHA_TRAIL_SETS.get(perm, '').split()
    if not words:
        return None
    sets = {words[k]: (int(words[k + 1]), int(words[k + 2])) for k in range(0, len(words), 3)}
    graph = 'VfxTrailTwoAlphaForward<%s>' % ('VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff')
    # The blend mask has a sampler of its own before the maps'.
    samplers = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4',
                'D4_S_alphaBlendSampler=s5', 'D4_S_vfxNoiseSampler=s6', 'D4_S_passShadow=s7', 'D4_S_pass4=s8']
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], _pair_defines(sets) + samplers


# ---- V5 round 2 (fork F) ----
# The lit uber particle's variants: vertex programs on roots/vfx/particle_vs.slang
# (graphs/vertex/vfx/particle_variants.slang), pixel programs on roots/vfx/particle_ps.slang
# (graphs/vfx/particle_variants.slang).

#: The variants whose vertex passes no light from behind, the one under the dimming lights, and
#: the environment's, lit without shadow maps and with V3's fresnel.
_LIT_VARIANT_FRONT_ONLY = ('particle_blend_uber_lit_emissive', 'vfx_particle_blend_uber_lit_nearMask',
                           'vfx_particle_blend_fog_lit_flow')
_LIT_VARIANT_DIMMED = ('vfx_particle_blend_uber_lit_fakeReflection_noAA',)
_LIT_VARIANT_UNSHADOWED = ('environmentVFX_particle_blend_lit_noShadow',
                           'IGC_environmentVFX_particle_blend_lit_noShadow_noDoF',
                           'vfx_particle_transparent_lit_noShadows_environment')
_LIT_VARIANT_VS = _LIT_VARIANT_FRONT_ONLY + _LIT_VARIANT_DIMMED + (
    'vfx_particle_blend_uber_lit_flow', 'vfx_particle_blend_flowMap_lit', 'particle_blend_uber_lit_additiveNoise',
    'vfx_particle_blend_uber_lit_fakeReflection', 'vfx_particle_blend_uber_lit_fakeReflection_noDOF',
    'IGC_vfx_particle_blend_uber_lit_fakeReflection_noDOF_noAA', 'vfx_particle_blend_uber_lit_reactiveDistortion',
    'GENERATED_IGC_Be_vfx_particle_blend_uber_lit_Default_Medium_Base_946229',
    'eoverfelt_test_particle_blend_uber_lit_screenSpaceAvailable', 'environmentVFX_particle_blend_lit_fakeDoF')


@vertex_translator(*_LIT_VARIANT_VS)
def _lit_variant_vs(slot):
    reads = {(t[0], t[1]) for t in slot['measured']['streams'] if t[4]}
    sets = sum(('TEXCOORD', k) in reads for k in range(8))
    assert all(('TEXCOORD', k) in reads for k in range(sets)), slot['slot']
    shaders = {r['shader'] for r in slot['retail']}
    light = ('VfxParticleLitFront' if shaders <= set(_LIT_VARIANT_FRONT_ONLY) else
             'VfxParticleLitDimmed' if shaders <= set(_LIT_VARIANT_DIMMED) else 'VfxParticleLit')
    return 'vfx_particle_vs_main', ['VfxParticleSetsUvs<%d>' % sets, light]


vertex_translator(*_LIT_VARIANT_UNSHADOWED)(
    lambda slot: ('vfx_particle_vs_main', [_particle_uvs(slot), 'VfxParticleLitUnshadowed']))


#: Each variant's alpha, recolour and light in VfxParticleVariantForward (each VfxParticle<name>).
_LIT_VARIANT_FORMS = {
    'vfx_particle_blend_uber_lit_flow': 'AlphaKeepFirst RecolorUber ShadeLit',
    'vfx_particle_blend_fog_lit_flow': 'AlphaKeepFirst RecolorUber ShadeLitWith<EmissionPlain,BackNone>',
    'particle_blend_uber_lit_emissive': 'AlphaPlain RecolorUber ShadeLitWith<EmissionTinted,BackNone>',
    'vfx_particle_blend_uber_lit_nearMask': 'AlphaNearMask RecolorUber ShadeLitWith<EmissionPlain,BackNone>',
    'particle_blend_uber_lit_additiveNoise': 'AlphaKeepFirst RecolorUber ShadeLitWith<EmissionPlain,BackUntinted>',
    'GENERATED_IGC_Be_vfx_particle_blend_uber_lit_Default_Medium_Base_946229': 'AlphaPlain RecolorFirstDye ShadeLit',
    'eoverfelt_test_particle_blend_uber_lit_screenSpaceAvailable': 'AlphaPlain RecolorFirstDye ShadeLit',
    'vfx_particle_blend_uber_lit_reactiveDistortion': 'AlphaPlain RecolorUber ShadeLit',
}

#: Each permutation's distortion and noise, then its UV pairs in the order they are packed from
#: TEXCOORD7 (the values follow them).
_LIT_VARIANT_PS = {
    ('vfx_particle_blend_uber_lit_flow', 0): ('DistortionOff NoiseOneScaled', 'noise1 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_flow', 1): ('FlowOne<0> NoiseOneScaled', 'distortion noise1 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_flow', 2): ('FlowTwo<0> NoiseOneScaled', 'distortion noise1 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_flow', 3): ('FlowOne<3> NoiseOneScaled', 'distortion noise1 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_flow', 5): ('FlowMorph<3> NoiseOneScaled', 'noise1 distortion color shape dissolve'),
    ('vfx_particle_blend_fog_lit_flow', 1): ('FlowOne<0> NoiseOneScaled', 'distortion noise1 color shape dissolve'),
    ('vfx_particle_blend_fog_lit_flow', 3): ('FlowOne<3> NoiseOneScaled', 'distortion noise1 color shape dissolve'),
    ('particle_blend_uber_lit_emissive', 2): ('DistortionOff NoiseOne', 'noise1 emissive color shape dissolve'),
    ('particle_blend_uber_lit_emissive', 3): ('DistortionMapped NoiseOne',
                                              'distortion noise1 emissive color shape dissolve'),
    ('particle_blend_uber_lit_emissive', 5): ('DistortionMapped NoiseTwo',
                                              'distortion noise1 emissive noise2 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_nearMask', 8): ('DistortionOff NoiseTwo', 'noise1 noise2 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_nearMask', 10): ('DistortionMapped NoiseTwo',
                                                   'distortion noise1 noise2 color shape dissolve'),
    ('particle_blend_uber_lit_additiveNoise', 0): ('DistortionOff NoiseMax', 'noise1 noise2 color shape dissolve'),
    ('particle_blend_uber_lit_additiveNoise', 1): ('DistortionMapped NoiseMax',
                                                   'distortion noise1 noise2 color shape dissolve'),
    ('GENERATED_IGC_Be_vfx_particle_blend_uber_lit_Default_Medium_Base_946229', 2): (
        'DistortionOff NoiseProduct', 'noise1 noise2 color shape dissolve'),
    ('eoverfelt_test_particle_blend_uber_lit_screenSpaceAvailable', 5): (
        'DistortionNearPlayer NoiseTwo', 'distortion noise1 noise2 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_reactiveDistortion', 3): ('DistortionReactive NoiseOne',
                                                            'distortion noise1 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_reactiveDistortion', 5): ('DistortionReactive NoiseTwo',
                                                            'distortion noise1 noise2 color shape dissolve'),
    # Graphs of their own. fakeDoF's blurred shape is on D4_VFX_PAIR_shapeAlt; flowMap_lit's flow
    # map on D4_VFX_PAIR_distortion.
    ('environmentVFX_particle_blend_lit_fakeDoF', 0): ('FakeDoFForward<ShadeLit>', 'color shape dissolve shapeAlt'),
    ('vfx_particle_blend_flowMap_lit', 1): ('FlowMapForward<0,ShadeLit>', 'distortion noise1 color shape dissolve'),
    ('vfx_particle_blend_flowMap_lit', 2): ('FlowMapForward<1,ShadeLit>',
                                            'distortion noise1 noise2 color shape dissolve'),
    ('vfx_particle_blend_uber_lit_fakeReflection', 0): ('FakeReflectionForward<DistortionOff,NoiseNone,BackTinted>',
                                                        'normal color shape reflection dissolve'),
    ('vfx_particle_blend_uber_lit_fakeReflection', 1): (
        'FakeReflectionForward<DistortionMapped,NoiseNone,BackTinted>', 'normal distortion color shape reflection dissolve'),
    ('vfx_particle_blend_uber_lit_fakeReflection', 2): ('FakeReflectionForward<DistortionOff,NoiseOne,BackTinted>',
                                                        'normal noise1 color shape reflection dissolve'),
    ('vfx_particle_blend_uber_lit_fakeReflection', 3): (
        'FakeReflectionForward<DistortionMapped,NoiseOne,BackTinted>',
        'normal distortion noise1 color shape reflection dissolve'),
    ('vfx_particle_blend_uber_lit_fakeReflection', 5): (
        'FakeReflectionForward<DistortionMapped,NoiseTwo,BackTinted>',
        'normal distortion noise1 noise2 color shape reflection dissolve'),
}

#: The fake reflection's siblings, which share its programs.
_LIT_VARIANT_FAKE_REFLECTION = ('vfx_particle_blend_uber_lit_fakeReflection_noAA',
                                'vfx_particle_blend_uber_lit_fakeReflection_noDOF',
                                'IGC_vfx_particle_blend_uber_lit_fakeReflection_noDOF_noAA')

#: The samplers' registers by shader, where they are not the forward particle's.
_LIT_VARIANT_SAMPLERS = {
    'particle_blend_uber_lit_emissive': ['D4_S_rampSampler=s0', 'D4_S_emissiveMaskSampler=s1',
                                         'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
                                         'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'],
    'vfx_particle_blend_flowMap_lit': ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                                       'D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'],
    'vfx_particle_blend_uber_lit_fakeReflection': ['D4_S_rampSampler=s0', 'D4_S_material=s1',
                                                   'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
                                                   'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'],
}


@forward_translator(*sorted({shader for shader, _ in _LIT_VARIANT_PS}), *_LIT_VARIANT_FAKE_REFLECTION)
def _lit_variant_ps(slot):
    r = slot['retail'][0]
    shader = 'vfx_particle_blend_uber_lit_fakeReflection' if r['shader'] in _LIT_VARIANT_FAKE_REFLECTION else r['shader']
    parts, pairs = _LIT_VARIANT_PS[(shader, r['perm'])]
    if ' ' in parts:  # VfxParticleVariantForward's distortion and noise; its dissolve and form follow
        parts = 'VariantForward<%s>' % ','.join(parts.split() + ['DissolveOn' if 94 in r['textures'] else 'DissolveOff'] +
                                                _LIT_VARIANT_FORMS[shader].split())
    graph = re.sub(r'\b([A-Z]\w*)', r'VfxParticle\1', parts).replace(',', ', ')
    names = pairs.split()
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 1))
    samplers = _LIT_VARIANT_SAMPLERS.get(shader, ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1',
                                                  'D4_S_vfxShapeSampler=s2', 'D4_S_vfxNoiseSampler=s3'])
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


# ---- V5 round 2 (fork E) ----
# The unlit uber particle's variants and the unique particles on their programs: vertex programs
# on roots/vfx/particle_vs.slang (graphs/vertex/vfx/particle_unlit_variants.slang), pixel programs
# on roots/vfx/particle_ps.slang (graphs/vfx/particle_unlit_variants.slang). `_flow` runs the lit
# `_flow`'s graph (fork F) unlit.

_UNLIT_VARIANT_FOG_VOLUME = ('vfx_particle_blend_uber_unlit_emissive', 'vfx_particle_blend_uber_unlit_emissive_noDOF')
_UNLIT_VARIANT_VS = _UNLIT_VARIANT_FOG_VOLUME + (
    'vfx_particle_blend_uber_unlit_nearMask_noAA', 'vfx_particle_blend_uber_unlit_flow',
    'DEPRECATED_particle_blend_uber_unlit_color_alpha_noise1_dissolve_dist1',
    'vfx_particle_unique_blend_lightning_noAA', 'vfx_particle_unique_blend_lightning_noAA_noDOF',
    'vfx_particle_unique_blend_lightning_noAA_twoSided',
    'vfx_particle_blend_unique_unlit_spiritRealm_chromaticAberration',
    'vfx_particle_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration')


def _unlit_variant_sets(slot: dict) -> int:
    """The UV sets the program reads off the record (TEXCOORD0 on)."""
    reads = {(t[0], t[1]) for t in slot['measured']['streams'] if t[4]}
    sets = sum(('TEXCOORD', k) in reads for k in range(8))
    assert all(('TEXCOORD', k) in reads for k in range(sets)), slot['slot']
    return sets


@vertex_translator(*_UNLIT_VARIANT_VS)
def _unlit_variant_vs(slot):
    shaders = {r['shader'] for r in slot['retail']}
    light = 'VfxParticleUnlitFogVolume' if shaders <= set(_UNLIT_VARIANT_FOG_VOLUME) else 'VfxParticleUnlit'
    return 'vfx_particle_vs_main', ['VfxParticleSetsUvs<%d>' % _unlit_variant_sets(slot), light]


# The polar `_chromaticAberration`'s vertex programs are the polar particle's.
vertex_translator('vfx_particle_blend_uber_unlit_polar_chromaticAberration')(
    lambda slot: _particle_polar_vs(slot, 'VfxParticleUnlit'))

_UNLIT_VARIANT_ORDER = 'distortion noise1 noise2 color shape dissolve'
_UNLIT_VARIANT_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2',
                           'D4_S_vfxNoiseSampler=s3']
_UNLIT_EMISSIVE_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                            'D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']
_UNLIT_EMISSIVE = ('VfxParticleAlphaPlain', 'VfxParticleRecolorFirstDye', 'VfxUnlitShadeEmissive<%(D)s>',
                   'distortion noise1 emissive noise2 color shape dissolve', _UNLIT_EMISSIVE_SAMPLERS)
#: Each variant on the lit variants' graph (VfxParticleVariantForward): its alpha, recolour and
#: light, its UV pairs in the order they are packed from TEXCOORD7, and its samplers.
_UNLIT_VARIANT_PS = {
    'vfx_particle_blend_uber_unlit_emissive': _UNLIT_EMISSIVE,
    'vfx_particle_blend_uber_unlit_emissive_noDOF': _UNLIT_EMISSIVE,
    'vfx_particle_blend_uber_unlit_nearMask_noAA': ('VfxParticleAlphaNearMask', 'VfxParticleRecolorUber',
                                                    'VfxParticleShadeUnlit', _UNLIT_VARIANT_ORDER, _UNLIT_VARIANT_SAMPLERS),
    'IGC_particle_blend_uber_unlit_alphaPower': ('VfxParticleAlphaPlain', 'VfxParticleRecolorUber', 'VfxParticleShadeUnlit',
                                                 _UNLIT_VARIANT_ORDER, _UNLIT_VARIANT_SAMPLERS),
    'vfx_particle_blend_uber_unlit_flow': ('VfxParticleAlphaKeepFirst', 'VfxParticleRecolorUber', 'VfxParticleShadeUnlit',
                                           _UNLIT_VARIANT_ORDER, _UNLIT_VARIANT_SAMPLERS),
    'DEPRECATED_particle_blend_uber_unlit_color_alpha_noise1_dissolve_dist1': (
        'VfxParticleAlphaKeepFirst', 'VfxParticleRecolorFirstDye', 'VfxParticleShadeUnlit', _UNLIT_VARIANT_ORDER,
        _UNLIT_VARIANT_SAMPLERS),
}
#: `_flow`'s distortion is its flow map's UV less a pair's: by permutation, which.
_UNLIT_FLOW_BASE = {1: 'distortion', 3: 'shape'}


@forward_translator(*_UNLIT_VARIANT_PS)
def _unlit_variant_ps(slot):
    r = slot['retail'][0]
    textures = r['textures']
    alpha, recolor, light, order, samplers = _UNLIT_VARIANT_PS[r['shader']]
    maps = dict(_VFX_GBUFFER_PAIR_MAPS, dissolve=94)
    names = [n for n in order.split() if maps.get(n, 0) in textures or n not in maps]
    distortion = 'VfxParticleDistortionMapped' if 105 in textures else 'VfxParticleDistortionOff'
    if r['shader'] == 'vfx_particle_blend_uber_unlit_flow' and 105 in textures:
        if r['perm'] not in _UNLIT_FLOW_BASE:
            return None
        distortion = 'VfxParticleFlowOne<%d>' % names.index(_UNLIT_FLOW_BASE[r['perm']])
    # These two have no Shape Mask Color Gradient Influence: noise 1 scales their gradient's shape.
    scaled = r['shader'] in ('vfx_particle_blend_uber_unlit_flow',
                             'DEPRECATED_particle_blend_uber_unlit_color_alpha_noise1_dissolve_dist1')
    noise = ('VfxParticleNoiseTwo' if 98 in textures else 'VfxParticleNoiseNone' if 97 not in textures else
             'VfxParticleNoiseOneScaled' if scaled else 'VfxParticleNoiseOne')
    graph = 'VfxParticleVariantForward<%s, %s, %s, %s, %s, %s>' % (
        distortion, noise, 'VfxParticleDissolveOn' if 94 in textures else 'VfxParticleDissolveOff', alpha, recolor,
        light % {'D': distortion})
    # `_alphaPower` runs on the polar particle's vertex programs: the corner sits before its values.
    polar = r['shader'] == 'IGC_particle_blend_uber_unlit_alphaPower'
    if polar:
        graph = 'VfxUnlitAlphaPowered<%s>' % graph
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + polar + 1))
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


# `_UI` (graphs/vfx/particle_ui.slang): its vertex programs are the polar particle's on a root that
# passes no fog (roots/vfx/particle_unfogged_vs.slang); its pixel programs grade their light
# through the colour table texture 232 holds.
TEXTURE_ROLES[232] = 'uiColorTable'
vertex_translator('vfx_particle_blend_uber_unlit_UI')(
    lambda slot: ('vfx_particle_unfogged_vs_main', ['VfxParticlePolarUvs<%d>' % _unlit_variant_sets(slot),
                                                    'VfxParticleUnlit']))


@forward_translator('vfx_particle_blend_uber_unlit_UI')
def _unlit_ui_ps(slot):
    textures = slot['retail'][0]['textures']
    maps = dict(_VFX_GBUFFER_PAIR_MAPS, dissolve=94)
    names = [n for n in _UNLIT_VARIANT_ORDER.split() if maps.get(n, 0) in textures or n not in maps]
    graph = 'VfxParticleUiForward<%s, %s, %s>' % (
        'VfxParticleDistortionMapped' if 105 in textures else 'VfxParticleDistortionOff',
        'VfxParticleNoiseTwo' if 98 in textures else 'VfxParticleNoiseOne' if 97 in textures else 'VfxParticleNoiseNone',
        'VfxParticleDissolveOn' if 94 in textures else 'VfxParticleDissolveOff')
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 2))
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            defines + ['D4_S_point=s0', 'D4_S_uiColorTableSampler=s1', 'D4_S_vfxShapeSampler=s2',
                       'D4_S_vfxNoiseSampler=s3'])


# The unique particles (graphs/vfx/particle_unique_unlit.slang).
forward_translator('vfx_particle_unique_blend_lightning_noAA', 'vfx_particle_unique_blend_lightning_noAA_noDOF',
                   'vfx_particle_unique_blend_lightning_noAA_twoSided')(
    lambda slot: ('vfx_forward_ps_main', ['VfxParticleLightningForward', alpha_test(slot)],
                  ['D4_VFX_PAIR_distortion=0', 'D4_VFX_PAIR_bolt=1', 'D4_VFX_PAIR_dissolve=2', 'D4_VFX_FRESNEL=10',
                   'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_gradientSampler=s3',
                   'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']))

_ABERRATED_MAPS = dict(_VFX_GBUFFER_PAIR_MAPS, aberration=107, dissolve=94)


@forward_translator('vfx_particle_blend_unique_unlit_spiritRealm_chromaticAberration',
                    'vfx_particle_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration')
def _spirit_realm_ps(slot):
    textures = slot['retail'][0]['textures']
    order = 'distortion noise1 noise2 aberration color shape dissolve'
    names = [n for n in order.split() if _ABERRATED_MAPS.get(n, 0) in textures or n not in _ABERRATED_MAPS]
    graph = 'VfxParticleSpiritRealmForward<%s, %s>' % (
        'VfxParticleDistortionMapped' if 105 in textures else 'VfxParticleDistortionOff',
        'VfxAberratedNoiseTwo' if 98 in textures else 'VfxAberratedNoiseOne<false>' if 97 in textures else
        'VfxAberratedNoiseNone')
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 1))
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + _UNLIT_VARIANT_SAMPLERS


# The polar `_chromaticAberration` and `_twoDissolve` (graphs/vfx/particle_polar_variants.slang):
# their UV pairs (the normal's packed, unread), the corner before the values; the polar samplers.
_POLAR_VARIANT_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                           'D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']
#: `_chromaticAberration`'s pairs by permutation.
_POLAR_ABERRATED_PAIRS = {
    2: 'noise1 aberration color normal shape dissolve',
    3: 'distortion noise1 aberration color normal shape dissolve',
    5: 'noise1 noise2 normal distortion color aberration shape dissolve',
}


@forward_translator('vfx_particle_blend_uber_unlit_polar_chromaticAberration')
def _polar_aberrated_ps(slot):
    r = slot['retail'][0]
    textures = r['textures']
    if r['perm'] not in _POLAR_ABERRATED_PAIRS or 97 not in textures:
        return None
    names = _POLAR_ABERRATED_PAIRS[r['perm']].split()
    graph = 'VfxParticlePolarAberratedForward<%s, %s>' % (
        'VfxParticleDistortionPolar' if 105 in textures else 'VfxParticleDistortionOff',
        'VfxAberratedPolarNoiseTwo' if 98 in textures else 'VfxAberratedPolarNoiseOne')
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 2))
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + _POLAR_VARIANT_SAMPLERS


# `_twoDissolve`'s second dissolve map is noise 2's texture; its pairs are the polar particle's,
# the second dissolve's in noise 2's place.
@forward_translator('vfx_particle_blend_uber_unlit_polar_twoDissolve')
def _polar_two_dissolve_ps(slot):
    textures = slot['retail'][0]['textures']
    if 97 not in textures:
        return None
    maps = dict(_VFX_GBUFFER_PAIR_MAPS, dissolve2=98)
    del maps['normal']
    names = [n for n in 'distortion noise1 dissolve2 color normal shape dissolve'.split()
             if maps.get(n, 0) in textures or n not in maps]
    graph = 'VfxParticlePolarTwoDissolveForward<%s, VfxParticlePolarNoiseOneShaped, %s>' % (
        'VfxParticleDistortionPolar' if 105 in textures else 'VfxParticleDistortionOff',
        'VfxPolarSecondDissolveOn' if 98 in textures else 'VfxPolarSecondDissolveOff')
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 2))
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + _POLAR_VARIANT_SAMPLERS


# ---- V5 round 2 (fork U) ----
# The unique particles (the candle, the low-health screen, the rain) and the flipbook blends:
# vertex programs on roots/vfx/particle_vs.slang and particle_unfogged_vs.slang
# (graphs/vertex/vfx/particle_unique.slang), pixel programs on roots/vfx/particle_ps.slang
# (graphs/vfx/particle_unique.slang).

_FLIPBOOK_UNLIT = ('particle_blend_flipbookBlend_unlit', 'particle_blend_flipbookBlend_unlit_noAA',
                   'particle_blend_flipbookBlend_unlit_noDOF', 'particle_blend_flipbookBlend_unlit_alphaSoftErode')


@vertex_translator('vfx_particle_blend_unique_simpleCandle', 'particle_blend_rainSimple_distanceMult',
                   'DEPRECATED_particle_blend_flipbook_lit')
def _unique_vs(slot):
    # Their UV sets with no fresnel; the old lit flipbook passes the record's second colour.
    shader = slot['retail'][0]['shader']
    sets = _unlit_variant_sets(slot)
    if shader == 'DEPRECATED_particle_blend_flipbook_lit':
        return 'vfx_particle_vs_main', ['VfxParticleSetsUvsWith<%d, VfxParticlePbrTail>' % sets,
                                        'VfxParticleLitFrontDimmed<false>']
    light = 'VfxParticleLitUnshadowed' if shader == 'particle_blend_rainSimple_distanceMult' else 'VfxParticleUnlit'
    return 'vfx_particle_vs_main', ['VfxParticleSetsUvsWith<%d, VfxParticleTailNoAux>' % sets, light]


# The low-health screen is a particle like any other, its record placed as the billboard's; it
# passes no fog.
vertex_translator('vfx_particle_blend_fullscreen_lowHealth')(
    lambda slot: ('vfx_particle_unfogged_vs_main', ['VfxParticleSetsUvs<%d>' % _unlit_variant_sets(slot),
                                                    'VfxParticleUnlit']))


@vertex_translator(*_FLIPBOOK_UNLIT, 'particle_blend_flipbookBlend_lit')
def _flipbook_vs(slot):
    # The flipbook is the shape's set, the one before the dissolve's; the lit form's local lights
    # are always soft.
    sets = _unlit_variant_sets(slot)
    lit = any(r['shader'] == 'particle_blend_flipbookBlend_lit' for r in slot['retail'])
    return 'vfx_particle_vs_main', ['VfxParticleFlipbookUvs<%d, %d>' % (sets, sets - 2),
                                    'VfxParticleLitFrontDimmed<true>' if lit else 'VfxParticleUnlit']


#: The flipbook blends' distortion and noise by permutation, then their UV pairs in the order they
#: are packed from TEXCOORD7 (graphs/vfx/particle_flipbook.slang).
_FLIPBOOK_PS = {
    2: ('DistortionOff NoiseOne', 'noise1 color shape dissolve'),
    3: ('DistortionUnscaled NoiseOne', 'distortion noise1 color shape dissolve'),
    5: ('DistortionUnscaled NoiseTwo', 'distortion noise1 noise2 color shape dissolve'),
}


@forward_translator(*_FLIPBOOK_UNLIT, 'particle_blend_flipbookBlend_lit')
def _flipbook_ps(slot):
    r = slot['retail'][0]
    parts, pairs = _FLIPBOOK_PS[r['perm']]
    erosion = 'ErosionSoft' if r['shader'].endswith('_alphaSoftErode') else 'ErosionNone'
    shade = 'ShadeLitWith<EmissionPlain,BackNone>' if r['shader'] == 'particle_blend_flipbookBlend_lit' else 'ShadeUnlit'
    parts = 'FlipbookForward<%s>' % ','.join(parts.split() + ['DissolveOn' if 94 in r['textures'] else 'DissolveOff',
                                                             erosion, shade])
    graph = re.sub(r'\b([A-Z]\w*)', r'VfxParticle\1', parts).replace(',', ', ')
    names = pairs.split()
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    # The frames and the next frame's UV sit between the pairs and the values.
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 3))
    samplers = ['D4_S_rampSampler=s0', 'D4_S_vfxShapeSampler=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3']
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


#: The candle's UV pairs by permutation (graphs/vfx/particle_unique.slang): 1 adds noise 1.
_CANDLE_PAIRS = {0: 'distortion distortion2 mask color shape', 1: 'distortion noise1 distortion2 mask color shape'}


@forward_translator('vfx_particle_blend_unique_simpleCandle')
def _candle_ps(slot):
    names = _CANDLE_PAIRS[slot['retail'][0]['perm']].split()
    graph = 'VfxParticleCandleForward<VfxParticleDistortionMasked, %s>' % (
        'VfxParticleNoiseOne' if 'noise1' in names else 'VfxParticleNoiseNone')
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 1))
    samplers = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
                'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


forward_translator('particle_blend_rainSimple_distanceMult')(
    lambda slot: ('vfx_forward_ps_main', ['VfxParticleRainForward<VfxParticleShadeLit>', alpha_test(slot)],
                  ['D4_VFX_PAIR_color=0', 'D4_VFX_PAIR_shape=1', 'D4_VFX_PAIR_dissolve=2', 'D4_VFX_FRESNEL=10',
                   'D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2',
                   'D4_S_vfxNoiseSampler=s3']))

forward_translator('DEPRECATED_particle_blend_flipbook_lit')(
    lambda slot: ('vfx_forward_ps_main',
                  ['VfxParticleOldFlipbookForward<VfxParticleShadeLitWith<VfxParticleEmissionPlain, VfxParticleBackNone> >',
                   alpha_test(slot)],
                  ['D4_VFX_PAIR_distortion=0', 'D4_VFX_PAIR_shape=1', 'D4_VFX_PAIR_mask=2', 'D4_VFX_FRESNEL=10',
                   'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_gradientSampler=s3',
                   'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']))


@forward_translator('vfx_particle_blend_fullscreen_lowHealth')
def _low_health_ps(slot):
    # Permutations 8-11: noise 1, then the distortion (9, 11) and noise 2 (10, 11). The alpha
    # reads the dissolve again through its own sampler (dissolveSampler).
    textures = slot['retail'][0]['textures']
    names = (['distortion'] if 105 in textures else []) + ['noise1'] + (['noise2'] if 98 in textures else []) + [
        'color', 'shape', 'dissolve']
    graph = 'VfxParticleLowHealthForward<%s, VfxParticleNoiseScreen<%s> >' % (
        'VfxParticleDistortionMapped' if 105 in textures else 'VfxParticleDistortionOff',
        'true' if 98 in textures else 'false')
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 1))
    samplers = ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2', 'D4_S_vfxNoiseSampler=s3',
                'D4_S_dissolveSampler=s5']
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


# ---- V5 round 2 (fork D) ----
# The old particles (`DEPRECATED_particle_*`): vertex programs on roots/vfx/particle_vs.slang and
# particle_unfogged_vs.slang (graphs/vertex/vfx/particle_legacy.slang), pixel programs on
# roots/vfx/particle_ps.slang (graphs/vfx/particle_legacy.slang, graphs/vfx/particle_moon.slang).

_LEGACY_LIT = 'VfxParticleLitFrontDimmed<false>'
#: Each old particle's vertex program: whether it passes the fog, the tail after its UV sets (the
#: record's second colour, gamma-decoded) and its light.
_LEGACY_VS = {
    'DEPRECATED_particle_add_depth': (False, 'VfxParticleTailNoAux', 'VfxParticleUnlit'),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_uvDist2x_noLight': (False, 'VfxParticlePbrTail', 'VfxParticleUnlit'),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_aMask': (False, 'VfxParticlePbrTail', 'VfxParticleLitFrontNoVolume'),
    'DEPRECATED_particle_add_trans_cGrad': (True, 'VfxParticlePbrTail', 'VfxParticleUnlit'),
    'DEPRECATED_particle_blend_uber_unlit_moon': (True, 'VfxParticlePbrTail', 'VfxParticleUnlit'),
    'DEPRECATED_particle_add_trans_cGrad_fresnel': (True, 'VfxParticlePbrTail', _LEGACY_LIT),
    'DEPRECATED_particle_blend_trans_cGrad_aGrad': (True, 'VfxParticlePbrTail', _LEGACY_LIT),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_aGrad_uvDist2xFogged': (True, 'VfxParticlePbrTail', _LEGACY_LIT),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_uvDist2x': (True, 'VfxParticlePbrTail', _LEGACY_LIT),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_aMorphMask': (True, 'VfxParticlePbrTail', _LEGACY_LIT),
    'DEPRECATED_particle_blend_uber_lit_moon': (True, 'VfxParticlePbrTail', _LEGACY_LIT),
}


#: The unfogged lit form binds its light's samplers where the fog volumes' would sit.
_LEGACY_VS_SAMPLERS = {'DEPRECATED_particle_blend_trans_am2x_cGrad_aMask': ['D4_S_pass2=s0', 'D4_S_passShadow=s1']}


@vertex_translator(*_LEGACY_VS)
def _legacy_vs(slot):
    shader = slot['retail'][0]['shader']
    fogged, tail, light = _LEGACY_VS[shader]
    return ('vfx_particle_vs_main' if fogged else 'vfx_particle_unfogged_vs_main',
            ['VfxParticleSetsUvsWith<%d, %s>' % (_unlit_variant_sets(slot), tail), light],
            _LEGACY_VS_SAMPLERS.get(shader, []))


# The old uber's lit `_noise1_dissolve` passes the auxiliary alpha as the forward particle does;
# `_add_uber_unfogged` is the V3 uber's vertex program with no fog.
vertex_translator('DEPRECATED_particle_blend_uber_lit_color_alpha_noise1_dissolve')(
    lambda slot: ('vfx_particle_vs_main', ['VfxParticleSetsUvs<%d>' % _unlit_variant_sets(slot), _LEGACY_LIT]))
vertex_translator('DEPRECATED_particle_add_uber_unfogged')(
    lambda slot: ('vfx_particle_unfogged_vs_main', [_particle_uvs(slot), 'VfxParticleUnlit']))

_LEGACY_SHAPE_SAMPLERS = ['D4_S_exposureSampler=s0', 'D4_S_vfxShapeSampler=s1', 'D4_S_vfxNoiseSampler=s2',
                          'D4_S_pass4=s3']
_LEGACY_DISTORTED_SAMPLERS = ['D4_S_exposureSampler=s0', 'D4_S_gradientSampler=s1', 'D4_S_vfxNoiseSampler=s2',
                              'D4_S_pass4=s3']
_LEGACY_UBER_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxNoiseSampler=s2', 'D4_S_pass4=s3']
_MOON_LIT = 'VfxParticleShadeLitWith<VfxParticleEmissionFixed, VfxParticleBackNone>'
_MOON_UNLIT = 'VfxParticleShadeUnlitWith<VfxParticleEmissionFixed, true>'
#: Each old particle's pixel graph (by shader, or by shader and permutation), its UV pairs in the
#: order they are packed from TEXCOORD7 (the values follow them), and its samplers.
_LEGACY_PS = {
    'DEPRECATED_particle_add_depth': (
        'VfxLegacyDepthForward', 'shape', ['D4_S_exposureSampler=s0', 'D4_S_vfxShapeSampler=s1', 'D4_S_pass4=s2']),
    'DEPRECATED_particle_blend_trans_cGrad_aGrad': (
        'VfxLegacyGradientForward', 'shape',
        ['D4_S_vfxShapeSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_gradientSampler=s2', 'D4_S_pass4=s3']),
    'DEPRECATED_particle_add_trans_cGrad_fresnel': (
        'VfxLegacyFresnelForward', 'shape', ['D4_S_vfxShapeSampler=s0', 'D4_S_pass4=s1']),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_aMask': (
        'VfxLegacyMaskForward', 'noise1 noise2 shape', _LEGACY_SHAPE_SAMPLERS),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_aMorphMask': (
        'VfxLegacyMorphForward', 'noise1 noise2 shape shapeAlt', _LEGACY_SHAPE_SAMPLERS),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_uvDist2x': (
        'VfxLegacyDistortedForward<VfxLegacyFormUvDist2x, true, VfxLegacyShade<true, true> >',
        'distortion distortion2 noise1 shape noise2', _LEGACY_DISTORTED_SAMPLERS),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_uvDist2x_noLight': (
        'VfxLegacyDistortedForward<VfxLegacyFormUvDist2x, false, VfxLegacyShade<false, false> >',
        'distortion distortion2 noise1 shape noise2', _LEGACY_DISTORTED_SAMPLERS),
    'DEPRECATED_particle_blend_trans_am2x_cGrad_aGrad_uvDist2xFogged': (
        'VfxLegacyDistortedForward<VfxLegacyFormFogged, false, VfxLegacyShade<true, true> >',
        'distortion noise1 distortion2 noise2 shape', _LEGACY_DISTORTED_SAMPLERS),
    'DEPRECATED_particle_add_trans_cGrad': (
        'VfxLegacyAddForward', 'shape',
        ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2', 'D4_S_pass4=s3']),
    ('DEPRECATED_particle_blend_uber_unlit_moon', 2): (
        'VfxParticleMoonForward<VfxParticleDistortionOff, VfxClampedNoiseOne, VfxMoonGradientDissolved, %s>' % _MOON_UNLIT,
        'noise1 color shape', _LEGACY_UBER_SAMPLERS),
    ('DEPRECATED_particle_blend_uber_unlit_moon', 15): (
        'VfxParticleMoonForward<VfxParticleDistortionMapped, VfxClampedNoiseOne, VfxMoonGradientFaded, %s>' % _MOON_UNLIT,
        'distortion noise1 color shape', _LEGACY_UBER_SAMPLERS),
    ('DEPRECATED_particle_blend_uber_lit_moon', 17): (
        'VfxParticleMoonForward<VfxParticleDistortionMapped, VfxClampedNoiseTwo, VfxMoonGradientFaded, %s>' % _MOON_LIT,
        'distortion noise1 noise2 color shape', _LEGACY_UBER_SAMPLERS),
    ('DEPRECATED_particle_blend_uber_lit_color_alpha_noise1_dissolve', 0): (
        'VfxParticleClampedDissolveForward<VfxClampedNoiseOneScaled, '
        'VfxParticleShadeLitWith<VfxParticleEmissionPlain, VfxParticleBackNone> >',
        'noise1 color shape dissolve', _LEGACY_UBER_SAMPLERS),
    # V3's uber (graphs/vfx/particle.slang) unlit with no fog, on its samplers.
    ('DEPRECATED_particle_add_uber_unfogged', 8): (
        'VfxParticleForward<VfxParticleDistortionOff, VfxParticleNoiseOne, VfxParticleDissolveOn, '
        'VfxParticleShadeUnlitWith<VfxParticleEmissionPlain, false> >',
        'noise1 color shape dissolve',
        ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2', 'D4_S_vfxNoiseSampler=s3']),
}


@forward_translator(*sorted({k if isinstance(k, str) else k[0] for k in _LEGACY_PS}))
def _legacy_ps(slot):
    r = slot['retail'][0]
    form = _LEGACY_PS.get(r['shader']) or _LEGACY_PS.get((r['shader'], r['perm']))
    if form is None:
        return None
    graph, pairs, samplers = form
    names = pairs.split()
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (7 + (len(names) + 1) // 2 + 1))
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


# ---- V5 round 2 (fork T2) ----
# The chromatic-aberration trail (graphs/vfx/trail_aberrated.slang): its vertex programs are the
# lit trail's pairs with the vertex fresnel after them (the colour's twice, the alpha's, the
# emissive's), its pixel programs a VFX actor's colour and glow on the trail's three-tap noise.

_ABERRATED_TRAIL = 'vfx_ropeOrTrail_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration'
_VFX_LIT_TRAIL_VS_PAIRS.update({
    (_ABERRATED_TRAIL, 0): '0 1 2 3 4 5 6 7 6p 8',
    (_ABERRATED_TRAIL, 1): '0 1 2 3 4 5 6 7 8 7p 9',
})


@vertex_translator(_ABERRATED_TRAIL)
def _aberrated_trail_vs(slot):
    entry, (uvs,) = _lit_trail_vs(slot)
    count = int(uvs[uvs.index('<') + 1:uvs.index(',')])
    return entry, ['ActorFresnelAtUvs<%s, VfxActorRestSpace, VfxFresnelColorAlphaEmissive, %d>'
                   % (uvs, 8 + (count + 1) // 2)]


#: The aberrated trail's pixel pairs by permutation; the vertex fresnel follows them.
_ABERRATED_TRAIL_PAIRS = {
    0: 'noise1 distortion mask distortion2 color aberration shape colorMask shapeAlt dissolve',
    1: 'noise1 noise2 distortion mask distortion2 aberration color shape colorMask shapeAlt dissolve',
}


@forward_translator(_ABERRATED_TRAIL)
def _aberrated_trail_ps(slot):
    perm = slot['retail'][0]['perm']
    if perm not in _ABERRATED_TRAIL_PAIRS:
        return None
    names = _ABERRATED_TRAIL_PAIRS[perm].split()
    graph = 'VfxTrailAberratedForward<%s>' % ('VfxTrailAberratedNoiseTwo' if perm & 1 else 'VfxTrailAberratedNoiseOne')
    defines = ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)]
    defines.append('D4_VFX_FRESNEL=%d' % (8 + (len(names) + 1) // 2))
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + _POLAR_VARIANT_SAMPLERS


# The world-space trail along a flow map (graphs/vfx/trail_world_flow.slang): the world-space
# trail's sets (_VFX_WORLD_TRAIL_SETS), the flow map on the distortion's; the shape map takes the
# world's UV too, and the depth is read.
_FLOW_WORLD_TRAIL = 'vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex_flowmap'
_FLOW_WORLD_TRAIL_SETS = {15: 'dissolve 0 13 normal 2 1 roughness 5 3 noise1 6 4 mask 8 7 distortion 10 9 shape 12 11'}


@forward_translator(_FLOW_WORLD_TRAIL)
def _flow_world_trail_ps(slot):
    perm = slot['retail'][0]['perm']
    words = _FLOW_WORLD_TRAIL_SETS.get(perm, '').split()
    if not words:
        return None
    sets = {words[k]: (int(words[k + 1]), int(words[k + 2])) for k in range(0, len(words), 3)}
    codes = _VFX_WORLD_TRAIL_VS_PAIRS[(_FLOW_WORLD_TRAIL, perm)].split()
    defines = _pair_defines(sets) + ['D4_VFX_WORLD_AT=%d' % (8 + (len(codes) + 1) // 2)]
    defines += ['D4_VFX_WORLD_%s=%d' % (name, int(codes[base].rstrip('p'))) for name, (_, base) in sets.items()
                if name != 'distortion']
    samplers = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4',
                'D4_S_gradientSampler=s5', 'D4_S_vfxNoiseSampler=s6', 'D4_S_passShadow=s7', 'D4_S_pass4=s8']
    return 'vfx_forward_ps_main', ['VfxTrailWorldFlowForward', alpha_test(slot)], defines + samplers


# ---- V5 round 3 (fork A) ----
# The lit uber's model surfaces (graphs/vfx/actor_blend_lit.slang, lit per pixel by
# nodes/vfx/pixel_lighting.slang) under roots/vfx/particle_ps.slang. Their vertex programs are
# the unlit uber's (V3), which pack the normal map's set first.

_VFX_BLEND_LIT_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
                           'D4_S_pass2=s4', 'D4_S_vfxShapeSampler=s5', 'D4_S_vfxNoiseSampler=s6',
                           'D4_S_passShadow=s7', 'D4_S_pass4=s8']


def _with_normal(table):
    return {perm: dict(sets, normal=0) for perm, sets in table.items()}


#: The plain forms' sets with the normal's, by the permutation of `_dissolveEdge` and `_nearMask`
#: (0..3 for the plain form's 0, 3, 6, 9).
_VFX_BLEND_LIT_EDGE_SETS = {p: _with_normal(_VFX_BLEND_UV_SETS)[q] for p, q in enumerate((0, 3, 6, 9))}

#: Each form's UV sets by permutation (None: as the maps present pack them, vfx_uv_defines), the
#: vertex fresnel's lanes, the roughness and metal, which back faces turn the normal, and what it
#: lays along the alpha.
_VFX_BLEND_LIT_FORMS = {
    '': (_with_normal(_VFX_BLEND_UV_SETS), 'VfxFormAlphaTest', 'VfxPbrMaterial', 'VfxLitFacingTwoSided', 'VfxBlendLitPlain'),
    '_instanced': (_with_normal(_VFX_BLEND_UV_SETS), 'VfxFormAlphaTest', 'VfxPbrMaterial', 'VfxLitFacingTwoSided',
                   'VfxBlendLitPlain'),
    '_pbrTex': (None, 'VfxFormAlphaTest', 'VfxPbrMapped', 'VfxLitFacingTwoSided', 'VfxBlendLitPlain'),
    '_pbrTex_skinEnabled': (None, 'VfxFormAlphaTest', 'VfxPbrMapped', 'VfxLitFacingTwoSided', 'VfxBlendLitPlain'),
    '_vertexAnim': (_with_normal(_VFX_BLEND_ANIM_UV_SETS), 'VfxFormAlphaTest', 'VfxPbrConstant', 'VfxLitFacingTwoSided',
                    'VfxBlendLitPlain'),
    '_vertexAnim_skinEnabled': (_VFX_ANIM_UV_SETS, 'VfxFormVertexAnim', 'VfxPbrConstant', 'VfxLitFacingTwoSided',
                                'VfxBlendLitPlain'),
    '_vertexAnim_skinEnabled_twoSided_noDOF': (_VFX_ANIM_UV_SETS, 'VfxFormVertexAnim', 'VfxPbrConstant',
                                               'VfxLitFacingAlways', 'VfxBlendLitPlain'),
    '_vertexAnim_instanced': ({0: _VFX_ANIM_UV_SETS[0], 1: _VFX_ANIM_UV_SETS[3]}, 'VfxFormVertexAnim', 'VfxPbrConstant',
                              'VfxLitFacingTwoSided', 'VfxBlendLitPlain'),
    '_dissolveEdge': (_VFX_BLEND_LIT_EDGE_SETS, 'VfxFormAlphaTest', 'VfxPbrMaterial', 'VfxLitFacingTwoSided',
                      'VfxBlendLitDissolveEdge'),
    '_nearMask': (_VFX_BLEND_LIT_EDGE_SETS, 'VfxFormAlphaTest', 'VfxPbrMaterial', 'VfxLitFacingTwoSided',
                  'VfxBlendLitNearMask'),
    '_vertexAnim_noUVDist': ({0: dict(normal=0, noise1=1, noise2=2, mask=7, color=8, shape=9, colorMask=11, dissolve=13)},
                             'VfxFormVertexAnim', 'VfxPbrConstant', 'VfxLitFacingNone', 'VfxBlendLitNoUvDist'),
}


#: The lit uber's unique shaders, as _VFX_BLEND_LIT_FORMS.
_VFX_BLEND_LIT_UNIQUE = {
    'vfx_actor_blend_unique_waterfall': ({3: _VFX_ANIM_UV_SETS[3]}, 'VfxFormVertexAnim', 'VfxPbrConstant',
                                         'VfxLitFacingTwoSided', 'VfxBlendLitWaterfall'),
    'vfx_actor_unique_blend_pbr_lit_vertexAnim_clampNoise_emissiveFresnel': (
        {p: _with_normal(_VFX_BLEND_ANIM_UV_SETS)[p + 2] for p in (0, 1)}, 'VfxFormFresnelAlpha', 'VfxPbrConstant',
        'VfxLitFacingTwoSided', 'VfxBlendLitEmissiveFresnel'),
    'vfx_actor_unique_townPortal_windMesh': (
        {0: dict(normal=0, roughness=1, noise1=2, metal=3, mask=4, distortion=5, distortion2=6, color=7, shape=8,
                 colorMask=9, shapeAlt=10, dissolve=11),
         3: dict(normal=0, roughness=1, noise1=2, noise2=3, metal=4, mask=5, distortion=6, distortion2=7, color=8, shape=9,
                 colorMask=10, shapeAlt=11, dissolve=12)},
        'VfxFormVertexAnim', 'VfxPbrMapped', 'VfxLitFacingAlways', 'VfxBlendLitUnmovedNormal'),
    'DEPRECATED_vfx_actor_transparent_uber_pbr_skinEnabled_lit_cylindricalUV': (
        {3: dict(roughness=2, metal=3, mask=4, distortion=5, distortion2=6, color=7, shape=8, colorMask=9, shapeAlt=10,
                 dissolve=11)},
        'VfxFormVertexAnim', 'VfxPbrMapped', 'VfxLitFacingNone', 'VfxBlendLitCylinder'),
    'mm_vfx_actor_blend_alphaSwipe_uber_lit_pbr_vertexAnim_skinEnabled': (
        {3: dict(noise1=0, noise2=1, distortion=6, distortion2=7, color=8, shape=9, shapeAlt=12, normal=13, swipe=14, mask=15,
                 colorMask=16, dissolve=17)},
        'VfxFormVertexAnim', 'VfxPbrConstant', 'VfxLitFacingAlways', 'VfxBlendLitAlphaSwipe'),
}
#: The forms whose actor and noise their maps do not tell: the cylindrical form's TEXCOORD7 is
#: its object point, its values the skinned actor's.
_VFX_BLEND_LIT_ACTOR_NOISE = {
    'DEPRECATED_vfx_actor_transparent_uber_pbr_skinEnabled_lit_cylindricalUV': ('VfxActorSkinned', 'VfxNoiseCylinder'),
}
#: The waterfall's samplers: the blue noise's point sampler at s3 moves the frame's up one.
_VFX_BLEND_LIT_SAMPLERS_POINT = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
                                 'D4_S_pass1=s4', 'D4_S_pass2=s5', 'D4_S_vfxShapeSampler=s6', 'D4_S_vfxNoiseSampler=s7',
                                 'D4_S_passShadow=s8', 'D4_S_pass4=s9']


def _vfx_blend_lit_graph(slot, form, samplers=_VFX_BLEND_LIT_SAMPLERS):
    """The lit uber's spec for form @p form (a _VFX_BLEND_LIT_FORMS entry): its policies, sets and
    samplers."""
    r = slot['retail'][0]
    table, *policies = form
    if table is None:
        defines = vfx_uv_defines(slot)
    else:
        sets = table.get(r['perm'])
        if sets is None:
            return None
        defines = vfx_pairs(sets, slot)
    actor, noise, distortion = vfx_actor_policies(slot)
    actor, noise = _VFX_BLEND_LIT_ACTOR_NOISE.get(r['shader'], (actor, noise))
    distortion = 'VfxDistortionTwoMaps' if 106 in r['textures'] else distortion
    return ('vfx_forward_ps_main', ['VfxActorBlendLit<%s>' % ', '.join([actor, noise, distortion] + policies),
                                    alpha_test(slot)], defines + samplers)


@forward_translator(*('vfx_actor_blend_uber_lit_pbr' + form for form in _VFX_BLEND_LIT_FORMS))
def _vfx_blend_lit_ps(slot):
    form = slot['retail'][0]['shader'][len('vfx_actor_blend_uber_lit_pbr'):]
    return _vfx_blend_lit_graph(slot, _VFX_BLEND_LIT_FORMS[form])


@forward_translator(*_VFX_BLEND_LIT_UNIQUE)
def _vfx_blend_lit_unique_ps(slot):
    shader = slot['retail'][0]['shader']
    return _vfx_blend_lit_graph(slot, _VFX_BLEND_LIT_UNIQUE[shader],
                                _VFX_BLEND_LIT_SAMPLERS_POINT if shader.endswith('_waterfall') else _VFX_BLEND_LIT_SAMPLERS)


# The twoUVs forms (graphs/vfx/actor_blend_two_uvs.slang): each map on its own pair of sets,
# the dissolve's through its CBMatTex transform.
@forward_translator('vfx_actor_blend_uber_unlit_twoUVs')
def _vfx_blend_two_uvs_ps(slot):
    return ('vfx_forward_ps_main', ['VfxActorBlendTwoUvs<VfxBlendFogPlain>', alpha_test(slot)],
            ['D4_MATTEX_VFX_DISSOLVE=%d' % mattex_row(slot), 'D4_S_rampSampler=s0', 'D4_S_material=s1',
             'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


forward_translator('vfx_actor_blend_uber_lit_pbr_twoUVs')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorBlendTwoUvsLit', alpha_test(slot)],
    ['D4_MATTEX_VFX_DISSOLVE=%d' % mattex_row(slot)] + _VFX_BLEND_LIT_SAMPLERS))


# ---- V5 round 3 (fork B) ----
# The unlit uber's skinned and other forms, and the simple-lit uber (graphs/vfx/actor_blend*.slang).

#: The skinned `_vertexAnim` forms' UV sets by permutation, read from their pixel programs: the
#: G-buffer form's places (_VFX_ANIM_UV_SETS) without its normal.
_VFX_BLEND_SKIN_UV_SETS = {
    0: dict(noise1=1, mask=6, distortion=7, distortion2=8, color=9, shape=10, colorMask=12, shapeAlt=13, dissolve=15),
    3: dict(noise1=0, noise2=1, distortion=6, distortion2=7, color=8, shape=10, shapeAlt=12, mask=14, colorMask=15,
            dissolve=16),
}
#: `Inarius_Tendril_Glow_...`'s, which its vertex program packs its own way.
_VFX_BLEND_TENDRIL_UV_SETS = {
    3: dict(noise1=3, noise2=4, mask=9, distortion=10, distortion2=11, color=12, shape=13, colorMask=14, shapeAlt=15,
            dissolve=16),
}
_VFX_BLEND_SKIN_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2']


@forward_translator('vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled',
                    'vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided',
                    'vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided_noDOF',
                    'vfx_actor_blend_uber_unlit_vertexAnim_velocityOffset_skinEnabled_twoSided_noDOF',
                    'Inarius_Tendril_Glow_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided')
def _vfx_blend_skin_ps(slot):
    # The one-sided form lays the frame's fog volumes over the fog (their samplers take s3). The
    # tendril has no hue shift (graphs/vfx/actor_blend_recolored.slang).
    r = slot['retail'][0]
    tendril = r['shader'].startswith('Inarius_')
    table = _VFX_BLEND_TENDRIL_UV_SETS if tendril else _VFX_BLEND_SKIN_UV_SETS
    sets = table.get(r['perm'])
    if sets is None:
        return None
    noise = 'VfxNoiseTwo' if 98 in r['textures'] else 'VfxNoiseOne'
    volume = 134 in r['textures']
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    samplers = ['D4_S_vfxShapeSampler=s%d' % (3 + volume), 'D4_S_vfxNoiseSampler=s%d' % (4 + volume),
                'D4_S_pass4=s%d' % (5 + volume)]
    policies = 'VfxActorSkinned, %s, VfxDistortionTwoMaps, VfxFormVertexAnim, %s' % (
        noise, 'VfxBlendFogVolume' if volume else 'VfxBlendFogPlain')
    graph = 'VfxActorBlendUnlitRecolored<%s, VfxRecolorNoHue>' % policies if tendril else 'VfxActorBlendUnlit<%s>' % policies
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + _VFX_BLEND_SKIN_SAMPLERS + samplers


@forward_translator('vfx_actor_blend_uber_unlit_vertexAnim_instanced')
def _vfx_blend_instanced_ps(slot):
    # The instance's values ride TEXCOORD7, its sets as the skinned form's (its permutation 1
    # is their 3); the fog volumes as the one-sided skinned form's.
    r = slot['retail'][0]
    sets = _VFX_BLEND_SKIN_UV_SETS.get({0: 0, 1: 3}.get(r['perm']))
    if sets is None:
        return None
    noise = 'VfxNoiseTwo' if 98 in r['textures'] else 'VfxNoiseOne'
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    return ('vfx_forward_ps_main', ['VfxActorBlendUnlit<VfxActorVertex, %s, VfxDistortionTwoMaps, VfxFormVertexAnim, '
                                    'VfxBlendFogVolume>' % noise, alpha_test(slot)],
            defines + _VFX_BLEND_SKIN_SAMPLERS + ['D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6'])


@forward_translator('store_vfx_actor_blend_uber_unlit_vertexAnim_01', 'vfx_actor_blend_uber_unlit_vertexAnim_twoSidedCylinder')
def _vfx_blend_anim_skinned_ps(slot):
    # V3's `_vertexAnim` (_vfx_blend_anim_ps) on the actor's values, with its dye.
    r = slot['retail'][0]
    sets = _VFX_BLEND_ANIM_UV_SETS.get(r['perm'])
    if sets is None:
        return None
    noise = 'VfxNoiseTwo' if 98 in r['textures'] else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in r['textures'] else 'VfxDistortionOff'
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    return ('vfx_forward_ps_main', ['VfxActorBlendUnlit<VfxActorSkinned, %s, %s, VfxFormAlphaTest, VfxBlendFogPlain>' %
                                    (noise, distortion), alpha_test(slot)],
            defines + _VFX_BLEND_SKIN_SAMPLERS + ['D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


@forward_translator('vfx_actor_blend_uber_unlit_twoSided_noAA',
                    'IGC_SLA_GENERATED_dblSide_vfx_actor_transparent_uber_simple_unlit_twoSided_Default_Medium_Base_282276',
                    'vfx_actor_opaque_uber_unlit_alphatest', 'vfx_actor_opaque_uber_unlit_noAA')
def _vfx_blend_rigid_ps(slot):
    # V3's plain uber (_vfx_blend_ps) on the vertex's values (`_noAA`: the actor's, with its dye),
    # with the effects' fog alone; its permutations 0..3 are V3's 0, 3, 6 and 9. The opaque
    # layer's also writes the velocity.
    r = slot['retail'][0]
    sets = _VFX_BLEND_UV_SETS.get({0: 0, 1: 3, 2: 6, 3: 9}.get(r['perm']))
    if sets is None:
        return None
    noise = 'VfxNoiseTwo' if 98 in r['textures'] else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in r['textures'] else 'VfxDistortionOff'
    actor = 'VfxActorSkinned' if r['shader'] == 'vfx_actor_opaque_uber_unlit_noAA' else 'VfxActorVertex'
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    entry = 'vfx_forward_velocity_ps_main' if r['shader'].startswith('vfx_actor_opaque_') else 'vfx_forward_ps_main'
    return (entry, ['VfxActorBlendUnlit<%s, %s, %s, VfxFormAlphaTest, VfxBlendFogPlain>' % (actor, noise, distortion),
                    alpha_test(slot)],
            defines + _VFX_BLEND_SKIN_SAMPLERS + ['D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


#: The simple light's forms: their UV sets by permutation, their normal and metal, what the vertex
#: fresnel scales and which back faces turn the normal. The plain form's sets are the unlit
#: uber's after the normal map's; `_vertexAnim`, which has no normal map, takes V3's `_vertexAnim`
#: places one lower; `_vertexAnim_skinEnabled` the G-buffer form's.
_VFX_BLEND_SIMPLE_FORMS = {
    '': ({perm: dict(sets, normal=0) for perm, sets in _VFX_BLEND_UV_SETS.items()}, 'VfxSimpleMapped<VfxPbrMaterial, false>',
         'VfxFormAlphaTest', 'VfxLitFacingTwoSided'),
    '_vertexAnim': ({perm: {name: k - 1 for name, k in _VFX_BLEND_ANIM_UV_SETS[form].items()}
                     for perm, form in ((0, 0), (3, 1), (6, 2), (9, 3))}, 'VfxSimpleVertexAnim', 'VfxFormAlphaTest',
                    'VfxLitFacingTwoSided'),
    '_vertexAnim_skinEnabled': (_VFX_ANIM_UV_SETS, 'VfxSimpleMapped<VfxPbrConstant, true>', 'VfxFormVertexAnim',
                                'VfxLitFacingNever'),
}
_VFX_BLEND_SIMPLE_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
                              'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_passShadow=s6', 'D4_S_pass4=s7']


@forward_translator(*('vfx_actor_blend_uber_lit_simpleLighting' + form for form in _VFX_BLEND_SIMPLE_FORMS))
def _vfx_blend_simple_ps(slot):
    # The lit uber's surface (fork A's `vfx_actor_blend_uber_lit_pbr`) under the simple light.
    r = slot['retail'][0]
    table, form, tested, facing = _VFX_BLEND_SIMPLE_FORMS[r['shader'][len('vfx_actor_blend_uber_lit_simpleLighting'):]]
    sets = table.get(r['perm'])
    if sets is None:
        return None
    actor, noise, distortion = vfx_actor_policies(slot)
    distortion = 'VfxDistortionTwoMaps' if 106 in r['textures'] else distortion
    return ('vfx_forward_ps_main', ['VfxActorBlendSimpleLit<%s, %s, %s, %s, %s, %s>' %
                                    (actor, noise, distortion, tested, form, facing), alpha_test(slot)],
            vfx_pairs(sets, slot) + _VFX_BLEND_SIMPLE_SAMPLERS)


forward_translator('vfx_actor_blend_uber_lit_simpleLighting_twoUVs')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorBlendSimpleLitTwoUvs<VfxActorTwoUvsRigid>', alpha_test(slot)],
    ['D4_MATTEX_VFX_DISSOLVE=%d' % mattex_row(slot)] + _VFX_BLEND_SIMPLE_SAMPLERS))

#: `vfx_actor_blend_uber_lit_pbr_vertexAnim_noise_directional_skinEnabled`'s UV sets by
#: permutation: its vertex program's own places, the normal map's first.
_VFX_BLEND_DIRECTIONAL_UV_SETS = {
    3: dict(normal=6, noise1=7, noise2=8, color=11, shape=12, colorMask=13, shapeAlt=14, dissolve=15),
    6: dict(normal=6, noise1=7, distortion=10, color=11, shape=12, colorMask=13, shapeAlt=14, dissolve=15),
    9: dict(normal=6, noise1=7, noise2=8, distortion=11, color=12, shape=13, colorMask=14, shapeAlt=15, dissolve=16),
}


@forward_translator('vfx_actor_blend_uber_lit_pbr_vertexAnim_noise_directional_skinEnabled')
def _vfx_blend_directional_ps(slot):
    # Despite its name, the simple light; no emissive mask. Its values are the actor's (its
    # TEXCOORD7 carries the vertex program's own).
    sets = _VFX_BLEND_DIRECTIONAL_UV_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    _, noise, distortion = vfx_actor_policies(slot)
    return ('vfx_forward_ps_main', ['VfxActorBlendSimpleLit<VfxActorSkinned, %s, %s, VfxFormVertexAnim, '
                                    'VfxSimpleUnmasked<VfxSimpleMapped<VfxPbrConstant, false> >, VfxLitFacingTwoSided>' %
                                    (noise, distortion), alpha_test(slot)],
            vfx_pairs(sets, slot) + _VFX_BLEND_SIMPLE_SAMPLERS)


# ---- V5 round 3 (fork V1) ----
# The uber model surfaces' vertex programs V3 did not need: the skinned `_vertexAnim` forms
# (roots/vfx/actor_blend_moved_vs.slang), the unskinned `_vertexAnim` forms, and the skinned
# and instanced static forms on V3's roots (roots/vfx/actor_blend_vs.slang). Each is a G-buffer
# VFX actor graph (graphs/vertex/vfx/uvs.slang, wind_noise.slang) with the forward interpolants.

#: Per program, by its first shader and permutation: its form, the wind's transforms (of
#: textures 100, 99 and 108; () where it has none), the pairs as the program packs them
#: (_wind_pairs), and the fresnel it passes after them.
_V1_VS = {
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_skinEnabled', 0):
        ('skinWind', (3, 2, 9), '0 1 2 3 [2] [3] 4 5 6 7 8 9 10 [8] [9] 11', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_skinEnabled', 3):
        ('skinWind', (3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [7] [8] 9 10 11 12', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_unique_waterfall', 3):
        ('skinRedMask', (3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [7] [8] 9 10 11 12', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_unlit_vertexAnim_velocityOffset_skinEnabled_twoSided_noDOF', 0):
        ('skinVelocity', (3, 2, 9), '0 1 2 3 [2] [3] 4 5 6 7 8 9 10 [8] [9] 11', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_unlit_vertexAnim_velocityOffset_skinEnabled_twoSided_noDOF', 3):
        ('skinVelocity', (3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [7] [8] 9 10 11 12', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration', 0):
        ('skinWind', (2, 1, 9), '0 1 2 [1] [2] 3 4 5 6 7 8 9 10 [8] [9] 11', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration', 3):
        ('skinWind', (3, 2, 9), '0 1 2 [2] 3 [3] 4 5 6 7 8 9 10 [9] [10] 11 12', 'VfxFresnelColorAlphaEmissive'),
    ('mm_vfx_actor_blend_alphaSwipe_uber_lit_pbr_vertexAnim_skinEnabled', 0):
        ('skinWind', (2, 1, 6), '0 1 [1] 2 [2] 3 4 5 6 7 [6] [7] 8 9 10 11 12', 'VfxFresnelColorAlphaEmissive'),
    ('mm_vfx_actor_blend_alphaSwipe_uber_lit_pbr_vertexAnim_skinEnabled', 3):
        ('skinWind', (3, 2, 8), '0 1 2 [2] 3 [3] 4 5 6 7 8 [8] [7] 9 10 11 12 13', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_simpleLighting_vertexAnim', 0):
        ('skinWind', (2, 1, 6), '0 1 [1] 2 [2] 3 4 5 6 7 [5] [6] 8', 'ActorFresnelPlain'),
    ('vfx_actor_blend_uber_lit_simpleLighting_vertexAnim', 3):
        ('skinWind', (3, 2, 7), '0 1 2 3 [2] [3] 4 5 6 7 8 [6] [7] 9', 'ActorFresnelPlain'),
    ('vfx_actor_blend_uber_lit_simpleLighting_vertexAnim', 6):
        ('skinWind', (2, 1, 7), '0 1 2 [1] [2] 3 4 5 6 7 8 [6] [7] 9', 'ActorFresnelPlain'),
    ('vfx_actor_blend_uber_lit_simpleLighting_vertexAnim', 9):
        ('skinWind', (3, 2, 8), '0 1 2 3 [2] [3] 4 5 6 7 8 9 [7] [8] 10', 'ActorFresnelPlain'),
    # The unskinned `_vertexAnim` forms: V3's instanced ones' packing (_VFX_BLEND_ANIM_WIND).
    ('store_vfx_actor_blend_uber_unlit_vertexAnim_01', 0):
        ('restWind', (3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [6] [7] 9', 'ActorFresnelPlain'),
    ('store_vfx_actor_blend_uber_unlit_vertexAnim_01', 1):
        ('restWind', (4, 3, 8), '0 1 2 3 4 [3] [4] 5 6 7 8 9 [7] [8] 10', 'ActorFresnelPlain'),
    ('store_vfx_actor_blend_uber_unlit_vertexAnim_01', 2):
        ('restWind', (3, 2, 8), '0 1 2 3 [2] [3] 4 5 6 7 8 9 [7] [8] 10', 'ActorFresnelPlain'),
    ('store_vfx_actor_blend_uber_unlit_vertexAnim_01', 3):
        ('restWind', (4, 3, 9), '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [8] [9] 11', 'ActorFresnelPlain'),
    ('DEPRECATED_vfx_actor_transparent_vertexAnimation_twoSided_2UVs', 3):
        ('restWind', (3, 2, 6), '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 [8] 9 10 11 12', 'VfxFresnelAlphaEmissive'),
    # The instanced `_vertexAnim` forms.
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_instanced', 0):
        ('instWind', (3, 2, 9), '0 1 2 3 [2] [3] 4 5 6 7 8 9 10 [8] [9] 11', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_instanced', 1):
        ('instWind', (3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [7] [8] 9 10 11 12', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_noUVDist', 0):
        ('instWind', (4, 3, 8), '0 1 2 3 4 [3] [4] 5 6 7 8 9 [8] 10', 'VfxFresnelColorAlphaEmissive'),
    # The static skinned forms.
    ('vfx_actor_blend_uber_lit_pbr_pbrTex_skinEnabled', 0): ('skin', (), '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_pbrTex_skinEnabled', 3): ('skin', (), '0 1 2 3 4 5 6 7 8 [7] 9', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_pbrTex_skinEnabled', 9):
        ('skin', (), '0 1 2 3 4 5 6 7 8 9 [8] 10', 'VfxFresnelAlphaEmissive'),
    # The static instanced forms.
    ('IGC_SLA_GENERATED_dblSide_vfx_actor_transparent_uber_simple_unlit_twoSided_Default_Medium_Base_282276', 0):
        ('inst', (), '0 1 2 3 [3] 4 5 6', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_pbrTex', 0): ('inst', (), '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelAlphaEmissive'),
    ('environmentVFX_actor_transparent_uber_pbr_lit_noShadows', 3):
        ('inst', (), '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_uber_unlit_fakeReflection', 0): ('inst', (), '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_dissolveEdge', 1): ('inst', (), '0 1 2 3 4 5 6 [5] 7', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_nearMask', 2): ('inst', (), '0 1 2 3 4 5 6 [5] 7', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_flipBlendVerticalScroll_translucent', 3):
        ('inst', (), '0 1 2 3 4 5 6 7 8', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_blend_unique_lit_pbr_dissolveByTexture', 0): ('inst', (), '0 [0] 1', 'VfxFresnelAlphaEmissive'),
}
#: The wind of each moved form, on its frame (WindNoiseSkinned or WindNoiseRest).
_V1_ANIM = {'skinWind': 'VertexWindNoise<WindNoiseSkinned, %d, %d, %d>',
            'skinVelocity': 'VertexWindNoiseVelocity<WindNoiseSkinned, %d, %d, %d>',
            'skinRedMask': 'VertexWindNoiseRedMask<WindNoiseSkinned, %d, %d, %d>'}


def _v1_graph(space: str, fresnel: str, pairs: str) -> str:
    return 'VfxActorListUvs<%s, %s, %d, %d, %d>' % (space, fresnel, *_wind_pairs(pairs))


#: The forms that pass raw values of their own (graphs/vertex/vfx/actor_blend_moved.slang), as
#: _V1_VS: the root's form ('skin', 'inst', or the skinned root's vertex animation), the raw
#: policy and the TEXCOORD the pairs start at, the pairs and the fresnel.
_V1_RAW_VS = {
    ('DEPRECATED_vfx_actor_transparent_uber_pbr_skinEnabled_lit_cylindricalUV', 3):
        ('skin', 'VfxSkinnedPositionRaw', 9, '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_twoUVs', 0):
        ('skin', 'VfxSkinnedUv01Raw', 10, '0 1 [0] [1] 2 [2] 3 [3] 4 [4] 5 [5] 6 7 8 [8] 9 10',
         'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_simpleLighting_twoUVs', 0):
        ('inst', 'VfxInstanceUv01Raw', 10, '0 1 [0] [1] 2 [2] 3 [3] 4 [4] 5 [5] 6 7 8 [8] 9 10',
         'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_unlit_flipbookVerticalScroll_noise1uv2', 1):
        ('inst', 'VfxInstanceUv01Raw', 10, '[0] 1 2 3 [3] 4 [4] 5 6 [5] [6] 7 8', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_noise_directional_skinEnabled', 3):
        ('VertexNoiseDirectionalAt<4, 3>', 'VfxSkinnedPositionUvsRaw', 11, '0 1 2 3 4 5 6 7 [6] 8',
         'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_noise_directional_skinEnabled', 6):
        ('VertexNoiseDirectionalAt<3, 2>', 'VfxSkinnedPositionUvsRaw', 11, '0 1 2 3 4 5 6 7 [6] 8',
         'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_pbr_vertexAnim_noise_directional_skinEnabled', 9):
        ('VertexNoiseDirectionalAt<4, 3>', 'VfxSkinnedPositionUvsRaw', 11, '0 1 2 3 4 5 6 7 8 [7] 9',
         'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_unlit_vertexAnim_noise_directional_skinEabled', 3):
        ('VertexNoiseDirectionalAt<4, 3>', 'VfxSkinnedPositionUvsRaw', 11, '0 1 2 3 4 5 6 7 8 [7] 9', 'ActorFresnelPlain'),
    ('Inarius_Tendril_Glow_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided', 3):
        ('VertexInariusNoiseAt<3, 4>', 'VfxSkinnedNormalRaw', 9, '0 1 2 3 [3] 4 [4] 5 6 7 8 9 10 [9] 11',
         'VfxFresnelColorAlphaEmissive'),
    ('MM_inarius_uvScale_3noise_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided', 0):
        ('VertexInariusNoiseAt<2, 3>', 'VfxSkinnedPositionNormalRaw', 10, '0 1 [0] 2 [1] 3 [2] [3] 4 5 [4] 6 [5] 7 8 9 10 11 12',
         'VfxFresnelColorAlphaEmissive'),
    ('MM_3noise_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided', 0):
        ('VertexThreeNoise<2, 3>', 'VfxSkinnedNormalRaw', 9, '0 1 [0] [1] 2 [2] 3 [3] 4 5 [4] 6 [5] 7 8 9 10 [9] 11 12',
         'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_blend_uber_lit_simpleLighting_vertexAnim_skinEnabled_tornado', 0):
        ('VertexTornado<WindNoiseSkinned, 3, 4, 9>', 'VfxSkinnedRaw', 8, '0 1 2 [3] [4] 5 6 7 8 9 10 [11] [9] 12',
         'VfxFresnelColorAlphaEmissive'),
}
#: The polar forms: uv0 raw at TEXCOORD7 and the pairs from 9 (VfxActorUv0ListUvs), by permutation.
_V1_POLAR_VS = {3: '0 1 2 3 4 5 6', 9: '0 1 2 3 4 5 6 7'}


def _v1_list_pairs(pairs: str) -> tuple:
    """A pair list as vfxListPair takes it: its count, the uv1 pairs' bits, their transforms
    four bits each, and the uv1 pairs that take no transform's place (a uv0 pair's transform
    is its index less those before it)."""
    codes = pairs.split()
    uv1 = [int(c.strip('[]')) for c in codes if c.startswith('[')]
    assert len(uv1) <= 7 and max(uv1, default=0) < 16, pairs
    shift_at, pending = 0, []
    for j, c in enumerate(codes):
        if c.startswith('['):
            pending.append(j)
            continue
        need = j - int(c) - bin(shift_at).count('1')
        assert 0 <= need <= len(pending), pairs
        for k in pending[len(pending) - need:]:
            shift_at |= 1 << k
        pending = []
    return (len(codes), sum(1 << j for j, c in enumerate(codes) if c.startswith('[')),
            sum(k << (4 * n) for n, k in enumerate(uv1)), shift_at)


def _v1_raw_vs(slot, form):
    kind, raw, first, pairs, fresnel = form
    lists = '%d, %d, %d, %d, %d' % (first, *_v1_list_pairs(pairs))
    if kind == 'skin':
        return 'actor_blend_vs_main', ['VfxActorRawListUvs<VfxActorSkinnedSpace, %s, %s, %s>' % (raw, fresnel, lists)]
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', ['VfxActorRawListUvs<VfxActorInstance, %s, %s, %s>' % (raw, fresnel, lists),
                                                 'NoVertexAnim']
    # The tornado bends the normal its fresnel does not see.
    space = 'VfxActorMovedPointSpace' if kind.startswith('VertexTornado') else 'VfxActorMovedSpace'
    return 'actor_blend_anim_vs_main', ['VfxActorRawListUvs<%s<VfxActorSkinnedSpace, %s>, %s, %s, %s>'
                                        % (space, kind, raw, fresnel, lists), kind]


def _v1_vs(slot):
    r = slot['retail'][0]
    if r['shader'] == 'vfx_actor_blend_uber_unlit_polar':
        pairs = _V1_POLAR_VS.get(r['perm'])
        return pairs and ('actor_blend_vs_main', ['VfxActorUv0ListUvs<VfxActorSkinnedSpace, VfxFresnelAlphaEmissive, %d, %d, %d>'
                                                  % _wind_pairs(pairs)])
    raw = _V1_RAW_VS.get((r['shader'], r['perm']))
    if raw is not None:
        return _v1_raw_vs(slot, raw)
    form = _V1_VS.get((r['shader'], r['perm']))
    if form is None:
        return None
    kind, transforms, pairs, fresnel = form
    if kind in ('skinWind', 'skinVelocity', 'skinRedMask'):
        anim = _V1_ANIM[kind] % transforms
        return 'actor_blend_anim_vs_main', [_v1_graph('VfxActorMovedSpace<VfxActorSkinnedSpace, %s>' % anim, fresnel,
                                                      pairs), anim]
    if kind == 'restWind':
        anim = 'VertexWindNoise<WindNoiseRest, %d, %d, %d>' % transforms
        return 'actor_blend_pose_vs_main', [_v1_graph('VfxActorMovedSpace<VfxActorRestSpace, %s>' % anim, fresnel,
                                                      pairs), 'ObjectRestPose<%s>' % anim]
    if kind == 'instWind':
        anim = 'VfxInstanceWindNoise<%d, %d, %d>' % transforms
        return 'actor_blend_instanced_vs_main', [_v1_graph('VfxActorMovedSpace<VfxActorInstance, %s>' % anim, fresnel,
                                                           pairs), anim]
    if kind == 'skin':
        return 'actor_blend_vs_main', [_v1_graph('VfxActorSkinnedSpace', fresnel, pairs)]
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', [_v1_graph('VfxActorInstance', fresnel, pairs), 'NoVertexAnim']
    return None


vertex_translator(
    'vfx_actor_blend_uber_lit_pbr_vertexAnim_skinEnabled', 'vfx_actor_blend_uber_lit_pbr_vertexAnim_skinEnabled_twoSided_noDOF',
    'vfx_actor_blend_uber_lit_simpleLighting_vertexAnim_skinEnabled', 'vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled',
    'vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided', 'vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided_noDOF',
    'vfx_actor_blend_unique_waterfall', 'vfx_actor_blend_uber_unlit_vertexAnim_velocityOffset_skinEnabled_twoSided_noDOF',
    'vfx_actor_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration',
    'vfx_actor_blend_unique_unlit_spiritRealm_chromaticAberration',
    'vfx_actor_blend_unique_unlit_spiritRealm_chromaticAberration_postDist_TEST',
    'mm_vfx_actor_blend_alphaSwipe_uber_lit_pbr_vertexAnim_skinEnabled', 'vfx_actor_blend_uber_lit_simpleLighting_vertexAnim',
    'store_vfx_actor_blend_uber_unlit_vertexAnim_01', 'vfx_actor_blend_uber_unlit_vertexAnim_twoSidedCylinder',
    'DEPRECATED_vfx_actor_transparent_vertexAnimation_twoSided_2UVs', 'vfx_actor_blend_uber_lit_pbr_vertexAnim_instanced',
    'vfx_actor_blend_uber_unlit_vertexAnim_instanced', 'vfx_actor_blend_uber_lit_pbr_vertexAnim_noUVDist',
    'vfx_actor_blend_uber_lit_pbr_pbrTex_skinEnabled',
    'IGC_SLA_GENERATED_dblSide_vfx_actor_transparent_uber_simple_unlit_twoSided_Default_Medium_Base_282276',
    'vfx_actor_add_uber_pbr_lit_twoSided', 'vfx_actor_blend_uber_lit_pbr_dissolveEdge', 'vfx_actor_blend_uber_lit_pbr_instanced',
    'vfx_actor_blend_uber_unlit_twoSided_noAA', 'vfx_actor_blend_uber_lit_pbr_pbrTex', 'environmentVFX_actor_transparent_uber_pbr_lit_noShadows',
    'vfx_actor_blend_uber_unlit_fakeReflection', 'vfx_actor_blend_uber_lit_pbr_nearMask',
    'vfx_actor_blend_uber_lit_flipBlendVerticalScroll_translucent', 'vfx_actor_blend_unique_lit_pbr_dissolveByTexture',
    'DEPRECATED_vfx_actor_transparent_uber_pbr_skinEnabled_lit_cylindricalUV', 'vfx_actor_blend_uber_lit_pbr_twoUVs',
    'vfx_actor_blend_uber_unlit_twoUVs', 'vfx_actor_blend_uber_lit_simpleLighting_twoUVs',
    'vfx_actor_blend_uber_unlit_flipbookVerticalScroll_noise1uv2',
    'vfx_actor_blend_uber_lit_pbr_vertexAnim_noise_directional_skinEnabled',
    'vfx_actor_blend_uber_unlit_vertexAnim_noise_directional_skinEabled', 'vfx_actor_blend_uber_unlit_polar',
    'Inarius_Tendril_Glow_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided',
    'MM_inarius_uvScale_3noise_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided',
    'MM_3noise_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided',
    'vfx_actor_blend_uber_lit_simpleLighting_vertexAnim_skinEnabled_tornado',
)(_v1_vs)


# ---- V5 round 3 (fork C) ----
# The weapon trails, the spirit realm's and the lightning's actors, the ghosts and the mesh
# ropes, drawn forward (roots/vfx/particle_ps.slang): graphs/vfx/weapon_trail.slang,
# graphs/actor/monster/ghost.slang, graphs/vfx/rope_mesh.slang and their siblings.

forward_translator('DoNotRender', 'scene_fwd_emis_ghost')(
    lambda slot: ('vfx_forward_ps_main', ['ActorGhostHidden', 'AlphaTestOff']))
forward_translator('npc_mirage')(lambda slot: ('vfx_forward_ps_main', ['ActorGhostMirage', 'AlphaTestOff']))
forward_translator('rope_additive')(lambda slot: (
    'vfx_forward_ps_main', ['VfxMeshRopeAdditive', alpha_test(slot)],
    ['D4_VFX_PAIR_color=0', 'D4_S_particleAlbedoSampler=s0', 'D4_S_exposureSampler=s1']))
forward_translator('rope_blend_lightning')(lambda slot: (
    'vfx_forward_ps_main', ['VfxMeshRopeLightning', alpha_test(slot)],
    ['D4_VFX_PAIR_distortion=0', 'D4_VFX_PAIR_shape=1', 'D4_VFX_PAIR_distortion2=2', 'D4_VFX_PAIR_noise1=3',
     'D4_S_exposureSampler=s0', 'D4_S_gradientSampler=s1', 'D4_S_vfxShapeSampler=s2', 'D4_S_vfxNoiseSampler=s3']))

#: The weapon trails' samplers: unlit, `_med`, lit (graphs/vfx/actor_blend_lit.slang's, the
#: gradient's at s5).
_WEAPON_TRAIL_UNLIT_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_gradientSampler=s2',
                               'D4_S_vfxNoiseSampler=s3', 'D4_S_pass4=s4']
_WEAPON_TRAIL_MED_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_gradientSampler=s4',
                              'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6']
_WEAPON_TRAIL_LIT_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
                              'D4_S_pass2=s4', 'D4_S_gradientSampler=s5', 'D4_S_vfxNoiseSampler=s6', 'D4_S_passShadow=s7',
                              'D4_S_pass4=s8']

#: The weapon trails' UV sets, by role, read from their pixel programs.
_WEAPON_TRAIL_SETS_MED = dict(normal=0, swipe=1, distortion=2, noise1=3, distortion2=4, shape=5, dissolve=6, alpha2=7)
_WEAPON_TRAIL_SETS_UNLIT = dict(swipe=1, distortion=2, noise1=3, distortion2=4, shape=5, dissolve=6, alpha2=7)
_WEAPON_TRAIL_SETS_PROP = dict(swipe=0, distortion=1, noise1=2, distortion2=3, shape=4, dissolve=5, alpha2=6)
_WEAPON_TRAIL_SETS_ANIM = dict(swipe=0, noise1=1, distortion=6, distortion2=7, shape=8, alpha2=11, dissolve=12)
_WEAPON_TRAIL_SETS_SINGLE = dict(normal=0, swipe=1, noise1=2, distortion=3, distortion2=4, color=5, shape=6, alpha2=7,
                                 dissolve=8)
_WEAPON_TRAIL_SETS_PLAIN = dict(normal=2, swipe=2, distortion=3, distortion2=4, noise1=5, alpha2=6, dissolve=7)


def _weapon_trail_scrolling(white, dissolve='VfxWeaponTrailDissolveVertex', sampler='VfxWeaponTrailShapeOnNoise',
                            uv='VfxWeaponTrailShapeMoved'):
    return 'VfxWeaponTrailAlphaScrolling<VfxWeaponTrail%s, %s, %s, %s>' % (white, dissolve, sampler, uv)


#: The weapon trails: (actor, alpha, colour, glow, tail, sets, samplers).
_WEAPON_TRAILS = {
    'vfx_actor_weaponTrail_colorGradient_med': (
        'VfxActorSkinned', _weapon_trail_scrolling('WhiteClamped', sampler='VfxWeaponTrailShapeOnGradient'),
        'VfxWeaponTrailGradientFixedV', 'VfxWeaponTrailGlowFlat', 'VfxWeaponTrailMed<VfxLitFacingTwoSided>',
        _WEAPON_TRAIL_SETS_MED, _WEAPON_TRAIL_MED_SAMPLERS),
    'vfx_actor_weaponTrail_colorGradient_scrollingShapeWrap_med': (
        'VfxActorSkinned', _weapon_trail_scrolling('WhiteThenClamped'), 'VfxWeaponTrailGradientFixedV',
        'VfxWeaponTrailGlowShaped', 'VfxWeaponTrailMed<VfxLitFacingNone>', _WEAPON_TRAIL_SETS_MED, _WEAPON_TRAIL_MED_SAMPLERS),
    'vfx_actor_weaponTrail_unlit_colorGradient_scrollingShapeWrap': (
        'VfxActorSkinned', _weapon_trail_scrolling('WhiteThenClamped'), 'VfxWeaponTrailGradientFixedV',
        'VfxWeaponTrailGlowShaped', 'VfxWeaponTrailUnlit<VfxBlendFogPlain>', _WEAPON_TRAIL_SETS_UNLIT,
        _WEAPON_TRAIL_UNLIT_SAMPLERS),
    'vfx_actor_weaponTrail_prop_colorGradient_scrollingShapeWrap_unlit': (
        'VfxActorSkinned', _weapon_trail_scrolling('WhiteThenClamped', dissolve='VfxWeaponTrailDissolveMaterial'),
        'VfxWeaponTrailGradientFixedV', 'VfxWeaponTrailGlowShaped', 'VfxWeaponTrailUnlit<VfxBlendFogPlain>',
        _WEAPON_TRAIL_SETS_PROP, _WEAPON_TRAIL_UNLIT_SAMPLERS),
    'vfx_actor_weaponTrail_vertexAnim': (
        'VfxActorVertex', _weapon_trail_scrolling('WhiteThenClamped', sampler='VfxWeaponTrailShapeOnGradient'),
        'VfxWeaponTrailGradientFixedV', 'VfxWeaponTrailGlowFlat', 'VfxWeaponTrailUnlit<VfxBlendFogPlain>',
        _WEAPON_TRAIL_SETS_ANIM, _WEAPON_TRAIL_UNLIT_SAMPLERS),
    'vfx_actor_weaponTrail_fresnel_vertexAnim': (
        'VfxActorVertex', _weapon_trail_scrolling('WhiteThenClamped', sampler='VfxWeaponTrailShapeOnGradient'),
        'VfxWeaponTrailGradientFixedV', 'VfxWeaponTrailGlowFresnel', 'VfxWeaponTrailUnlit<VfxBlendFogPlain>',
        _WEAPON_TRAIL_SETS_ANIM, _WEAPON_TRAIL_UNLIT_SAMPLERS),
    'vfx_actor_weaponTrail_colorSingle_med': (
        'VfxActorVertex', _weapon_trail_scrolling('WhiteNone', sampler='VfxWeaponTrailShapeOnGradient',
                                                  uv='VfxWeaponTrailShapeFixed'),
        'VfxWeaponTrailColorMapped', 'VfxWeaponTrailGlowFlat', 'VfxWeaponTrailMed<VfxLitFacingTwoSided>',
        _WEAPON_TRAIL_SETS_SINGLE, _WEAPON_TRAIL_MED_SAMPLERS),
    'vfx_actor_weaponTrail_unlit': (
        'VfxActorSkinned', 'VfxWeaponTrailAlphaSwiped', 'VfxWeaponTrailGradientScaledV', 'VfxWeaponTrailGlowTinted',
        'VfxWeaponTrailUnlit<VfxBlendFogPlain>', _WEAPON_TRAIL_SETS_PLAIN, _WEAPON_TRAIL_UNLIT_SAMPLERS),
    'vfx_actor_weaponTrail': (
        'VfxActorSkinned', 'VfxWeaponTrailAlphaSwiped', 'VfxWeaponTrailGradientScaledV', 'VfxWeaponTrailGlowTinted',
        'VfxWeaponTrailLit<VfxLitFacingTwoSided>', _WEAPON_TRAIL_SETS_PLAIN, _WEAPON_TRAIL_LIT_SAMPLERS),
    'vfx_actor_weaponTrail_blur': (
        'VfxActorSkinned', 'VfxWeaponTrailAlphaSwiped', 'VfxWeaponTrailGradientFixedV', 'VfxWeaponTrailGlowTintedUnscaled',
        'VfxWeaponTrailLit<VfxLitFacingTwoSided>', _WEAPON_TRAIL_SETS_PLAIN, _WEAPON_TRAIL_LIT_SAMPLERS),
}


@forward_translator(*_WEAPON_TRAILS)
def _weapon_trail_ps(slot):
    actor, alpha, color, glow, tail, sets, samplers = _WEAPON_TRAILS[slot['retail'][0]['shader']]
    defines = ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)]
    graph = 'VfxWeaponTrail<%s, %s, %s, %s, %s>' % (actor, alpha, color, glow, tail)
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], defines + samplers


_GHOST_SAMPLERS = ['D4_S_material=s0', 'D4_S_dissolveSampler=s1', 'D4_S_pass4=s2']

#: `monster_ghost2`'s noise and UV sets (from TEXCOORD8, two to one), by permutation.
_GHOST2_PERMS = {
    0: ('ActorGhostNoiseOff', dict(mask=2, color=3, normal=4, dissolve=6)),
    3: ('ActorGhostNoiseMapped', dict(mask=2, noise1=3, color=4, normal=5, dissolve=7)),
    6: ('ActorGhostNoisePolar', dict(mask=2, color=4, normal=5, dissolve=7)),
}


@forward_translator('monster_ghost2')
def _ghost2_ps(slot):
    perm = _GHOST2_PERMS.get(slot['retail'][0]['perm'])
    if perm is None:
        return None
    noise, sets = perm
    return ('vfx_forward_ps_main', ['ActorGhostPrepass<%s>' % noise, alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_MATTEX_GHOST_NOISE=%d' % mattex_row(slot)] +
            _GHOST_SAMPLERS)


forward_translator('item_ghost')(lambda slot: (
    'vfx_forward_ps_main', ['ActorGhostCut', 'AlphaTestOff'],
    ['D4_VFX_PAIR_color=2', 'D4_VFX_PAIR_normal=3', 'D4_VFX_PAIR_dissolve=5'] + _GHOST_SAMPLERS))

forward_translator('mount_ghost_armor')(lambda slot: (
    'vfx_forward_ps_main', ['ActorGhostArmorCut', alpha_test(slot)],
    ['D4_VFX_PAIR_innerNormal=2', 'D4_VFX_PAIR_distortion=3', 'D4_VFX_PAIR_normal=4', 'D4_VFX_PAIR_mask=6'] +
    _GHOST_SAMPLERS))

forward_translator('actor_transparent_ghost')(lambda slot: (
    'vfx_forward_ps_main', ['ActorTransparentGhost', alpha_test(slot)],
    ['D4_S_material=s0', 'D4_S_gradientSampler=s1']))

# The cinematics' glowing skin (graphs/actor/igc/glow_skin.slang).
forward_translator('IGC_glowSkin')(lambda slot: (
    'vfx_forward_ps_main', ['ActorGlowSkin', alpha_test(slot)], ['D4_S_material=s0']))

# A druid's spirit (graphs/actor/npc/druid_spirit.slang).
forward_translator('npc_druid_rep_spirit')(lambda slot: (
    'vfx_forward_ps_main', ['ActorDruidSpirit', alpha_test(slot)],
    ['D4_S_material=s0', 'D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_pass4=s3']))

#: The spirit realm's actors' noise and UV sets, by permutation.
_ACTOR_ABERRATED_PERMS = {
    0: ('VfxTrailAberratedNoiseOne', dict(noise1=0, distortion=5, mask=6, distortion2=7, color=8, aberration=9, shape=10,
                                          colorMask=12, shapeAlt=13, dissolve=15)),
    3: ('VfxTrailAberratedNoiseTwo', dict(noise1=0, noise2=1, mask=6, distortion=7, distortion2=8, color=9, aberration=10,
                                          shape=12, shapeAlt=14, colorMask=15, dissolve=16)),
}


@forward_translator('vfx_actor_blend_unique_unlit_spiritRealm_chromaticAberration',
                    'vfx_actor_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration')
def _actor_aberrated_ps(slot):
    perm = _ACTOR_ABERRATED_PERMS.get(slot['retail'][0]['perm'])
    if perm is None:
        return None
    noise, sets = perm
    return ('vfx_forward_ps_main', ['VfxActorAberratedForward<%s>' % noise, alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)] +
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
             'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


def _unnamed_scalar(slot):
    """Where the slot's shader keeps its one unnamed scalar, which material_defines skips."""
    material_defines(slot)
    i = _PARAMS[params_key(slot)]['scalars'].index('')
    return 'gCommon[%d].%s' % (10 + i // 4, 'xyzw'[i % 4])


# The lightning on an actor (graphs/vfx/actor_lightning.slang); its unnamed scalar mirrors the bolt.
forward_translator('vfx_actor_unique_lightning_twoSided_noAA')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorLightningForward', alpha_test(slot)],
    ['D4_VFX_PAIR_distortion=0', 'D4_VFX_PAIR_bolt=1', 'D4_VFX_PAIR_dissolve=2',
     'D4_MAT_BoltRandomMirror=' + _unnamed_scalar(slot),
     'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_gradientSampler=s3',
     'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']))


# ---- V5 round 3 (fork E) ----
# The lit transparent surfaces of actors and props (graphs/vfx/actor_transparent.slang, lit per
# pixel under their occlusion by nodes/vfx/actor_lighting.slang) under roots/vfx/particle_ps.slang.
# Each map's UV pair, from TEXCOORD7's xy, is the shader's (D4_FWD_PAIR_<map>).

#: `actor_transparent_pbr`'s clip mask.
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (101,) if i not in TEXTURE_ROLES})

#: The frame's samplers, after the material's where the shader has maps: the fog's far depth (the
#: exposure's), the pass's (the split sum, projected textures and fog volumes), the clouds', the
#: probes' cubes, the shadows' compare. A front's own come after them.
_VFX_LIT_SURFACE_SAMPLERS = ['exposureSampler', 'pass1', 'pass2', 'pass3', 'passShadow']


def _vfx_lit(front, pairs='', light='VfxLitOccluded', target='', alpha='', samplers=()):
    """A shader's front and its maps' pairs, in pair order ('-' a pair it does not read); its light;
    its second target ('Glow' or 'Velocity'), its alpha test where not alpha_test's, and the
    samplers it adds."""
    return front, pairs, light, target, alpha, list(samplers)


_VFX_LIT_SURFACE_FRONTS = {
    'actor_transparent_pbr': _vfx_lit('VfxLitFrontPbr', 'metal albedo ao normal clip roughness emissive',
                                      'VfxLitOccludedReflectance'),
    'actor_transparent_pbr_doublesided': _vfx_lit('VfxLitFrontPbrPlain', 'metal albedo ao normal emissive roughness'),
    'actor_transparent_pbr_erode': _vfx_lit('VfxLitFrontPbrErode', 'metal albedo ao normal emissive roughness'),
    'npc_transparent': _vfx_lit('VfxLitFrontNpc', '- - metal albedo ao normal emissive roughness'),
    'X1_SpiritRealm_Tainted': _vfx_lit('VfxLitFrontGhost', 'albedo', 'VfxLitOpen'),
    'X1_SpiritRealm': _vfx_lit('VfxLitFrontSpirit', '- - albedo noise', 'VfxLitOpen', samplers=['pass4']),
    'IGC_POP_VAT_fire': _vfx_lit('VfxLitFrontVatFire', '', 'VfxLitOpen', 'Glow', 'AlphaTestGreaterEqual'),
    'IGC_POP_VAT_fire_DOFSupport_Dithering': _vfx_lit('VfxLitFrontVatFireChecker', '', 'VfxLitOpen', 'Glow',
                                                      'AlphaTestGreaterEqual'),
    'magenta': _vfx_lit('VfxLitFrontMagenta', '', 'VfxLitDimmed', 'Velocity'),
    'lacuni_trapper_bola_hlsl': _vfx_lit('VfxLitFrontFlatTinted', 'albedo', 'VfxLitDimmed', 'Velocity'),
    'igc_actor_gbuff_lit_pbr_2sided_emissive_transparent': _vfx_lit(
        'VfxLitFrontIgc', 'roughness/emissive - emissive2 - metal albedo ao normal'),
    'igc_actor_gbuff_alpha_fresnel_blend_emissive_pbr': _vfx_lit(
        'VfxLitFrontIgcFresnel', 'roughness/emissive - emissive2 - metal albedo ao normal'),
    'Ideation_Hawezar_actor_transparent_softAlpha_pbr': _vfx_lit('VfxLitFrontSoftPbr', 'distortion albedo',
                                                                 samplers=['pass4']),
    'prop_transparent_distort_pbr': _vfx_lit('VfxLitFrontDistortPbr', 'distortion albedo', 'VfxLitOccludedUnlit'),
    'scene_fwd_trans_basic': _vfx_lit('VfxLitFrontEnv<VfxLitEnvSceneUvs>', light='VfxLitOccludedUnlit'),
    'prop_fwd_trans_basic': _vfx_lit('VfxLitFrontEnvFaded<VfxLitEnvPropUvs>'),
    'scene_fwd_trans_fresnelControl': _vfx_lit('VfxLitFrontEnvFresnel<VfxLitEnvPropUvs>', light='VfxLitOccludedUnlit'),
    'bloodTransformation_hlsl': _vfx_lit('VfxLitFrontBlood', '- - normal noise2 detail albedo - - - - noise roughness',
                                         'VfxLitDimmed', 'Velocity'),
}

#: The ports left unbuilt: a constant dielectric (no metal map; fully rough or black in most),
#: whose light the game's fast math folds (F/4 as pow5 * 0.24 + 0.01, F/pi as x * 0.96/pi +
#: 0.04/pi in the spots and the capsule), so a few pixels differ by 1-576 ulp (2048 on 356's).
_VFX_LIT_INEXACT = {'X1_SpiritRealm_Tainted', 'X1_SpiritRealm', 'IGC_POP_VAT_fire',
                    'IGC_POP_VAT_fire_DOFSupport_Dithering', 'magenta', 'lacuni_trapper_bola_hlsl',
                    'bloodTransformation_hlsl'}

#: The IGC lit PBR's clip mask.
TEXTURE_ROLES.update({i: 'tex%d' % i for i in (87,) if i not in TEXTURE_ROLES})


def _vfx_lit_surface_facing(slot):
    return {'FacingTwoSided': 'VfxLitFacingTwoSided', 'FacingAlways': 'VfxLitFacingAlways'}.get(
        facing(slot), 'VfxLitFacingNone')


@forward_translator(*_VFX_LIT_SURFACE_FRONTS)
def _vfx_lit_surface_ps(slot):
    if slot['retail'][0]['shader'] in _VFX_LIT_INEXACT:
        return None
    front, pairs, light, target, alpha, extra = _VFX_LIT_SURFACE_FRONTS[slot['retail'][0]['shader']]
    defines = ['D4_FWD_PAIR_%s=%d' % (name, k) for k, names in enumerate(pairs.split()) for name in names.split('/')
               if name != '-']
    # The blue noise's point sampler follows the exposure's.
    frame = _VFX_LIT_SURFACE_SAMPLERS[:1] + (['point'] if 40 in slot['retail'][0]['textures'] else []) + \
        _VFX_LIT_SURFACE_SAMPLERS[1:]
    count = sum(1 for r in slot['measured']['resources'] if r[0] == 1)
    names = (['material'] if count > len(frame) + len(extra) else []) + frame + extra
    graph = 'VfxActorTransparent%s<%s, %s, %s>' % ('Glow' if target == 'Glow' else '', front,
                                                   _vfx_lit_surface_facing(slot), light)
    root = {'Glow': 'vfx_forward_glow_ps_main', 'Velocity': 'vfx_forward_velocity_ps_main'}.get(target,
                                                                                               'vfx_forward_ps_main')
    return (root, [graph, alpha or alpha_test(slot)],
            defines + ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(names)])


# ---- V5 round 3 (fork V2) ----
# The vertex programs of the weapon trails, the mesh ropes, the portals and the unique effect
# actors (graphs/vertex/vfx/actor_unique.slang): V3's and V1's roots, VfxActorRawListUvs (V1)
# over a raw policy and a fresnel each.

#: Per program, by its first shader and permutation: its root form ('skin', 'rest', 'inst'),
#: its vertex animation (None, or a template over the frame), its raw policy (a template over
#: the unmoved space), the TEXCOORD its pairs start at, the pairs (as _v1_list_pairs reads
#: them) and the fresnel after them.
_V2_VS = {
    ('vfx_actor_weaponTrail_colorGradient_med', 0): ('skin', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7', 'VfxFresnelNone'),
    ('vfx_actor_weaponTrail_prop_colorGradient_scrollingShapeWrap_unlit', 0):
        ('skin', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6', 'VfxFresnelNone'),
    ('vfx_actor_weaponTrail', 0): ('rest', None, 'VfxActorUv0Raw<%s>', 9, '0 1 2 3 4 5', 'VfxFresnelNone'),
    ('treasuregoblin_fail_aethereal_meshes', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2', 'VfxFresnelNone'),
    ('treasuregoblin_portal_line_energy', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3', 'VfxFresnelNone'),
    ('PvP_invasionPortal_ring_V01', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3', 'VfxFresnelNone'),
    ('PvP_invasionPortal_flatCircle', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '[0] 1 2', 'VfxFresnelNone'),
    ('treasuregoblin_portal_shader_infusion', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '[0] [1]', 'VfxFresnelNone'),
    ('treasuregoblin_twistedSphere_closingFlare', 0): ('rest', None, 'VfxActorUv0Raw<%s>', 8, '[0]', 'VfxFresnelNone'),
    ('vfx_actor_weaponTrail_colorSingle_med', 0):
        ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 8', 'VfxFresnelNone'),
    ('vfx_actor_weaponTrail_vertexAnim', 0):
        ('inst', (3, 2, 7), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 [2] [3] 4 5 6 7 [7] 8 9', 'VfxFresnelNone'),
    ('vfx_actor_weaponTrail_fresnel_vertexAnim', 0):
        ('inst', (3, 2, 7), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 [2] [3] 4 5 6 7 [7] 8 9', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_unique_blend_pbr_lit_vertexAnim_clampNoise_emissiveFresnel', 0):
        ('inst', (3, 2, 8), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 [2] [3] 4 5 6 7 8 9 [7] [8] 10', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_unique_blend_pbr_lit_vertexAnim_clampNoise_emissiveFresnel', 1):
        ('inst', (4, 3, 9), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [8] [9] 11', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_unique_druid_storm', 0):
        ('inst', (3, 2, 8), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 [2] [3] 4 5 6 7 8 9 [7] [8] 10', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_unique_druid_storm', 1):
        ('inst', (4, 3, 9), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [8] [9] 11', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_unique_blend_unlit_vertexAnimation_ANDARIEL', 3):
        ('inst', (4, 3, 9), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [8] [9] 11', 'ActorFresnelPlain'),
    ('vfx_actor_unique_lightning_twoSided_noAA', 0): ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2', 'ActorFresnelPlain'),
    ('vfx_actor_unique_prismatic', 3):
        ('inst', None, 'VfxInstanceUv0ValuesRaw', 9, '0 1 2 3 4 5 6 [6] 7', 'VfxFresnelAlphaEmissive'),
    ('vfx_andariel_stormDamage_power', 2):
        ('inst', 'VfxStormSink<true, 3>', 'VfxInstancePositionValuesRaw', 9, '0 1 2 3 4 5 6 7', 'VfxFresnelNone'),
    ('vfx_andariel_stormDamage', 2):
        ('rest', 'VfxStormSink<false, 0>', 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 [3] 4 5', 'VfxFresnelNone'),
    ('vfx_andariel_stormDamage', 5):
        ('rest', 'VfxStormSink<false, 0>', 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4 [4] 5 6', 'VfxFresnelNone'),
    ('vfx_actor_unique_deathScreen_combined', 0): ('rest', None, 'VfxActorUv0Raw<%s>', 9, '0 1 2 3 4 5 6', 'VfxFresnelNone'),
    ('vfx_actor_unique_mephisto_bubble', 3):
        ('rest', 'VfxBubbleNoise', 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelEmissiveAlpha'),
    ('igc_blb_vfx_actor_unique_mephisto_bubble', 9):
        ('skin', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelEmissiveAlpha'),
    ('vfx_actor_unique_townPortal_windMesh', 3):
        ('skin', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 8 9 10 [9] 11', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_unique_townPortal_windMesh', 0):
        ('skin', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 8 9 [8] 10', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_unique_eliminateArea', 3):
        ('skin', (3, 2, 9), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 [2] [3] 4 5 6 7 8 9 10 [8] [9] 11',
         'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_unique_eliminateArea', 0):
        ('skin', (2, 1, 8), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 [1] [2] 3 4 5 6 7 8 9 [7] [8] 10', 'VfxFresnelColorAlphaEmissive'),
    ('vfx_actor_unique_hellPortal', 0):
        ('skin', (3, 2, 8), 'VfxActorOriginRaw<VfxActorUv0Raw<%s>, 16>', 8, '[0] [1] 2 3 [2] [3] [4] 5 6 7 8 [9] 10 11 [8]',
         'VfxFresnelNone'),
    ('IGC_BLB_vfx_actor_unique_hellPortal_topper', 0):
        ('skin', (1, 0, 5), 'VfxActorOriginRaw<VfxActorSpaceRaw<%s>, 13>', 7, '0 [0] 1 [1] 2 3 4 5 [6] 7 8 [5]', 'VfxFresnelNone'),
    ('vfx_actor_unique_townPortal', 0):
        ('skin', (3, 1, 6), 'VfxActorSpaceRaw<%s>', 7, '[0] 1 [2] [1] 3 [3] [4] 5 6 [7] [6]', 'VfxFresnelNone'),
    ('vfx_actor_uber_portal', 0):
        ('skin', (3, 2, 7), 'VfxActorOriginRaw<VfxActorUv01Raw<%s>, 17>', 9, '0 1 2 [2] 3 [3] 4 5 6 7 8 [7] 9 [10] 11',
         'VfxFresnelNone'),
    ('vfx_actor_uber_portal', 5):
        ('skin', (3, 2, 9), 'VfxActorOriginRaw<VfxActorUv01Raw<%s>, 18>', 10, '0 1 2 [2] 3 [3] 4 5 6 7 8 9 [9] 10 [11] 12',
         'VfxFresnelNone'),
    ('vfx_actor_unique_lilithCascade', 1):
        ('rest', 'VertexAnimThen<VertexWindNoise<WindNoiseRest, 3, 2, 5>, VfxVertexBloat>', 'VfxActorUv1Raw<%s>', 9,
         '0 1 2 [2] 3 [3] 4 5 6 [5] [6] 7 [8] [9] 10 11', 'VfxFresnelEmissiveAlpha'),
    ('treasuregoblin_portal_mesh_ring', 0):
        ('rest', (2, 1, 3), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 [1] 3 [2] [3] 4', 'VfxFresnelNone'),
    ('vfx_actor_unique_resurrect_godRay_actor_cameraFade', 3):
        ('inst', 'VfxNoisePush', 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 [6] 8', 'ActorFresnelPlain'),
    ('vfx_actor_unique_dark_shroud', 3):
        ('skin', None, 'VfxShroudFresnelRaw<VfxActorSpaceRaw<%s>, %s>', 8, '0 1 2 3 4 5 6 7 8 [7] 9', 'VfxFresnelNone'),
    ('vfx_actor_unique_volumetric_gradient_mesh', 0): ('inst', None, 'VfxActorPositionRaw<%s>', 8, '', 'VfxFresnelNone'),
    ('IGC_BLB_vfx_bossPortal_shader', 0):
        ('rest', 'VfxBossPortalSwell', 'VfxActorUv0Raw<%s>', 9, '0 1 2 3 4 5 6 7 8 9 10', 'VfxFresnelNone'),
    ('vfx_actor_unique_blend_uber_lit_pbr_vertexAnim_vrig_wings_skinEnabled_noDOF', 0):
        ('skin', 'VfxRigDrivenWind<2, 1, 5>', 'VfxActorPositionUv1Raw<%s>', 10, '0 1 [1] 2 [2] 3 4 5 6 [5] 7 [6] 8 9 10 11',
         'VfxFresnelColorAlphaEmissive'),
}
_V2_SPACE = {'skin': 'VfxActorSkinnedSpace', 'rest': 'VfxActorRestSpace', 'inst': 'VfxActorInstance'}
#: The wings' samplers: the driven rig's data and pivots take s0 and s1, the wind's s2 and s3.
_V2_SAMPLERS = {
    ('vfx_actor_unique_blend_uber_lit_pbr_vertexAnim_vrig_wings_skinEnabled_noDOF', 0): ['D4_S_material=s2', 'D4_S_point=s3'],
}

#: The mephisto bubble's soft-body VAT forms (roots/vfx/actor_unique_vs.slang), by (shader,
#: permutation): the pose and the frames read. uv1 raw at TEXCOORD7, the pairs from TEXCOORD9,
#: then the emissive's and the alpha's fresnel of the moved vertex.
_V2_VAT_VS = {
    ('igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd', 9): ('VatSkinned', 'VatOneFrame'),
    ('igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd_udim', 3): ('VatUnskinned', 'VatOneFrame'),
    ('igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd_udim', 7): ('VatUnskinned', 'VatTwoFrames'),
}


#: The mesh ropes on the forward trail's root (roots/vfx/trail_vs.slang), by shader: their raw
#: policy and pairs from TEXCOORD8. A list with a pair per meter (`p`, as _VFX_TRAIL_VS_PAIRS
#: spells them) goes through VfxRopeUvs, which reads the rope's length.
_V2_ROPE_VS = {
    'rope_additive': ('VfxRopeRaw', '0'),
    'rope_blend_lightning': ('VfxRopeColor1Raw', '0 1 2 3'),
    'rope_blend_chainLightning': ('VfxRopeRaw', '0 1 2 3 4 5'),
    'vfx_ropeOrTrail_blend_textureSet1_lit_pbr': ('VfxRopeRaw', '0 0p'),
}


#: The rogue's shadow clones (skinned), by shader: the raw policy around last frame's clip
#: position (TEXCOORD4) and the object point (TEXCOORD7), with the fresnel at TEXCOORD14. Their
#: pairs from TEXCOORD9 take uv0's first transform again last, so they go through
#: VfxActorCodedPairs.
_V2_CLONE_VS = {
    'vfx_actor_unique_rogue_shadowClone': 'VfxActorFresnelRaw<%s, VfxActorSkinnedSpace, ActorFresnelPlain, 14>',
    'vfx_actor_unique_rogue_shadowClone_ult': 'VfxActorFresnelRaw<%s, VfxActorSkinnedSpace, VfxFresnelEmissiveAlpha, 14>',
    'vfx_actor_unique_rogue_shadowClone_deathTrap':
        'VfxActorNormalFresnelRaw<%s, VfxActorSkinnedSpace, ActorFresnelPlain, 14>',
}


def _v2_coded_pairs(raw: str, first: int, pairs: str) -> str:
    """VfxActorCodedPairs of a pair list: `k` is transform k on uv0, `[k]` on uv1."""
    codes = [int(c.strip('[]')) * 2 + c.startswith('[') for c in pairs.split()]
    assert len(codes) <= 12 and max(codes) < 32, pairs
    packed = [sum(c << (5 * j) for j, c in enumerate(codes[at:at + 6])) for at in (0, 6)]
    return 'VfxActorCodedPairs<%s, %d, %d, %d, %d>' % (raw, first, len(codes), *packed)


def _v2_vs(slot):
    r = slot['retail'][0]
    clone = _V2_CLONE_VS.get(r['shader'])
    if clone is not None:
        raw = clone % 'VfxActorLastClipRaw<VfxActorPositionRaw<VfxActorSkinnedSpace>>'
        return 'actor_blend_vs_main', [_v2_coded_pairs(raw, 9, '[0] 1 2 3 [4] 5 6 [7] 0')]
    rope = _V2_ROPE_VS.get(r['shader'])
    if rope is not None:
        raw, pairs = rope
        if 'p' not in pairs:
            return 'vfx_trail_vs_main', ['VfxActorRawPairs<%s, 8, %d, %d, %d, %d>' % (raw, *_v1_list_pairs(pairs))]
        assert raw == 'VfxRopeRaw', raw
        codes = [int(c.rstrip('p')) * 2 + c.endswith('p') for c in pairs.split()]
        packed = [sum(c << (4 * j) for j, c in enumerate(codes[at:at + 7])) for at in (0, 7, 14)]
        return 'vfx_trail_vs_main', ['VfxRopeUvs<%d, %d, %d, %d>' % (len(codes), *packed)]
    vat = _V2_VAT_VS.get((r['shader'], r['perm']))
    if vat is not None:
        pose, frames = vat
        anim = 'VatSoftBody<%s>' % frames
        space = 'VfxVatSpace<%s, %s>' % (pose, anim)
        return 'actor_blend_vat_vs_main', ['VfxActorRawListUvs<%s, VfxActorUv1Raw<%s>, VfxFresnelEmissiveAlpha, 9, %d, %d, %d, %d>'
                                           % (space, space, *_v1_list_pairs('0 1 2 3 4 5 6 7 [6] 8')), pose, anim]
    form = _V2_VS.get((r['shader'], r['perm']))
    if form is None:
        return None
    kind, transforms, raw, first, pairs, fresnel = form
    space = _V2_SPACE[kind]
    # A tuple is the wind noise's transforms (of textures 100, 99 and 108), a string the anim.
    anim = transforms
    if isinstance(transforms, tuple):
        anim = ('VfxInstanceWindNoise<%d, %d, %d>' % transforms if kind == 'inst' else
                'VertexWindNoise<%s, %d, %d, %d>' % ('WindNoiseSkinned' if kind == 'skin' else 'WindNoiseRest', *transforms))
    # The wings' fresnel sees the moved point but the skinned normal, as V1's tornado's.
    moved = space if anim is None else '%s<%s, %s>' % (
        'VfxActorMovedPointSpace' if anim.startswith('VfxRigDrivenWind') else 'VfxActorMovedSpace', space, anim)
    raw = raw.replace('%s', space)
    if fresnel == 'VfxFresnelNone':
        graph = 'VfxActorRawPairs<%s, %d, %d, %d, %d, %d>' % (raw, first, *_v1_list_pairs(pairs))
    else:
        graph = 'VfxActorRawListUvs<%s, %s, %s, %d, %d, %d, %d, %d>' % (moved, raw, fresnel, first, *_v1_list_pairs(pairs))
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', [graph, anim or 'NoVertexAnim']
    if kind == 'rest':
        return 'actor_blend_pose_vs_main', [graph, 'ObjectRestPose<%s>' % (anim or 'NoVertexAnim')]
    if (r['shader'], r['perm']) in _V2_SAMPLERS:
        return 'actor_blend_anim_vs_main', [graph, anim], _V2_SAMPLERS[(r['shader'], r['perm'])]
    if anim is not None:
        return 'actor_blend_anim_vs_main', [graph, anim]
    return 'actor_blend_vs_main', [graph]


#: Every shader of these programs, the first ones and those that share them: each vertex
#: program of theirs is one of the table's.
vertex_translator(*sorted({s for s, _ in _V2_VS} | set(_V2_ROPE_VS) | set(_V2_CLONE_VS) | {s for s, _ in _V2_VAT_VS} | {
    'vfx_actor_weaponTrail_colorGradient_scrollingShapeWrap_med', 'vfx_actor_weaponTrail_unlit_colorGradient_scrollingShapeWrap',
    'vfx_actor_weaponTrail_blur', 'vfx_actor_weaponTrail_unlit', 'treasuregoblin_portal_fail_flatCircle',
    'invasionPortal_primary_V01', 'igc_mbv_vfx_actor_unique_mephisto_bubble', 'sprint_cat_spectral',
    'vfx_actor_unique_treasureGoblin_portal', 'vfx_actor_unique_treasureGoblin_portal_noZBuffer', 'vfx_actor_uber_portal_noDOF',
    'vfx_bossPortal_shader'}))(_v2_vs)


# ---- V5 round 3 (fork G) ----
# The flipbook blends' model surfaces (graphs/vfx/actor_flipbook.slang) under
# roots/vfx/particle_ps.slang: the flipbook particle's shape and policies on an effect actor.

#: The flipbook blends' samplers, the flipbook particle's: the ramp, the shape's, the exposure's,
#: the noises' and the scene depth's (s4).
_ACTOR_FLIPBOOK_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_vfxShapeSampler=s1', 'D4_S_exposureSampler=s2',
                            'D4_S_vfxNoiseSampler=s3']


#: The flipbook blends' forms by shader: per permutation, the flipbook particle's permutation
#: (_FLIPBOOK_PS: its distortion, noise and pair order) and the UV pairs where the vertex program
#: does not pack them in that order; and its form (IVfxActorFlipbookForm).
_ACTOR_FLIPBOOK_FORMS = {
    'actor_blend_flipbookBlend_unlit': ({2: (2, None), 3: (3, None), 5: (5, None)}, 'Plain'),
    'actor_blend_flipbookBlend_unlit_Max_de_jour': ({6: (2, None)}, 'Graded'),
    'actor_blend_flipbookBlend_unlit_vertexAnim': (
        {3: (3, dict(noise1=4, distortion=9, color=10, shape=11, dissolve=14))}, 'Plain'),
}


def _actor_flipbook_parts(slot):
    """The flipbook particle's distortion and noise, and the UV pairs: packed as the particle's
    after the frame step (TEXCOORD8.xy), so counted from TEXCOORD7 the first is 4."""
    r = slot['retail'][0]
    perms, form = _ACTOR_FLIPBOOK_FORMS[r['shader']]
    if r['perm'] not in perms:
        return None
    perm, sets = perms[r['perm']]
    parts, order = _FLIPBOOK_PS[perm]
    sets = sets or {n: 4 + k for k, n in enumerate(order.split())}
    distortion, noise = ('VfxParticle' + p for p in parts.split())
    return distortion, noise, 'VfxActorFlipbook' + form, ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()]


@forward_translator(*_ACTOR_FLIPBOOK_FORMS)
def _actor_flipbook_ps(slot):
    parts = _actor_flipbook_parts(slot)
    if parts is None:
        return None
    distortion, noise, form, pairs = parts
    return ('vfx_forward_ps_main', ['VfxActorFlipbookForward<%s, %s, VfxActorFlipbookDissolve, %s, VfxBlendFogPlain>' %
                                    (distortion, noise, form), alpha_test(slot)], pairs + _ACTOR_FLIPBOOK_SAMPLERS)


#: The lit flipbook blends by shader: the flipbook particle's permutation by theirs, and their
#: shadows (IVfxSimpleShadows).
_ACTOR_FLIPBOOK_LIT = {
    'actor_blend_flipbookBlend_lit': ({2: 2, 3: 3}, 'Fine'),
    'actor_blend_flipbookBlend_lit_environment_noShadow': ({2: 2, 3: 3}, 'None'),
}


@forward_translator(*_ACTOR_FLIPBOOK_LIT)
def _actor_flipbook_lit_ps(slot):
    r = slot['retail'][0]
    perms, light = _ACTOR_FLIPBOOK_LIT[r['shader']]
    if r['perm'] not in perms:
        return None
    parts, order = _FLIPBOOK_PS[perms[r['perm']]]
    distortion, noise = ('VfxParticle' + p for p in parts.split())
    pairs = ['D4_VFX_PAIR_%s=%d' % (n, 4 + k) for k, n in enumerate(order.split())]
    shadow = ['D4_S_passShadow=s5', 'D4_S_pass4=s6'] if light == 'Fine' else ['D4_S_pass4=s5']
    return ('vfx_forward_ps_main', ['VfxActorFlipbookLit<%s, %s, VfxActorFlipbookDissolve, VfxSimpleShadows%s>' %
                                    (distortion, noise, light), alpha_test(slot)],
            pairs + ['D4_S_rampSampler=s0', 'D4_S_vfxShapeSampler=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
                     'D4_S_vfxNoiseSampler=s4'] + shadow)


# The fog actors (graphs/vfx/actor_fog.slang).

#: Their forms by shader: shadows, lit by the sun's strength, faded over Env Soft Alpha Distance.
_ACTOR_FOG_FORMS = {
    'actor_transparent_fogEXT': ('Fine', True, True),
    'actor_transparent_fogEXT_noShadows': ('None', True, False),
    'actor_transparent_fogDUN': ('Fine', False, False),
}


@forward_translator(*_ACTOR_FOG_FORMS)
def _actor_fog_ps(slot):
    shadows, sunlit, fade = _ACTOR_FOG_FORMS[slot['retail'][0]['shader']]
    rest = (['D4_S_pass2=s1', 'D4_S_pass1=s2', 'D4_S_passShadow=s3', 'D4_S_pass4=s4'] if shadows == 'Fine' else
            ['D4_S_pass2=s1', 'D4_S_pass1=s2', 'D4_S_pass4=s3'])
    return ('vfx_forward_ps_main', ['VfxActorFog<VfxSimpleShadows%s, %s, %s>' % (shadows, str(sunlit).lower(),
                                                                                str(fade).lower()), alpha_test(slot)],
            ['D4_S_material=s0'] + rest)


# The cinematics' footage planes (graphs/vfx/actor_footage.slang).

@forward_translator('IGC_Footage')
def _actor_footage_ps(slot):
    return ('vfx_forward_ps_main', ['VfxActorFootage', alpha_test(slot)],
            ['D4_S_material=s0', 'D4_S_pass2=s1', 'D4_S_pass1=s2', 'D4_S_pass4=s3'])


@forward_translator('IGC_Footage_CamFacing')
def _actor_footage_atlas_ps(slot):
    return ('vfx_forward_ps_main', ['VfxActorFootageAtlas', alpha_test(slot)],
            ['D4_S_material=s0', 'D4_S_pass2=s1', 'D4_S_pass1=s2', 'D4_S_rampSampler=s3', 'D4_S_pass4=s4'])


#: The procedural footage planes' UV sets by shader and permutation: the environment
#: translucent's; the camera-facing form's two places on.
_FOOTAGE_PLANE_SETS = {
    ('IGC_footage_plane_procedural_noise_transparent_uber_pbr_lit', 2):
        dict(normal=0, noise1=1, metal=2, mask=3, distortion=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9),
    ('IGC_footage_plane_procedural_noise_transparent_uber_pbr_lit_cam_facing', 2):
        dict(normal=2, noise1=3, metal=4, mask=5, distortion=6, color=7, shape=8, colorMask=9, shapeAlt=10, dissolve=11),
}


@forward_translator(*{shader for shader, _ in _FOOTAGE_PLANE_SETS})
def _footage_plane_ps(slot):
    # Fork B's simply lit uber, its alpha raised, its shadows the per-pixel light's cube bias.
    r = slot['retail'][0]
    sets = _FOOTAGE_PLANE_SETS.get((r['shader'], r['perm']))
    if sets is None:
        return None
    actor, noise, distortion = vfx_actor_policies(slot)
    actor = 'VfxActorCamFacing' if r['shader'].endswith('_cam_facing') else actor
    return ('vfx_forward_ps_main', ['VfxActorFootagePlane<%s, %s, %s, VfxSimpleMappedFine<VfxPbrMapped>>' %
                                    (actor, noise, distortion), alpha_test(slot)],
            vfx_pairs(sets, slot) + _VFX_BLEND_SIMPLE_SAMPLERS)


# The noise-additive ubers (graphs/vfx/actor_noise_additive.slang): the values on TEXCOORD7.

#: Their UV pairs by shader and permutation, read from the pixel programs.
_NOISE_ADDITIVE_SETS = {
    ('vfx_actor_transparent_uber_pbr_unlit_noiseAdditive', 1):
        dict(noise1=1, noise2=2, mask=4, distortion=5, color=6, shape=7, colorMask=8, shapeAlt=9, dissolve=10),
    ('vfx_actor_transparent_uber_pbr_unlit_noiseAdditive_vertexAnim', 1):
        dict(noise1=0, noise2=1, distortion=6, color=7, shape=9, shapeAlt=11, mask=14, colorMask=15, dissolve=16),
}


@forward_translator(*{shader for shader, _ in _NOISE_ADDITIVE_SETS})
def _noise_additive_ps(slot):
    r = slot['retail'][0]
    sets = _NOISE_ADDITIVE_SETS.get((r['shader'], r['perm']))
    if sets is None:
        return None
    return ('vfx_forward_ps_main', ['VfxActorNoiseAdditiveUnlit<VfxActorVertex, VfxDistortionMapped, VfxBlendFogPlain>',
                                    alpha_test(slot)],
            vfx_pairs(sets, slot) + ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
                                     'D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


# The translucent effect actors (graphs/vfx/actor_translucent.slang).

#: Their UV pairs by shader and permutation, read from the pixel programs.
_TRANSLUCENT_SETS = {
    ('environmentVFX_actor_transparent_lit_noShadows_translucent', 0):
        dict(normal=0, noise1=1, metal=2, mask=3, color=4, shape=5, colorMask=6, shapeAlt=7, dissolve=8),
    ('environmentVFX_actor_transparent_lit_noShadows_translucent', 2):
        dict(normal=0, noise1=1, metal=2, mask=3, distortion=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9),
    ('environmentVFX_actor_transparent_lit_noShadows_translucent', 3):
        dict(normal=0, noise1=1, noise2=2, metal=3, mask=4, distortion=5, color=6, shape=7, colorMask=8, shapeAlt=9,
             dissolve=10),
    ('environmentVFX_actor_transparent_lit_noShadows_translucent_vertexAnim', 3):
        dict(noise1=0, noise2=1, distortion=6, color=7, shape=9, shapeAlt=11, normal=12, metal=13, mask=14, colorMask=15,
             dissolve=16),
    ('vfx_actor_transparent_uber_pbr_lit_noiseAdditive', 1):
        dict(normal=0, noise1=1, noise2=2, metal=3, mask=4, distortion=5, color=6, shape=7, colorMask=8, shapeAlt=9,
             dissolve=10),
    ('vfx_actor_transparent_uber_pbr_lit_noiseAdditive_vertexAnim', 1):
        dict(noise1=0, noise2=1, distortion=6, color=7, shape=9, shapeAlt=11, normal=12, metal=13, mask=14, colorMask=15,
             dissolve=16),
}

#: Their values, shape, light and facing by shader: the noise-additive's shape (its noises
#: always both), shadows and the skinned form's dye.
_TRANSLUCENT_FORMS = {
    'environmentVFX_actor_transparent_lit_noShadows_translucent': (
        'VfxActorVertex', None, 'VfxTranslucentUnshadowed', 'VfxLitFacingNone'),
    'environmentVFX_actor_transparent_lit_noShadows_translucent_vertexAnim': (
        'VfxActorVertex', None, 'VfxTranslucentUnshadowed', 'VfxLitFacingNone'),
    'vfx_actor_transparent_uber_pbr_lit_noiseAdditive': (
        'VfxActorVertex', 'VfxShaperAdditive', 'VfxTranslucentShadowed', 'VfxLitFacingTwoSided'),
    'vfx_actor_transparent_uber_pbr_lit_noiseAdditive_vertexAnim': (
        'VfxActorSkinned', 'VfxShaperAdditive', 'VfxTranslucentShadowed', 'VfxLitFacingNone'),
}


@forward_translator(*_TRANSLUCENT_FORMS)
def _translucent_ps(slot):
    r = slot['retail'][0]
    sets = _TRANSLUCENT_SETS.get((r['shader'], r['perm']))
    if sets is None:
        return None
    values, shaper, light, facing = _TRANSLUCENT_FORMS[r['shader']]
    textures = r['textures']
    shaper = shaper or 'VfxShaperBlend<%s>' % ('VfxNoiseTwo' if 98 in textures else 'VfxNoiseOne')
    distortion = 'VfxDistortionMapped' if 105 in textures else 'VfxDistortionOff'
    samplers = (_VFX_BLEND_SIMPLE_SAMPLERS if light == 'VfxTranslucentShadowed' else
                ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
                 'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6'])
    return ('vfx_forward_ps_main', ['VfxActorBlendTranslucent<%s, %s, %s, %s, %s>' % (values, shaper, distortion, light, facing),
                                    alpha_test(slot)], vfx_pairs(sets, slot) + samplers)


# The cinematics' motion-vector flipbook (graphs/vfx/actor_igc_flipbook.slang): the exposure
# and the fog volumes' far depth share s1, the reflections' cubes read through s3.
@forward_translator('IGC_vfx_flipbookAtlas_mv_6d')
def _igc_flipbook_ps(slot):
    return ('vfx_forward_ps_main', ['VfxActorIgcFlipbook', alpha_test(slot)],
            ['D4_S_material=s0', 'D4_S_exposureSampler=s1', 'D4_S_pass1=s2', 'D4_S_pass3=s3', 'D4_S_pass4=s4'])


# Fork A's lit uber with no shadow map and no cloud shadow (graphs/vfx/actor_blend_lit_clear.slang):
# its sets from the program, the reflections' cubes through the noise's sampler.
@forward_translator('vfx_actor_transparent_lit_noShadows_environment')
def _vfx_blend_lit_clear_ps(slot):
    return _vfx_blend_lit_graph(slot, (None, 'VfxFormAlphaTest', 'VfxPbrMaterial', 'VfxLitFacingNone', 'VfxBlendLitClear'),
                                ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
                                 'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6'])


# ---- V5 round 3 (fork U) ----
# The unique effect actors drawn forward (roots/vfx/particle_ps.slang): the god rays
# (graphs/vfx/actor_godray.slang), the portals, the barriers, the shadow clones and the other
# one-of-a-kind surfaces. Each map's UV pair, from TEXCOORD8, is read from the pixel program.

#: The unlit uber's samplers as the rigid god rays bind them: the ramp, the material's, the
#: exposure's, the shape's, the noises' and the scene depth's.
_UNIQUE_UNLIT_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
                          'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']

#: The god rays' UV sets by permutation.
_GODRAY_UV_SETS = {
    0: dict(noise1=0, color=1, shape=2, shapeAlt=3, colorMask=4, dissolve=5),
    1: dict(noise1=0, noise2=1, color=2, shape=3, shapeAlt=4, colorMask=5, dissolve=6),
    3: dict(distortion=0, noise1=1, noise2=2, color=3, shape=4, shapeAlt=5, colorMask=6, dissolve=7),
}
_GODRAY_FORMS = {'vfx_actor_env_godray': 'VfxGodrayEnv', 'vfx_actor_ToD_godray': 'VfxGodrayTimeOfDay'}


@forward_translator(*_GODRAY_FORMS)
def _godray_ps(slot):
    r = slot['retail'][0]
    sets = _GODRAY_UV_SETS.get(r['perm'])
    if sets is None:
        return None
    _, noise, distortion = vfx_actor_policies(slot)
    return ('vfx_forward_ps_main', ['VfxActorGodray<%s, %s, %s>' % (noise, distortion, _GODRAY_FORMS[r['shader']]),
                                    alpha_test(slot)], vfx_pairs(sets, slot) + _UNIQUE_UNLIT_SAMPLERS)


forward_translator('vfx_actor_unique_resurrect_godRay_actor_cameraFade')(lambda slot: slot['retail'][0]['perm'] == 3 and (
    'vfx_forward_ps_main', ['VfxActorCameraFaded<VfxNoiseTwo, VfxDistortionMapped>', alpha_test(slot)],
    vfx_pairs(dict(noise1=0, noise2=1, mask=3, distortion=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9), slot) +
    _UNIQUE_UNLIT_SAMPLERS) or None)

#: The uber portal's UV sets by permutation (graphs/vfx/actor_portal.slang); its world position
#: rides the last TEXCOORD, its noises' and shape's transforms CBMatTex rows 0, 4 and 32.
_PORTAL_UV_SETS = {
    0: dict(height1=8, height2=9, color=10, ring=14, mask=15, dissolve=16),
    5: dict(distortion=10, height1=11, height2=12, color=13, ring=17, mask=18, dissolve=19),
}
_PORTAL_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_portalColorSampler=s3',
                    'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']


@forward_translator('vfx_actor_uber_portal', 'vfx_actor_uber_portal_noDOF')
def _portal_ps(slot):
    sets = _PORTAL_UV_SETS.get(slot['retail'][0]['perm'])
    rows = sorted(r for r in slot['measured']['rows'].get('cb8', []) if isinstance(r, int))
    if sets is None or rows != [0, 1, 4, 5, 32, 33]:
        return None
    distortion = 'VfxDistortionMapped' if 'distortion' in sets else 'VfxDistortionOff'
    return ('vfx_forward_ps_main', ['VfxActorPortal<%s>' % distortion, alpha_test(slot)],
            vfx_pairs(sets, slot) + ['D4_PORTAL_WORLD=%d' % last_texcoord(slot)] + _PORTAL_SAMPLERS)


#: The player proximity barriers' UV sets and forms (graphs/vfx/actor_barrier.slang); the
#: distortion's and the dissolve's CBMatTex rows are the program's third and fourth transforms.
_BARRIER_FORMS = {
    'vfx_actor_playerProximityBarrier':
        ('VfxBarrierPlain', dict(color=9, shape=11, shapeAlt=13, mask=15, colorMask=16)),
    'vfx_actor_playerProximityBubbleBarrier':
        ('VfxBarrierBubble', dict(mask=4, color=6, shape=7, colorMask=8, shapeAlt=9)),
}


@forward_translator(*_BARRIER_FORMS)
def _barrier_ps(slot):
    r = slot['retail'][0]
    rows = sorted(x for x in slot['measured']['rows'].get('cb8', []) if isinstance(x, int))
    if r['perm'] != 0 or len(rows) != 8 or rows[:4] != [0, 1, 4, 5]:
        return None
    form, sets = _BARRIER_FORMS[r['shader']]
    return ('vfx_forward_ps_main', ['VfxActorProximityBarrier<%s>' % form, alpha_test(slot)],
            vfx_pairs(sets, slot) + ['D4_MATTEX_BARRIER_DISTORTION=%d' % rows[4], 'D4_MATTEX_BARRIER_DISSOLVE=%d' % rows[6]] +
            _UNIQUE_UNLIT_SAMPLERS)


#: The rogue's shadow clones (graphs/vfx/actor_clone.slang), on the opaque layer with their
#: velocity: their forms, and their pairs as fork V2's vertex program packs them (the alpha's
#: dissolve on uv1, the colour's on uv0); noises and mask through CBMatTex rows 4, 8 and 12.
_CLONE_FORMS = {'vfx_actor_unique_rogue_shadowClone': 'VfxClonePlain', 'vfx_actor_unique_rogue_shadowClone_ult': 'VfxCloneUlt',
                'vfx_actor_unique_rogue_shadowClone_deathTrap': 'VfxCloneDeathTrap'}
_CLONE_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
                   'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6']


@forward_translator(*_CLONE_FORMS)
def _clone_ps(slot):
    r = slot['retail'][0]
    rows = sorted(x for x in slot['measured']['rows'].get('cb8', []) if isinstance(x, int))
    if r['perm'] != 0 or rows != [4, 5, 8, 9, 12, 13]:
        return None
    return ('vfx_forward_velocity_ps_main', ['VfxActorShadowClone<%s>' % _CLONE_FORMS[r['shader']], alpha_test(slot)],
            vfx_pairs(dict(dissolve=2, emissive=6, color=7, colorMask=8, shape=9, dissolve2=10), slot) + _CLONE_SAMPLERS)


#: The parallax portals (graphs/vfx/actor_parallax_portal.slang); noise 1's UV at TEXCOORD7.
forward_translator('vfx_actor_unique_townPortal', 'vfx_actor_unique_treasureGoblin_portal',
                   'vfx_actor_unique_treasureGoblin_portal_noZBuffer')(lambda slot: slot['retail'][0]['perm'] == 0 and (
    'vfx_forward_ps_main', ['VfxActorParallaxPortal', alpha_test(slot)],
    vfx_pairs(dict(noise2=0, mask=4, color=5, shape=7), slot) +
    ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pomSampler=s3', 'D4_S_vfxNoiseSampler=s4',
     'D4_S_emissiveMaskSampler=s5', 'D4_S_pass4=s6']) or None)

#: The hell portal (graphs/vfx/actor_portal.slang); its origin and world position ride TEXCOORD16..17.
forward_translator('vfx_actor_unique_hellPortal')(lambda slot: slot['retail'][0]['perm'] == 0 and (
    'vfx_forward_ps_main', ['VfxActorHellPortal', alpha_test(slot)],
    vfx_pairs(dict(noise1=0, noise2=1, mask=6, height1=7, color=8, height2=9, shape=11, emberMask=12, ring=13), slot) +
    ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3',
     'D4_S_emissiveMaskSampler=s4', 'D4_S_pass4=s5']) or None)

#: The hell portal's topper (graphs/vfx/actor_portal.slang); origin and world position at TEXCOORD13..14.
forward_translator('IGC_BLB_vfx_actor_unique_hellPortal_topper')(lambda slot: slot['retail'][0]['perm'] == 0 and (
    'vfx_forward_ps_main', ['VfxActorHellPortalTopper', alpha_test(slot)],
    vfx_pairs(dict(index=2, height1=3, height2=4, shape=6, ring=7, emberMask=8), slot) +
    ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3',
     'D4_S_portalIndexSampler=s4', 'D4_S_pass4=s5']) or None)

#: The volumetric gradient (graphs/vfx/actor_volume.slang); the object position at TEXCOORD7.
forward_translator('vfx_actor_unique_volumetric_gradient_mesh')(lambda slot: slot['retail'][0]['perm'] == 0 and (
    'vfx_forward_ps_main', ['VfxActorVolumeGradient', alpha_test(slot)], ['D4_S_exposureSampler=s0', 'D4_S_pass4=s1']) or None)

#: The unique forward ubers (graphs/vfx/actor_blend_unique.slang), by shader and permutation: the
#: actor, distortion, form and own step policies and the UV sets. The elimination area's pass
#: tests the stencil; the pixel program does not see it.
_BLEND_UNIQUE = {
    ('vfx_actor_unique_prismatic', 3): ('VfxActorFlatValues', 'VfxDistortionMapped', 'VfxFormAlphaTest', 'VfxUniquePrismatic',
                                        dict(normal=2, noise1=3, noise2=4, mask=5, distortion=6, color=7, shape=8, shapeAlt=9,
                                             dissolve=10)),
    ('vfx_actor_transparent_emissive_unlit_twoSided_UV2PolarDissolve', 0):
        ('VfxActorFlatValues', 'VfxDistortionOff', 'VfxFormAlphaTest', 'VfxUniquePolarDissolve',
         dict(noise1=2, color=3, shape=4, shapeAlt=5, colorMask=6, dissolve=7, mask=8)),
    ('vfx_actor_transparent_emissive_unlit_twoSided_UV2PolarDissolve', 1):
        ('VfxActorFlatValues', 'VfxDistortionOff', 'VfxFormAlphaTest', 'VfxUniquePolarDissolve',
         dict(noise1=2, noise2=3, mask=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9)),
    ('vfx_actor_unique_blend_unlit_vertexAnimation_ANDARIEL', 3):
        ('VfxActorVertex', 'VfxDistortionMapped', 'VfxFormAlphaTest', 'VfxUniqueSwipe',
         dict(swipe=0, noise1=1, noise2=2, mask=7, distortion=8, color=9, shape=10, colorMask=12, shapeAlt=13, dissolve=15)),
    ('vfx_actor_unique_eliminateArea', 0):
        ('VfxActorSkinned', 'VfxDistortionTwoMaps', 'VfxFormVertexAnim', 'VfxUniqueEliminateArea',
         dict(noise1=0, mask=5, distortion=6, distortion2=7, color=8, shape=9, colorMask=11, shapeAlt=12, dissolve=14)),
    ('vfx_actor_unique_eliminateArea', 3):
        ('VfxActorSkinned', 'VfxDistortionTwoMaps', 'VfxFormVertexAnim', 'VfxUniqueEliminateArea',
         dict(noise1=0, noise2=1, mask=6, distortion=7, distortion2=8, color=9, shape=10, colorMask=12, shapeAlt=13,
              dissolve=15)),
}


@forward_translator(*sorted({s for s, _ in _BLEND_UNIQUE}))
def _blend_unique_ps(slot):
    r = slot['retail'][0]
    form = _BLEND_UNIQUE.get((r['shader'], r['perm']))
    if form is None:
        return None
    actor, distortion, tested, unique, sets = form
    _, noise, _ = vfx_actor_policies(slot)
    extra = []
    if unique == 'VfxUniquePolarDissolve':
        # Its dissolve's transform: the first CBMatTex row the program reads.
        rows = sorted(x for x in slot['measured']['rows'].get('cb8', []) if isinstance(x, int))
        if len(rows) != 2:
            return None
        extra = ['D4_MATTEX_POLAR_DISSOLVE=%d' % rows[0]]
    return ('vfx_forward_ps_main', ['VfxActorBlendUnique<%s, %s, %s, %s, VfxBlendFogPlain, %s>' %
                                    (actor, noise, distortion, tested, unique), alpha_test(slot)],
            vfx_pairs(sets, slot) + _UNIQUE_UNLIT_SAMPLERS + extra)


#: The treasure goblin's and the invasion's portal surfaces (graphs/vfx/actor_custom.slang): each
#: material its own body; the colour gradient (tex 11), where read, takes s3 before the scene depth.
_CUSTOM_BODIES = {
    'invasionPortal_primary_V01': 'VfxCustomInvasionPortal',
    'PvP_invasionPortal_flatCircle': 'VfxCustomInvasionCircle',
    'PvP_invasionPortal_ring_V01': 'VfxCustomInvasionRing',
    'treasuregoblin_fail_aethereal_meshes': 'VfxCustomAethereal',
    'treasuregoblin_portal_fail_flatCircle': 'VfxCustomFailCircle',
    'treasuregoblin_portal_line_energy': 'VfxCustomLineEnergy',
    'treasuregoblin_portal_mesh_ring': 'VfxCustomMeshRing',
    'treasuregoblin_portal_shader_infusion': 'VfxCustomInfusion',
    'treasuregoblin_twistedSphere_closingFlare': 'VfxCustomClosingFlare',
}


@forward_translator(*_CUSTOM_BODIES)
def _custom_ps(slot):
    r = slot['retail'][0]
    if r['perm'] != 0:
        return None
    graded = ['D4_S_vfxNoiseSampler=s3', 'D4_S_pass4=s4'] if 11 in r['textures'] else ['D4_S_pass4=s3']
    return ('vfx_forward_ps_main', ['VfxActorCustom<%s>' % _CUSTOM_BODIES[r['shader']], alpha_test(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2'] + graded)


# ---- V5 round 3 (fork V3) ----
# The forward model surfaces' vertex programs outside the ubers: the ghosts, the transparent PBR
# and fresnel actors, the flipbook blends, the fog actors and a few singles
# (graphs/vertex/vfx/actor_forward.slang), on V3's and V1's roots and the instanced root with a
# normal frame (roots/vfx/actor_forward_vs.slang): VfxActorColorPairs over a colour, a raw
# policy and the pairs.

_V3F_GHOST = 'VfxGhostDrift<VfxGhostActorFrame, %d, %s>'
_V3F_FLIPBOOK = 'VfxFlipbookStepRaw<VfxActorSpaceRaw<%s>>'
#: Per program, by a shader and permutation of its: its root form ('skin', 'rest', 'inst', or
#: 'instFrame' with the instance's normal frame), its vertex animation (None or the anim), its
#: raw policy (over the unmoved space, %s), the TEXCOORD its pairs start at, the pairs (`k`
#: transform k on uv0, `[k]` on uv1) and the colour on COLOR0 (None: the root's fade, or none).
_V3F_VS = {
    ('monster_ghost2', 3): ('skin', _V3F_GHOST % (4, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4 5', None),
    ('monster_ghost2', 6): ('skin', _V3F_GHOST % (4, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4 5', None),
    ('monster_ghost2', 0): ('skin', _V3F_GHOST % (3, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4', None),
    ('item_ghost', 0): ('skin', _V3F_GHOST % (2, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3', None),
    ('mount_ghost_armor', 0): ('skin', _V3F_GHOST % (3, 'true'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4', None),
    ('scene_fwd_emis_ghost', 0):
        ('inst', 'VfxGhostDrift<VfxGhostInstanceFrame, 0, false>', 'VfxInstancePositionValuesRaw', 9, '0', None),
    ('npc_druid_rep_spirit', 0):
        ('skin', 'VfxSpiritDrift', 'VfxActorNormalAtRaw<VfxSkinnedPositionUvsRaw, 10>', 11, '0 1 2 3 4', 'VfxVertexColor'),
    ('akarat_goldenGhost', 0): ('skin', None, 'VfxActorPositionRaw<%s>', 8, '[0] 1 2 3 0', None),
    ('akarat_goldenGhost_hair', 0):
        ('skin', 'VfxHairSway<8>', 'VfxActorPositionUv1Raw<%s>', 9, '[0] [1] 2 3 4 5 6 [7] [8] 0 9', None),
    ('npc_mirage', 0): ('skin', 'VfxMirageNoise<2>', 'VfxActorSpaceRaw<%s>', 8, '0', None),
    ('X1_SpiritRealm', 0):
        ('skin', None, 'VfxActorFresnelRaw<VfxActorPositionRaw<%s>, %s, VfxFresnelSpiritRealm, 9>', 8, '0 1', None),
    ('Weapon_firstKhazra_Shadow', 0):
        ('skin', None, 'VfxActorFresnelRaw<VfxActorSpaceRaw<%s>, %s, VfxFresnelShadow, 9>', 7, '0 1 2', 'VfxVertexColor'),
    ('actor_gizmo_distanceScaling', 0):
        ('rest', None, 'VfxActorFresnelRaw<VfxRestLastClipRaw<VfxActorSpaceRaw<%s>>, %s, VfxFresnelEmissive, 9>', 8, '0 1',
         'VfxVertexColor'),
    ('Obscurer', 0): ('rest', None, 'VfxViewOriginRaw', 8, '', None),
    ('actor_transparent_pbr', 0): ('skin', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3 4 5 6', None),
    ('npc_transparent', 0): ('skin', None, 'VfxActorPositionRaw<%s>', 8, '0 1 2 3 4 5', None),
    ('actor_transparent_pbr_doublesided', 0): ('skin', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3 4 5', None),
    ('actor_transparent_ghost', 0): ('skin', None, 'VfxActorUv0Raw<%s>', 8, '0', None),
    ('X1_SpiritRealm_Tainted', 0): ('skin', None, 'VfxActorSpaceRaw<%s>', 7, '0', None),
    ('death_damageType_firePseudo_hell', 0): ('skin', None, 'VfxActorUv0Raw<%s>', 8, '0 1 2 3 4 [5] 6 7', None),
    ('monster_transparent', 0):
        ('skin', None, 'VfxActorNormalAtRaw<VfxSkinnedPositionUvsRaw, 11>', 12, '0 1 2 3', 'VfxVertexColor'),
    ('actor_gBuffer_lit_vertexAnimation_additiveMask', 5):
        ('skin', 'VertexWindNoise<WindNoiseSkinned, 3, 2, 6>', 'VfxActorSpaceRaw<%s>', 8,
         '0 1 2 [2] 3 [3] 4 5 6 7 [6] 8 9 10 [9] 11 12', 'VfxVertexColor'),
    ('actor_add_trans', 0): ('skin', None, 'VfxActorSpaceRaw<%s>', 7, '0', 'VfxSecondVertexColor'),
    ('actor_transparent_fresnel_am2x_cGrad_uvDist1_shapeMask', 0):
        ('skin', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3', 'VfxSecondVertexColor'),
    ('actor_blend_trans_am_cGrad', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3 4', None),
    ('actor_transparent_fresnel_am2x_cGrad_uvDist1_supersoft', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3', None),
    ('witch_fireball_proj_sphere_deletewhenyoucan', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3 4', None),
    ('actor_transparent_fresnel_am2x_cGrad_uvDist2_2side', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3 4', None),
    ('actor_transparent_oneSided_fresnel_am2x_cGrad_uvDist1_shapeMask', 0):
        ('rest', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3', 'VfxSecondVertexColor'),
    ('actor_blend_trans_cGrad', 1): ('rest', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2', 'VfxSecondVertexColor'),
    ('actor_transparent_fogDUN', 0): ('instFrame', None, 'VfxNoRaw', 7, '0 1', 'VfxVertexColor'),
    ('actor_blend_flipbookBlend_unlit', 2): ('rest', None, _V3F_FLIPBOOK, 9, '0 1 2 3', 'VfxVertexColor'),
    ('actor_blend_flipbookBlend_unlit', 3): ('rest', None, _V3F_FLIPBOOK, 9, '0 1 2 3 4', 'VfxVertexColor'),
    ('actor_blend_flipbookBlend_unlit', 5): ('rest', None, _V3F_FLIPBOOK, 9, '0 1 2 3 4 5', 'VfxVertexColor'),
    ('actor_blend_flipbookBlend_unlit_Max_de_jour', 6): ('skin', None, _V3F_FLIPBOOK, 9, '0 1 2 3', 'VfxVertexColor'),
    ('actor_blend_flipbookBlend_lit', 2): ('rest', None, _V3F_FLIPBOOK, 9, '0 1 2 3', 'VfxVertexColor'),
    ('actor_blend_flipbookBlend_lit', 3): ('rest', None, _V3F_FLIPBOOK, 9, '0 1 2 3 4', 'VfxVertexColor'),
    ('actor_blend_flipbookBlend_unlit_vertexAnim', 3):
        ('rest', 'VertexWindNoise<WindNoiseRest, 2, 1, 6>', _V3F_FLIPBOOK, 9, '0 1 [1] 2 [2] 3 4 5 6 [6] 7', 'VfxVertexColor'),
}
_V3F_SPACE = {'skin': 'VfxActorSkinnedSpace', 'rest': 'VfxActorRestSpace', 'inst': 'VfxActorInstance',
              'instFrame': 'VfxActorInstance'}


def _v3f_pairs(colour: str, raw: str, first: int, pairs: str) -> str:
    """VfxActorColorPairs of a pair list: its codes (transform * 2, + 1 on uv1) six to a word."""
    codes = [int(c.strip('[]')) * 2 + c.startswith('[') for c in pairs.split()]
    assert len(codes) <= 18 and max(codes, default=0) < 32, pairs
    packed = [sum(c << (5 * j) for j, c in enumerate(codes[at:at + 6])) for at in (0, 6, 12)]
    return 'VfxActorColorPairs<%s, %s, %d, %d, %d, %d, %d>' % (colour, raw, first, len(codes), *packed)


def _v3f_vs(slot):
    form = next((_V3F_VS[(r['shader'], r['perm'])] for r in slot['retail'] if (r['shader'], r['perm']) in _V3F_VS), None)
    # `actor_blend_trans` passes its fade on COLOR2, which the interpolants have no setter for.
    if form is None:
        return None
    kind, anim, raw, first, pairs, colour = form
    graph = _v3f_pairs(colour or 'VfxNoColor', raw.replace('%s', _V3F_SPACE[kind]), first, pairs)
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', [graph, anim or 'NoVertexAnim']
    if kind == 'instFrame':
        return 'actor_blend_instanced_frame_vs_main', [graph, normal_frame(slot), anim or 'NoVertexAnim']
    if kind == 'rest':
        return 'actor_blend_pose_vs_main', [graph, 'ObjectRestPose<%s>' % (anim or 'NoVertexAnim')]
    if anim is not None:
        return 'actor_blend_anim_vs_main', [graph, anim]
    return 'actor_blend_vs_main', [graph]


vertex_translator(*sorted({s for s, _ in _V3F_VS} | {
    'monster_ghost_hollowSwipe', 'monster_ghost', 'mount_ghost', 'global_keyhole', 'actor_transparent_pbr_erode',
    'actor_fireball_sphereExplosion', 'actor_transparent_fogEXT', 'actor_transparent_fogEXT_noShadows',
    'actor_blend_flipbookBlend_lit_environment_noShadow', 'actor_blend_trans'}))(_v3f_vs)


# ---- V5 round 3 (fork H) ----
# The tail of round 3's model surfaces, each shader a graph of its own: the old fresnel actors
# (graphs/vfx/actor_fresnel.slang), the weapon's shadow (weapon_shadow.slang), the world boss's
# spawn pools and their lit pieces (world_boss_pool.slang, world_boss_lit.slang), the fogged cut-outs
# (actor_obscurer.slang), the scenes' unlit surfaces (scene_unlit.slang, on the velocity root),
# the death screen, the cinematics' forward surfaces, the school fire, the scale wipe and the
# forward dissolve by texture (death_screen, igc_forward, school_fire, prop_wipe,
# actor_blend_lit_unique.slang).
# Per shader: its graph and its samplers' registers, by the role the graph reads them in.

#: The fresnel actors' samplers: the exposure, the gradient, the maps, the scene's depth.
_H_FRESNEL_SAMPLERS = 'exposureSampler=s0 gradientSampler=s1 material=s2 pass4=s3'
#: The scenes' unlit samplers: the maps, the exposure, the blue noise.
_H_SCENE_SAMPLERS = 'material=s0 exposureSampler=s1 point=s2'
#: The world boss's lit pieces' samplers: the damage ramp, the maps, the exposure, the frame's.
_H_BOSS_LIT_SAMPLERS = 'rampSampler=s0 material=s1 exposureSampler=s2 pass1=s3 pass2=s4 pass3=s5 passShadow=s6 pass4=s7'

_H_PS = {
    'actor_add_trans': ('VfxActorAddTrans', 'material=s0 exposureSampler=s1 pass4=s2'),
    'actor_blend_trans_cGrad': ('VfxActorBlendTrans', _H_FRESNEL_SAMPLERS),
    'actor_blend_trans_am_cGrad': ('VfxActorBlendTransAm', _H_FRESNEL_SAMPLERS),
    'actor_fireball_sphereExplosion': ('VfxActorFireball', _H_FRESNEL_SAMPLERS),
    'witch_fireball_proj_sphere_deletewhenyoucan':
        ('VfxWitchFireball', 'exposureSampler=s0 vfxShapeSampler=s1 gradientSampler=s2 material=s3 pass4=s4'),
    'actor_transparent_fresnel_am2x_cGrad_uvDist1_supersoft': ('VfxActorFresnelSupersoft', _H_FRESNEL_SAMPLERS),
    'actor_transparent_fresnel_am2x_cGrad_uvDist1_shapeMask': ('VfxActorFresnelShapeMask', _H_FRESNEL_SAMPLERS),
    'actor_transparent_oneSided_fresnel_am2x_cGrad_uvDist1_shapeMask':
        ('VfxActorFresnelOneSided', 'exposureSampler=s0 gradientSampler=s1 material=s2'),
    'actor_transparent_fresnel_am2x_cGrad_uvDist2_2side':
        ('VfxActorFresnelTwoSided', 'exposureSampler=s0 vfxShapeSampler=s1 material=s2 pass4=s3'),
    'Obscurer': ('VfxObscurer', 'pass0=s0 pass3=s1 pass4=s2'),
    'global_keyhole': ('VfxKeyhole', 'material=s0 pass0=s1 pass3=s2'),
    'Weapon_firstKhazra_Shadow': ('VfxWeaponShadow', 'rampSampler=s0 exposureSampler=s1 material=s2 vfxNoiseSampler=s3'),
    'worldBoss_abyssLord_spawnPool_wind':
        ('VfxSpawnPool<VfxSpawnPoolMapsShared, false, true>',
         'rampSampler=s0 material=s1 exposureSampler=s2 vfxNoiseSampler=s3 pass4=s4'),
    'worldBoss_abyssLord_spawnPool_soulercoasters':
        ('VfxSpawnPool<VfxSpawnPoolMapsOwn, true, false>',
         'rampSampler=s0 material=s1 exposureSampler=s2 vfxNoiseSampler=s3 pass4=s4 vfxShapeSampler=s5'),
    'deathScreen': ('VfxDeathScreen', 'rampSampler=s0 exposureSampler=s1 vfxShapeSampler=s2 vfxNoiseSampler=s3 pass4=s4'),
    'igc_actor_gbuff_alphablend_emissive_pbr': ('VfxIgcEmissive', 'material=s0'),
    'igc_atmo_gradient_no_light': ('VfxIgcAtmoGradient', 'material=s0'),
    'igc_sixD_master': ('VfxIgcSixD', 'material=s0 point=s1 pass4=s2'),
    'scene_fwd_unlit_basic': ('VfxSceneUnlit', _H_SCENE_SAMPLERS),
    'IGC_scene_fwd_unlit_fog_control': ('VfxSceneUnlitFog', _H_SCENE_SAMPLERS),
    'scene_fwd_editModeGizmo': ('VfxEditGizmo', 'exposureSampler=s0'),
    'BVid_BlackScreen': ('VfxBlackScreen', ''),
    'sean_test': ('VfxSeanTest', 'pass4=s0'),
    'prop_opaque_scale_wipe_vertAnim':
        ('VfxPropScaleWipe', 'material=s0 gradientSampler=s1 vfxShapeSampler=s2 vfxNoiseSampler=s3'),
    'Axe Bad Data': ('VfxBadData', ''),
    'vfx_actor_blend_unique_lit_pbr_dissolveByTexture':
        ('VfxDissolveByTextureForward', 'rampSampler=s0 exposureSampler=s1 pass1=s2 pass2=s3 vfxShapeSampler=s4 '
                                        'vfxNoiseSampler=s5 passShadow=s6 pass4=s7'),
    # %s: the world position line's form (flags 32).
    'vfxSchool_simpleFire_additive_hellgate_blizzcon2019': ('VfxSchoolFire<%s>', 'material=s0'),
    # The distortion map shares the probes' sampler (pass3).
    'worldBoss_abyssLord_spawnCrack_goo':
        ('VfxActorTransparent<VfxLitFrontSpawnCrack, VfxLitFacingNone, VfxLitDimmed>', _H_BOSS_LIT_SAMPLERS),
    'worldBoss_abyssLord_spawnPool_blackunder':
        ('VfxActorTransparent<VfxLitFrontSpawnPoolUnder, VfxLitFacingNone, VfxLitDimmed>', _H_BOSS_LIT_SAMPLERS),
}

#: The shaders that write the screen velocity beside the colour.
_H_VELOCITY = {'scene_fwd_unlit_basic', 'IGC_scene_fwd_unlit_fog_control', 'scene_fwd_editModeGizmo', 'BVid_BlackScreen'}


@forward_translator(*_H_PS)
def _h_ps(slot):
    r = slot['retail'][0]
    shader = r['shader']
    graph, samplers = _H_PS[shader]
    if '%s' in graph:
        graph = graph % ('true' if r['flags'] & 32 else 'false')
    entry = 'vfx_forward_velocity_ps_main' if shader in _H_VELOCITY else 'vfx_forward_ps_main'
    return entry, [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


#: `environmentVFX_actor_transparent_uber_pbr_lit_noShadows`'s UV sets by permutation: the simply
#: lit plain form's, the distortion's set after the mask's.
_H_ENV_LIT_UV_SETS = {
    3: dict(normal=0, noise1=1, noise2=2, mask=3, distortion=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9),
}


@forward_translator('environmentVFX_actor_transparent_uber_pbr_lit_noShadows')
def _h_env_lit_ps(slot):
    # The simply lit uber's plain form (fork B's) under the simple light with no shadow maps, one
    # sided: no shadow sampler, the scene's depth one up.
    r = slot['retail'][0]
    sets = _H_ENV_LIT_UV_SETS.get(r['perm'])
    if sets is None:
        return None
    actor, noise, distortion = vfx_actor_policies(slot)
    distortion = 'VfxDistortionTwoMaps' if 106 in r['textures'] else distortion
    graph = 'VfxActorBlendSimpleLit<%s, %s, %s, VfxFormAlphaTest, VfxSimpleMappedUnshadowed<VfxPbrMaterial>, ' \
            'VfxLitFacingNever>' % (actor, noise, distortion)
    samplers = 'rampSampler=s0 material=s1 exposureSampler=s2 pass1=s3 vfxShapeSampler=s4 vfxNoiseSampler=s5 pass4=s6'
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], vfx_pairs(sets, slot) + ['D4_S_' + s for s in samplers.split()]


# ---- V5 round 3 (fork V4) ----
# The vertex programs of the remaining VFX actors: the noise-additive uber, the environment
# translucents, the god rays, the proximity barriers, the opaque unlit ubers, the IGC effects,
# the death screen, the resurrection ghost and the world boss's spawn pools. Most are V1's,
# V2's and V3's roots and graphs over other pair lists (graphs/vertex/vfx/actor_effects.slang
# holds the rest).

#: Per program, by its first shader and permutation: its root form ('skin', 'rest', 'inst',
#: 'vat'), its vertex animation (None, the wind noise's transforms of textures 100, 99 and 108,
#: or the anim), its raw policy (over the unmoved space, %s), the TEXCOORD its pairs start at,
#: the pairs (`k` transform k on uv0, `[k]` on uv1) and the fresnel after them.
_V4_VS = {
    ('vfx_actor_transparent_uber_pbr_lit_noiseAdditive', 1):
        ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 8 [7] 9', 'ActorFresnelPlain'),
    ('vfx_actor_transparent_uber_pbr_unlit_noiseAdditive_vertexAnim', 1):
        ('inst', (3, 2, 6), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 9 10 11 12', 'ActorFresnelPlain'),
    ('vfx_actor_transparent_uber_pbr_lit_noiseAdditive_vertexAnim', 1):
        ('rest', (3, 2, 6), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 9 10 11 12', 'ActorFresnelPlain'),
    ('environmentVFX_actor_transparent_lit_noShadows_translucent', 0):
        ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 [5] 7', 'ActorFresnelPlain'),
    ('environmentVFX_actor_transparent_lit_noShadows_translucent', 2):
        ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 [6] 8', 'ActorFresnelPlain'),
    ('environmentVFX_actor_transparent_lit_noShadows_translucent', 3):
        ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 8 [7] 9', 'ActorFresnelPlain'),
    ('environmentVFX_actor_transparent_lit_noShadows_translucent_vertexAnim', 3):
        ('inst', (3, 2, 6), 'VfxActorSpaceRaw<%s>', 8, '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 9 10 11 12', 'ActorFresnelPlain'),
    ('environmentVFX_actor_transparent_lit_fakeDoF_noShadows_noDoF_translucent_mmos', 0):
        ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3', 'ActorFresnelPlain'),
    ('vfx_actor_transparent_lit_noShadows_environment', 2):
        ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 [5] 7', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_env_godray', 0): ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 [2] 3 4', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_env_godray', 1): ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 [3] 4 5', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_env_godray', 3): ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 [4] 5 6', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_ToD_godray', 1): ('inst', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 [3] 4 5', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_playerProximityBarrier', 0):
        ('rest', (3, 2, 6), 'VfxActorUv0Raw<%s>', 9, '0 1 2 [2] 3 [3] 4 5 6 7 [6] [7] 8 9 10 11', 'ActorFresnelPlain'),
    ('IGC_BLB_FX_vein_actor_unique_mephisto_bubble', 9):
        ('skin', None, 'VfxActorUv0Raw<%s>', 9, '0 1 2 3 4 5 6 7 8 [7] 9 10 11 12 13 14', 'VfxFresnelEmissiveAlpha'),
    ('vfx_actor_playerProximityBubbleBarrier', 0):
        ('rest', None, 'VfxActorUv0Raw<%s>', 9, '0 1 2 3 4 5 6 [5] 7', 'VfxFresnelBubbleBarrier'),
    ('vfx_actor_transparent_emissive_unlit_twoSided_UV2PolarDissolve', 0):
        ('inst', None, 'VfxInstanceUv1ValuesRaw', 9, '0 1 2 [2] 3 4 5', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_transparent_emissive_unlit_twoSided_UV2PolarDissolve', 1):
        ('inst', None, 'VfxInstanceUv1ValuesRaw', 9, '0 1 2 3 4 5 [4] 6', 'VfxFresnelAlphaEmissive'),
    # The opaque unlit ubers pass last frame's clip position (TEXCOORD4) too.
    ('vfx_actor_opaque_uber_unlit_alphatest', 0):
        ('inst', None, 'VfxInstanceLastClipRaw<VfxActorSpaceRaw<%s>>', 8, '0 1 2 3 [3] 4 5 6', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_opaque_uber_unlit_alphatest', 1):
        ('inst', None, 'VfxInstanceLastClipRaw<VfxActorSpaceRaw<%s>>', 8, '0 1 2 3 4 5 6 [5] 7', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_opaque_uber_unlit_noAA', 1):
        ('rest', None, 'VfxRestLastClipRaw<VfxActorSpaceRaw<%s>>', 8, '0 1 2 3 4 5 6 [5] 7', 'VfxFresnelAlphaEmissive'),
    ('vfx_actor_opaque_uber_unlit_noAA', 3):
        ('rest', None, 'VfxRestLastClipRaw<VfxActorSpaceRaw<%s>>', 8, '0 1 2 3 4 5 6 7 [6] 8', 'VfxFresnelAlphaEmissive'),
    # The veins pass uv2 beside their fresnel (VfxActorUv2FresnelListUvs); 'vat' is the VAT root
    # (roots/vfx/actor_unique_vs.slang) over its pose and frames.
    ('IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat_static', 3):
        ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4 5 6 7 8 9 10', 'uv2 VfxFresnelEmissiveAlpha'),
    ('IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat', 11):
        ('vat', ('VatUnskinned', 'VatOneFrame'), 'VfxActorUv1Raw<%s>', 9, '0 1 2 3 4 5 6 7 8 9', 'uv2 VfxFresnelEmissiveAlpha'),
    ('IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat', 15):
        ('vat', ('VatUnskinned', 'VatTwoFrames'), 'VfxActorUv1Raw<%s>', 9, '0 1 2 3 4 5 6 7 8 9', 'uv2 VfxFresnelEmissiveAlpha'),
    ('igc_vfx_spiritTear', 3): ('skin', (3, 2, 10), 'VfxActorUv0Raw<%s>', 9,
                                '0 1 2 [2] 3 [3] 4 5 6 7 8 9 10 [10] [9] 11 12', 'VfxFresnelColorAlphaEmissive'),
}
#: The forms with no fresnel after their pairs (VfxActorColorPairs), as _V4_VS less the fresnel,
#: with the colour on COLOR0 (None: none) last. 'restColorTangent' is 'rest' with the tangent
#: and its sign from the vertex colour.
_V4_PAIRS = {
    ('IGC_vfx_flipbookAtlas_mv_6d', 0):
        ('rest', None, 'VfxFlipbookAtlasStepRaw<VfxActorSpaceRaw<%s>>', 8, '0', 'VfxVertexColor'),
    ('resurrect_playerGhost', 0): ('skin', 'VfxResurrectGhostDrift', 'VfxBoundsHeightRaw<VfxActorPositionRaw<%s>, 13>', 8,
                                   '0 1 2 3 4 5 6 7 8', None),
    ('resurrect_playerGhost_noAlbedo', 0): ('skin', 'VfxResurrectGhostDrift',
                                            'VfxBoundsHeightRaw<VfxActorPositionRaw<%s>, 12>', 8, '0 1 2 3 4 5 6 7', None),
    ('worldBoss_abyssLord_spawnPool_wind', 0):
        ('skin', None, 'VfxActorFresnelRaw<VfxNoRaw, %s, ActorFresnelPlain, 9>', 7, '0 1 2 3', 'VfxVertexColor'),
    ('worldBoss_abyssLord_spawnPool_soulercoasters', 0):
        ('rest', None, 'VfxActorFresnelRaw<VfxNoRaw, %s, ActorFresnelPlain, 9>', 7, '0 1 2 3', 'VfxVertexColor'),
    ('worldBoss_abyssLord_spawnPool_blackunder', 0):
        ('skin', 'VfxSpawnPoolSwell', 'VfxActorUv0Raw<%s>', 8, '0 1 2 3 4 5', 'VfxVertexColor'),
    ('worldBoss_abyssLord_spawnCrack_goo', 0):
        ('skin', 'VfxSpawnPoolSwell', 'VfxActorUv0Raw<%s>', 8, '0 1 2 3 4 5 6 7 8 9', 'VfxVertexColor'),
    ('worldBoss_abyssLord_spawnpool_DELETE_starswater', 0): ('skin', None, 'VfxNoRaw', 7, '0 1', None),
    ('vfxSchool_simpleFire_additive_hellgate_blizzcon2019', 0): ('rest', None, 'VfxNoRaw', 7, '0 1', None),
    ('deathScreen', 0): ('rest', None, 'VfxNoRaw', 8, '0 1 2 3 4 5 6', 'VfxVertexColor'),
    ('vfx_maskedNoise_vertAnim', 0):
        ('rest', 'VfxMaskedNoisePush<4>', 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3 4', 'VfxVertexColor'),
    ('vfx_actor_tornado_projectile', 0):
        ('restColorTangent', (4, 3, 6), 'VfxTornadoFadeRaw<VfxActorUv0Raw<%s>, 13>', 8, '0 1 2 3 [3] 4 [4] 5 6 [6]',
         'VfxVertexColor'),
}
_V4_SPACE = {'skin': 'VfxActorSkinnedSpace', 'rest': 'VfxActorRestSpace', 'inst': 'VfxActorInstance',
             'restColorTangent': 'VfxActorRestSpace'}


def _v4_pairs_vs(slot, form):
    kind, anim, raw, first, pairs, colour = form
    if isinstance(anim, tuple):
        anim = 'VertexWindNoise<%s, %d, %d, %d>' % ('WindNoiseSkinned' if kind == 'skin' else 'WindNoiseRest', *anim)
    graph = _v3f_pairs(colour or 'VfxNoColor', raw.replace('%s', _V4_SPACE[kind]), first, pairs)
    if kind != 'skin':
        pose = 'VfxRestPoseColorTangent' if kind == 'restColorTangent' else 'ObjectRestPose'
        return 'actor_blend_pose_vs_main', [graph, '%s<%s>' % (pose, anim or 'NoVertexAnim')]
    if anim is not None:
        return 'actor_blend_anim_vs_main', [graph, anim]
    return 'actor_blend_vs_main', [graph]


def _v4_vs(slot):
    keys = [(r['shader'], r['perm']) for r in slot['retail']]
    paired = next((_V4_PAIRS[k] for k in keys if k in _V4_PAIRS), None)
    if paired is not None:
        return _v4_pairs_vs(slot, paired)
    form = next((_V4_VS[k] for k in keys if k in _V4_VS), None)
    if form is None:
        return None
    kind, anim, raw, first, pairs, fresnel = form
    if kind == 'vat':
        pose, frames = anim
        anim = 'VatSoftBody<%s>' % frames
        space = moved = 'VfxVatSpace<%s, %s>' % (pose, anim)
    else:
        space = _V4_SPACE[kind]
        if isinstance(anim, tuple):
            anim = ('VfxInstanceWindNoise<%d, %d, %d>' % anim if kind == 'inst' else
                    'VertexWindNoise<%s, %d, %d, %d>' % ('WindNoiseSkinned' if kind == 'skin' else 'WindNoiseRest', *anim))
        moved = space if anim is None else 'VfxActorMovedSpace<%s, %s>' % (space, anim)
    tail, fresnel = fresnel.split() if ' ' in fresnel else ('list', fresnel)
    graph = '%s<%s, %s, %s, %d, %d, %d, %d, %d>' % (
        {'list': 'VfxActorRawListUvs', 'uv2': 'VfxActorUv2FresnelListUvs'}[tail], moved, raw.replace('%s', space),
        fresnel, first, *_v1_list_pairs(pairs))
    if kind == 'vat':
        return 'actor_blend_vat_vs_main', [graph, pose, anim]
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', [graph, anim or 'NoVertexAnim']
    if kind == 'rest':
        return 'actor_blend_pose_vs_main', [graph, 'ObjectRestPose<%s>' % (anim or 'NoVertexAnim')]
    if anim is not None:
        return 'actor_blend_anim_vs_main', [graph, anim]
    return 'actor_blend_vs_main', [graph]


vertex_translator(*sorted({s for s, _ in _V4_VS} | {s for s, _ in _V4_PAIRS} |
                         {'vfx_actor_transparent_uber_pbr_unlit_noiseAdditive',
                          'IGC_footage_plane_procedural_noise_transparent_uber_pbr_lit',
                          'vfx_actor_playerProximityBarrier_lit', 'deathScreen_blur'}))(_v4_vs)
# The paint simulation: the simulation's own pose and fresnel (VfxSimulationUvs), in the actor's root.
vertex_translator('IGC_vfx_actor_transparent_paint_vertexAnim_lit')(
    lambda slot: ('actor_blend_pose_vs_main', ['VfxSimulationUvs', 'VfxSimulationPose']))


# ---- V5 round 3 (fork V5) ----
# The scene, prop and IGC surfaces that draw forward: their vertex programs, on V3's and V1's
# roots (roots/vfx/actor_blend_vs.slang, actor_blend_moved_vs.slang, actor_forward_vs.slang),
# the G-buffer's object roots and, for `Axe Bad Data`, roots/vfx/nothing_vs.slang; mostly V3's
# VfxActorColorPairs (_v3f_pairs) over the G-buffer's animations and poses; their own pieces
# are in graphs/vertex/vfx/surface_forward.slang.

_V5V_GLOW = 'VertexExtrudedGlow<%s>'
_V5V_LAST = 'VfxRestLastClipRaw<VfxNoRaw>'
#: Per program, by a shader and permutation of its, as _V3F_VS: its root form ('skin', 'rest',
#: 'inst', 'instFrame' with the instance's normal frame, 'object' the G-buffer's unskinned root
#: with no forward tail), its vertex animation (None or the anim), its raw policy (over the
#: unmoved space, %s), the TEXCOORD its pairs start at, the pairs (`k` transform k on uv0, `[k]`
#: on uv1), the colour on COLOR0 (None: the root's fade, or none) and, where not the stream's,
#: the uv0 the pairs read (VfxUv0ColorPairs).
_V5V_VS = {
    ('scene_fwd_trans_basic_alphablend_doublesided_vertanim_banner', 0):
        ('instFrame', 'VertexBannerAt<1>', 'VfxActorSpaceRaw<%s>', 8, '0 1 2 [2] [0] 3 4 5', 'VfxInstanceFadeUnfloored'),
    ('magenta', 0): ('rest', None, _V5V_LAST, 7, '', None),
    ('igc_actor_gbuff_alpha_fresnel_blend_emissive_pbr', 0): ('skin', None, 'VfxActorUv01Raw<%s>', 9, '0 1 2 3', None),
    ('scene_fwd_editModeGizmo', 0):
        ('inst', 'VertexGizmoShrink', 'VfxInstanceMovedLastClipRaw<VertexGizmoShrink, VfxNoRaw>', 7, '', None),
    ('Hero_Eye_WetPool', 0): ('skin', None, 'VfxNoRaw', 7, '0', None),
    ('igc_swipefx', 0): ('rest', None, 'VfxActorUv0Raw<%s>', 8, '', None),
    ('BVid_BlackScreen', 0): ('rest', None, _V5V_LAST, 7, '', None),
    ('prop_fwd_trans_basic_alphablend_doublesided_vertanim_banner', 0):
        ('skin', 'VertexPropFlutterRaised<2>', 'VfxNoRaw', 8, '0 1 2 3 [3] [1] 4 5 6', None),
    ('igc_actor_gbuff_alphablend_emissive_pbr', 0): ('skin', None, 'VfxActorUv0Raw<%s>', 8, '0 1', None),
    ('IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract', 0): ('skin', None, 'VfxNoRaw', 7, '', None),
    ('igc_atmo_gradient_no_light', 0): ('rest', None, 'VfxActorUv0Raw<%s>', 8, '0', None),
    ('prop_fwd_trans_basic', 0): ('skin', None, 'VfxNoRaw', 7, '0 [1] [0] 2 3', None),
    ('DoNotRender', 0): ('skin', None, 'VfxNoRaw', 7, '', None),
    ('igc_fluid_test', 0): ('instFrame', None, 'VfxNoRaw', 7, '0 1 2 3 4', None),
    ('igc_atmo_gradient', 0): ('rest', None, 'VfxActorUv0Raw<%s>', 8, '0', None),
    ('sean_test', 0): ('rest', None, 'VfxNoRaw', 7, '', None),
    ('scene_fwd_trans_basic', 0): ('instFrame', None, 'VfxNoRaw', 7, '0 1 2 [2] [1] 3 4 5', None),
    ('IGC_glowSkin', 0): ('skin', None, 'VfxActorUv0Raw<%s>', 8, '0', None),
    ('igc_sixD_master', 0): ('skin', None, 'VfxNoRaw', 7, '0 1', None),
    ('IGC_scene_fwd_unlit_fog_control', 0): ('object', None, 'VfxNoRaw', 7, '0', None),
    ('igc_pfv_3110_vani_eye', 0): ('skin', None, 'VfxActorLastClipRaw<VfxNoRaw>', 7, '0 1 [1] [2] 3 4 5', None),
    ('IGC_Footage', 0): ('rest', None, 'VfxNoRaw', 7, '0', None),
    ('prop_transparent_distort_pbr', 0): ('rest', None, 'VfxNoRaw', 7, '0 1', None),
    ('scene_fwd_unlit_basic', 0): ('object', None, 'VfxNoRaw', 7, '0', None),
    ('actor_transparent_textureSet2_colorMult_uvDist2', 0): ('skin', None, 'VfxNoRaw', 7, '0 1 2 3 4', None),
    ('scene_fwd_trans_basic_uvscale', 0):
        ('instFrame', None, 'VfxNoRaw', 7, '0 1 2 [2] [1] 3 4 5', None, 'Uv0InstanceScaled'),
    ('scene_fwd_trans_fresnelControl', 0): ('instFrame', None, 'VfxNoRaw', 7, '0 [1] [0] 2', None),
    ('IGC_actor_transparent', 1): ('rest', None, 'VfxNoRaw', 8, '0 1 2', None),
    ('Ideation_Hawezar_actor_transparent_softAlpha_pbr', 0): ('rest', None, 'VfxNoRaw', 7, '0 1', 'VfxVertexColor'),
    ('IGC_def_Transparent_StainedGlass', 0): ('inst', None, 'VfxActorUv0Raw<%s>', 8, '0 1 2 3 [2] [1] 4 5 6 7', None),
    ('prop_def_gbuff_basic_vertanim_noise_extrudedGlow', 0):
        ('skin', _V5V_GLOW % 'VertexWindNoise<WindNoiseSkinned, 1, 0, 2>', 'WindNoiseUv0Raw', 8, '0 1 [0] 2 [1] [2] 3', None),
    ('scene_def_gbuff_basic_vertanim_noise_extrudedGlow', 0):
        ('instFrame', _V5V_GLOW % 'VfxInstanceWindNoise<1, 0, 2>', 'WindNoiseUv0Raw', 8, '0 1 [0] 2 [1] [2] 3', None),
    ('scene_def_opaque_softBlendDithered_PhysicalTranslucency', 0):
        ('instFrame', None, 'VfxInstanceLastClipRaw<VfxNoRaw>', 7, '0 1 [2] [1] 3', None),
    ('lacuni_trapper_bola_hlsl', 0):
        ('rest', 'VertexBolaSwing', 'VfxMovedLastClipRaw<VertexBolaSwing, VfxNoRaw>', 7, '0', None),
    ('prop_def_opaque_softBlendDithered_physicalTranslucency_dissolve', 0):
        ('skin', None, 'VfxActorLastClipRaw<VfxPropBoxRaw>', 10, '0 [1] [2] 3 4 5', None),
    ('waterfall_blend_trans_am2x_cGrad_aGrad_uvDist2x', 0):
        ('rest', None, 'VfxActorFresnelRaw<VfxNoRaw, %s, ActorFresnelPlain, 12>', 8, '0 1 2 3 4 5 6', None),
    ('prop_opaque_scale_wipe_vertAnim', 0): ('rest', 'VertexScaleWipe', 'VfxNoRaw', 8, '0 [1] 2 3 [4] 5 6', None),
}
_V5V_SPACE = dict(_V3F_SPACE, object='VfxActorRestSpace')
#: The VAT fires' and refractions' pose: a Houdini VAT read through a lookup, uv0 and the VAT's
#: colour at its texel after it.
_V5V_VAT_LOOKUP = ('actor_blend_pose_vs_main', ['VatLookupColorUvs<%s>' % _env_list('u0 -'), 'VatLookupPose'])
#: The programs whose spec is not a pair list's: the root and its specialization.
_V5V_SPECS = {
    ('IGC_POP_VAT_fire', 0): _V5V_VAT_LOOKUP,
    ('IGC_actor_gBuffer_vertexAnim_VAT_refract', 0): _V5V_VAT_LOOKUP,
    ('bloodTransformation_hlsl', 0): ('actor_blend_pose_vs_main', [
        'VfxDissolveUvs<%s>' % _v3f_pairs('VfxNoColor', 'VfxMovedLastClipRaw<VertexBloodTransformation, VfxNoRaw>', 8,
                                          '0 [1] 2 3 4 [4] 5 [5] 1 6'),
        'ObjectRestPose<VertexBloodTransformation>']),
    ('IGC_opaque_subsurface_pbr_eye_dilation', 0): ('object_vs_main', ['ActorUvs<10, 4>']),
    ('IGC_Footage_CamFacing', 0): ('actor_blend_instanced_frame_vs_main', [
        'VfxCamFacingTangent<%s, InstanceNormalMatrix>' % _env_list('BoxI u0 -'), 'InstanceNormalMatrix', 'VertexCamFacing']),
    ('IGC_footage_plane_procedural_noise_transparent_uber_pbr_lit_cam_facing', 2): ('actor_blend_instanced_vs_main', [
        'VfxCamFacingTangent<%s, WorldViewFrame>' % _v3f_pairs(
            'VfxVertexColor', 'VfxActorFresnelRaw<VfxInstanceUv0ValuesRaw, VfxActorMovedPointSpace<VfxActorInstance, '
            'VertexCamFacing>, ActorFresnelPlain, 14>', 9, '0 1 2 3 4 5 6 7 [6] 8'),
        'VertexCamFacing']),
    ('prop_def_gbuff_basic_doublesided_eyelid_movement', 0):
        ('object_anim_vs_main', [_v3f_pairs('VfxNoColor', 'VfxNoRaw', 7, '0 [1] [0] 2 3'), 'VertexEyelidBlink']),
    ('IGC_trans_pbr_world_position_opacity_eyelid_movement', 0):
        ('object_anim_vs_main', ['VfxHeightOpacityUvs<ActorColorUvs<11, 12>>', 'VertexEyelidBlink']),
    ('Axe Bad Data', 0): ('vfx_nothing_vs_main', []),
}


def _v5v_vs(slot):
    keys = [(r['shader'], r['perm']) for r in slot['retail']]
    spec = next((_V5V_SPECS[k] for k in keys if k in _V5V_SPECS), None)
    if spec is not None:
        return spec
    form = next((_V5V_VS[k] for k in keys if k in _V5V_VS), None)
    if form is None:
        return None
    kind, anim, raw, first, pairs, colour, *uv0 = form
    graph = _v3f_pairs(colour or 'VfxNoColor', raw.replace('%s', _V5V_SPACE[kind]), first, pairs)
    if uv0:
        graph = graph.replace('VfxActorColorPairs<', 'VfxUv0ColorPairs<%s, ' % uv0[0], 1)
    if kind == 'object':
        return 'object_pose_vs_main', [graph, 'ObjectRestPose<%s>' % (anim or 'NoVertexAnim')]
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', [graph, anim or 'NoVertexAnim']
    if kind == 'instFrame':
        return 'actor_blend_instanced_frame_vs_main', [graph, normal_frame(slot), anim or 'NoVertexAnim']
    if kind == 'rest':
        return 'actor_blend_pose_vs_main', [graph, 'ObjectRestPose<%s>' % (anim or 'NoVertexAnim')]
    if anim is not None:
        return 'actor_blend_anim_vs_main', [graph, anim]
    return 'actor_blend_vs_main', [graph]


vertex_translator(*sorted({s for s, _ in _V5V_VS} | {s for s, _ in _V5V_SPECS} | {
    'igc_glass', 'igc_glass_actor', 'IGC_POP_VAT_fire_DOFSupport_Dithering',
    'igc_actor_gbuff_lit_pbr_2sided_emissive_transparent'}))(_v5v_vs)


# ---- V5 round 3 (fork L1) ----
# The constant dielectrics whose lights the game's fast math folds (graphs/vfx/actor_transparent_folded.slang,
# graphs/vfx/actor_blend_lit_folded.slang), and fork A's lit forms whose products it ordered its own way.

#: The lit transparent surfaces lit by the folded lights. `magenta`'s (V5 round 5) is per channel:
#: its constant albedo (1, 0, 1) has the compiler drop green's diffuse, ambient and emission and
#: order green's specular apart from red's and blue's.
for _shader, _light in (('IGC_POP_VAT_fire', 'VfxLitOpenRough'), ('IGC_POP_VAT_fire_DOFSupport_Dithering', 'VfxLitOpenRough'),
                        ('X1_SpiritRealm_Tainted', 'VfxLitOpenBlack'), ('X1_SpiritRealm', 'VfxLitOpenBlack'),
                        ('lacuni_trapper_bola_hlsl', 'VfxLitDimmedRough'),
                        ('bloodTransformation_hlsl', 'VfxLitDimmedDielectric'), ('magenta', 'VfxLitDimmedMagenta')):
    _VFX_LIT_SURFACE_FRONTS[_shader] = _VFX_LIT_SURFACE_FRONTS[_shader][:2] + (_light,) + \
        _VFX_LIT_SURFACE_FRONTS[_shader][3:]
    _VFX_LIT_INEXACT.discard(_shader)

# The emissive fresnel's glow scaled by the value before the mask; the deprecated cylinder's glow.
_VFX_BLEND_LIT_UNIQUE['vfx_actor_unique_blend_pbr_lit_vertexAnim_clampNoise_emissiveFresnel'] = \
    _VFX_BLEND_LIT_UNIQUE['vfx_actor_unique_blend_pbr_lit_vertexAnim_clampNoise_emissiveFresnel'][:4] + \
    ('VfxBlendLitEmissiveFresnelValued',)
_VFX_BLEND_LIT_UNIQUE['DEPRECATED_vfx_actor_transparent_uber_pbr_skinEnabled_lit_cylindricalUV'] = \
    _VFX_BLEND_LIT_UNIQUE['DEPRECATED_vfx_actor_transparent_uber_pbr_skinEnabled_lit_cylindricalUV'][:4] + \
    ('VfxBlendLitCylinderGlow',)

# The alpha swipe's permutation 0, and both lit as a rough dielectric outside the water.
_VFX_BLEND_LIT_UNIQUE['mm_vfx_actor_blend_alphaSwipe_uber_lit_pbr_vertexAnim_skinEnabled'][0][0] = dict(
    noise1=0, distortion=5, distortion2=6, color=7, shape=9, shapeAlt=11, normal=12, swipe=13, mask=14, colorMask=15,
    dissolve=16)


def _vfx_blend_lit_dielectric_ps(slot):
    spec = _vfx_blend_lit_unique_ps(slot)
    if spec is None:
        return None
    root, policies, defines = spec
    graph = policies[0].replace('VfxActorBlendLit<', 'VfxActorBlendLitDielectric<', 1).replace(
        ', VfxPbrConstant,', ', VfxPbrRoughDielectric,', 1)
    return root, [graph] + policies[1:], defines


FORWARD_TRANSLATORS['mm_vfx_actor_blend_alphaSwipe_uber_lit_pbr_vertexAnim_skinEnabled'] = _vfx_blend_lit_dielectric_ps


# The additive lit uber: the plain lit form's sets and maps, its values on TEXCOORD7, lit under the
# dimming lights.
@forward_translator('vfx_actor_add_uber_pbr_lit_twoSided')
def _vfx_add_lit_ps(slot):
    sets = _with_normal(_VFX_BLEND_UV_SETS)
    form = ({0: sets[0], 3: sets[9]}, 'VfxFormAlphaTest', 'VfxPbrMaterial', 'VfxLitFacingNone', 'VfxBlendLitDimmed')
    return _vfx_blend_lit_graph(slot, form)


# The lit chain lightning (graphs/vfx/rope_lightning_lit.slang): pairs from TEXCOORD8; the gradient
# and the distortion maps read with the frame's s3 and s4, the probes' cubes with alpha 1's s6.
forward_translator('rope_blend_chainLightning')(lambda slot: (
    'vfx_forward_ps_main', ['VfxRopeLightningLit', alpha_test(slot)],
    ['D4_VFX_PAIR_alphaMask=0', 'D4_VFX_PAIR_distortion=1', 'D4_VFX_PAIR_distortion2=2', 'D4_VFX_PAIR_dissolve=3',
     'D4_VFX_PAIR_shape=4', 'D4_VFX_PAIR_alpha2=5', 'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2',
     'D4_S_pass1=s3', 'D4_S_pass2=s4', 'D4_S_lightningMaskSampler=s5',
     'D4_S_vfxShapeSampler=s6', 'D4_S_passShadow=s7', 'D4_S_pass4=s8']))


# ---- V5 round 3 (fork L2) ----
# The boss portal (graphs/vfx/actor_boss_portal.slang), the resurrection's and Akarat's lit
# ghosts and the lit mesh ropes, drawn forward (roots/vfx/particle_ps.slang).

#: The boss portal's graph, UV pairs (packed from TEXCOORD9, counted from TEXCOORD8) and
#: samplers, by shader: the unlit cinematic's, and the lit one's (the lit uber's, the gradient's
#: at s5).
_BOSS_PORTALS = {
    'IGC_BLB_vfx_bossPortal_shader': (
        'VfxActorBossPortal', dict(noise1=2, noise2=3, swirl=4, glowMask=5, mask=6, shade=7, distortion2=8,
                                   distortion=9, shape=10, colorMask=11, emissive=12),
        ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_gradientSampler=s3',
         'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']),
    'vfx_bossPortal_shader': (
        'VfxActorBossPortalLit', dict(noise1=2, noise2=3, swirl=4, normal=5, glowMask=6, mask=7, distortion2=8,
                                      distortion=9, shape=10, colorMask=11, emissive=12),
        ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4',
         'D4_S_gradientSampler=s5', 'D4_S_vfxNoiseSampler=s6', 'D4_S_passShadow=s7', 'D4_S_pass4=s8']),
}


@forward_translator(*_BOSS_PORTALS)
def _boss_portal_ps(slot):
    graph, sets, samplers = _BOSS_PORTALS[slot['retail'][0]['shader']]
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)], ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + samplers)


#: The resurrection ghosts' colour policy and UV pairs (from TEXCOORD8) by shader
#: (graphs/vfx/actor_resurrect_ghost.slang).
_RESURRECT_GHOSTS = {
    'resurrect_playerGhost': ('ResurrectAlbedoMapped', dict(metal=0, ao=1, noise1=2, color=3, noise2=4, alphaMask=5, normal=6,
                                                            emissive=7, roughness=8)),
    'resurrect_playerGhost_noAlbedo': ('ResurrectAlbedoBaked', dict(metal=0, ao=1, noise1=2, noise2=3, normal=4, alphaMask=5,
                                                                    emissive=6, roughness=7)),
}


# The exposure and the fog volumes' far depth share s1; the volumes and the split sum s2, the
# reflections' cubes s3.
@forward_translator(*_RESURRECT_GHOSTS)
def _resurrect_ghost_ps(slot):
    albedo, sets = _RESURRECT_GHOSTS[slot['retail'][0]['shader']]
    return ('vfx_forward_ps_main', ['VfxResurrectGhost<%s>' % albedo, alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] +
            ['D4_S_material=s0', 'D4_S_exposureSampler=s1', 'D4_S_pass1=s2', 'D4_S_pass3=s3', 'D4_S_pass4=s4'])


# The lit mesh rope (graphs/vfx/rope_mesh_lit.slang): every map on the colour's base pair or
# per-meter pair; the lit trail's samplers.
@forward_translator('vfx_ropeOrTrail_blend_textureSet1_lit_pbr')
def _mesh_rope_lit_ps(slot):
    return ('vfx_forward_ps_main', ['VfxMeshRopeLit', alpha_test(slot)],
            ['D4_VFX_PAIR_color=0', 'D4_VFX_PAIR_colorPM=1'] + _VFX_LIT_TRAIL_SAMPLERS)


# ---- V5 round 3 (fork L4) ----
# The leftovers of forks U, V2 and V3: the spiritborn ruler and its vertex half, the lit unique
# actors, the storm's power, the death screen, the spirit tear, and `actor_blend_trans`'s vertex
# half. Vertex graphs: graphs/vertex/vfx/actor_pairs_long.slang.


def _l4_pairs(colour: str, raw: str, first: int, pairs: str) -> str:
    """VfxActorColorPairsLong of a pair list (`k` transform k on uv0, `[k]` on uv1): its codes
    (transform * 2, + 1 on uv1) six to a word, four words."""
    codes = [int(c.strip('[]')) * 2 + c.startswith('[') for c in pairs.split()]
    assert len(codes) <= 24 and max(codes, default=0) < 32, pairs
    packed = [sum(c << (5 * j) for j, c in enumerate(codes[at:at + 6])) for at in (0, 6, 12, 18)]
    return 'VfxActorColorPairsLong<%s, %s, %d, %d, %d, %d, %d, %d>' % (colour, raw, first, len(codes), *packed)


#: The spiritborn ruler's vertex half (skinned, VertexWindNoise on transforms 5, 4 and 10): the
#: linear vertex colour, the object point at TEXCOORD7, uv0 and uv1 at 8 and 9, the rim of the
#: moved vertex at TEXCOORD23, and 24 pairs from TEXCOORD11. Fork V2's translator declined it
#: (its pairs need a fourth code word); it answers this shader's other slots.
_L4_RULER_WIND = 'VertexWindNoise<WindNoiseSkinned, 5, 4, 10>'
_L4_RULER_VS = ('actor_blend_anim_vs_main', [
    _l4_pairs('VfxVertexColor', 'VfxActorFresnelRaw<VfxSkinnedPositionUvsRaw, VfxActorMovedSpace<VfxActorSkinnedSpace, %s>, '
              'VfxFresnelSquareRoot, 23>' % _L4_RULER_WIND, 11,
              '0 1 [0] 2 [2] 3 4 5 [4] [5] 6 7 8 [6] [8] 9 10 [9] [10] 11 [11] 12 [12] 13'), _L4_RULER_WIND])
_l4_v2_vs = VERTEX_TRANSLATORS.pop('sprint_cat_spectral')


@vertex_translator('sprint_cat_spectral', 'vfx_actor_unique_spiritborn_ruler')
def _l4_ruler_vs(slot):
    if [(r['shader'], r['perm']) for r in slot['retail']] == [('sprint_cat_spectral', 0),
                                                               ('vfx_actor_unique_spiritborn_ruler', 0)]:
        return _L4_RULER_VS
    return _l4_v2_vs(slot) if any(r['shader'] == 'sprint_cat_spectral' for r in slot['retail']) else None


#: `actor_blend_trans` (unskinned): both vertex colours in linear, the fade on COLOR2, five pairs
#: on uv0 from TEXCOORD7. Fork V3's translator declined it; it answers the shader's other slots.
_l4_v3_vs = VERTEX_TRANSLATORS.pop('actor_blend_trans')


@vertex_translator('actor_blend_trans')
def _l4_blend_trans_vs(slot):
    if [(r['shader'], r['perm']) for r in slot['retail']] == [('actor_blend_trans', 0)]:
        return ('actor_blend_pose_vs_main',
                [_v3f_pairs('VfxTwoVertexColorsFaded', 'VfxNoRaw', 7, '0 1 2 3 4'), 'ObjectRestPose<NoVertexAnim>'])
    return _l4_v3_vs(slot)


#: The spiritborn ruler's spectral pass (graphs/vfx/actor_spectral.slang): its pairs as its
#: vertex half packs them; the shape's and second alpha's sampler s0, the blue noise's s3.
forward_translator('sprint_cat_spectral')(lambda slot: slot['retail'][0]['perm'] == 0 and (
    'vfx_forward_ps_main', ['VfxActorSpectral', alpha_test(slot)],
    ['D4_S_vfxShapeSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
     'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']) or None)


#: The lit player proximity barrier (graphs/vfx/actor_barrier_lit.slang): fork U's barrier with
#: the normal map's set (pair 14) and the lit uber's samplers.
@forward_translator('vfx_actor_playerProximityBarrier_lit')
def _l4_barrier_lit_ps(slot):
    rows = sorted(x for x in slot['measured']['rows'].get('cb8', []) if isinstance(x, int))
    if slot['retail'][0]['perm'] != 0 or len(rows) != 8 or rows[:4] != [0, 1, 4, 5]:
        return None
    return ('vfx_forward_ps_main', ['VfxActorProximityBarrier<VfxBarrierLit>', alpha_test(slot)],
            vfx_pairs(dict(color=9, shape=11, shapeAlt=13, normal=14, mask=15, colorMask=16), slot) +
            ['D4_MATTEX_BARRIER_DISTORTION=%d' % rows[4], 'D4_MATTEX_BARRIER_DISSOLVE=%d' % rows[6]] +
            _VFX_BLEND_LIT_SAMPLERS)


#: `vfx_andariel_stormDamage` (graphs/vfx/actor_storm.slang): its pairs from TEXCOORD9 (fork V2's
#: vertex packing), by permutation; the distortion map where the program reads one (`105`).
_L4_STORM_SETS = {
    2: dict(flow=2, noise1=3, noise2=4, shape=5, shapeAlt=6, dissolve=7, mask=8),
    5: dict(flow=2, distortion=3, noise1=4, noise2=5, shape=6, shapeAlt=7, dissolve=8, mask=9),
}
_L4_STORM_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass3=s3',
                      'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6', 'D4_S_gradientSampler=s7']


@forward_translator('vfx_andariel_stormDamage')
def _l4_storm_ps(slot):
    r = slot['retail'][0]
    if r['perm'] not in _L4_STORM_SETS:
        return None
    distortion = 'VfxDistortionMapped' if 105 in r['textures'] else 'VfxDistortionOff'
    return ('vfx_forward_ps_main', ['VfxActorStorm<%s>' % distortion, alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in _L4_STORM_SETS[r['perm']].items()] + _L4_STORM_SAMPLERS)


#: `vfx_actor_unique_druid_storm` (graphs/vfx/actor_druid_storm.slang): fork B's simply lit uber
#: with a flash; its pairs from TEXCOORD8 (fork V2's vertex packing) by permutation.
_L4_DRUID_STORM_SETS = {
    0: dict(normal=0, noise1=1, mask=6, flash=7, color=8, shape=9, colorMask=11, shapeAlt=12, dissolve=14),
    1: dict(normal=0, noise1=1, noise2=2, mask=7, flash=8, color=9, shape=10, colorMask=12, shapeAlt=13, dissolve=15),
}


@forward_translator('vfx_actor_unique_druid_storm')
def _l4_druid_storm_ps(slot):
    sets = _L4_DRUID_STORM_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    actor, noise, distortion = vfx_actor_policies(slot)
    return ('vfx_forward_ps_main', ['VfxActorDruidStorm<%s, %s, %s, VfxFormAlphaTest, VfxSimpleMapped<VfxPbrMaterial, false>, '
                                    'VfxLitFacingTwoSided>' % (actor, noise, distortion), alpha_test(slot)],
            vfx_pairs(sets, slot) + _VFX_BLEND_SIMPLE_SAMPLERS)


#: Lilith's cascade (graphs/vfx/actor_lilith_cascade.slang): its pairs from TEXCOORD8 (fork V2's
#: vertex packing), the vertex fresnel after them; the lit uber's samplers past the blue noise's.
@forward_translator('vfx_actor_unique_lilithCascade')
def _l4_lilith_cascade_ps(slot):
    if slot['retail'][0]['perm'] != 1:
        return None
    return ('vfx_forward_ps_main', ['VfxActorLilithCascade', alpha_test(slot)],
            vfx_pairs(dict(noise1=2, noise2=3, color=8, shape=10, shapeAlt=12, normal=13, swipe=14, mask=15, colorMask=16,
                           dissolve=17), slot) +
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3', 'D4_S_pass1=s4',
             'D4_S_pass2=s5', 'D4_S_vfxShapeSampler=s6', 'D4_S_vfxNoiseSampler=s7', 'D4_S_passShadow=s8', 'D4_S_pass4=s9'])


#: The wings (graphs/vfx/actor_wings.slang): unlit despite the name; pairs from TEXCOORD8 (fork
#: V2's vertex packing), the vertex fresnel after them.
@forward_translator('vfx_actor_unique_blend_uber_lit_pbr_vertexAnim_vrig_wings_skinEnabled_noDOF')
def _l4_wings_ps(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('vfx_forward_ps_main', ['VfxActorWings', alpha_test(slot)],
            vfx_pairs(dict(noise1=4, distortion=9, color=10, shape=12, shapeAlt=15, noiseMask=16, wingFlow=17, colorMask=18,
                           dissolve=19), slot) + _UNIQUE_UNLIT_SAMPLERS)


#: The storm's power (graphs/vfx/actor_storm.slang): unlit, on its instance's values; its pairs
#: from TEXCOORD9 (fork V2's vertex packing).
@forward_translator('vfx_andariel_stormDamage_power')
def _l4_storm_power_ps(slot):
    r = slot['retail'][0]
    if r['perm'] != 2:
        return None
    distortion = 'VfxDistortionMapped' if 105 in r['textures'] else 'VfxDistortionOff'
    return ('vfx_forward_ps_main', ['VfxActorStormPower<%s>' % distortion, alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in dict(flow=2, distortion=3, noise1=4, noise2=5, shape=6, alpha2=7, dissolve=8,
                                                     mask=9).items()] +
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxNoiseSampler=s3', 'D4_S_pass4=s4',
             'D4_S_vfxShapeSampler=s5', 'D4_S_gradientSampler=s6'])


#: The combined death screen (graphs/vfx/death_screen_combined.slang): its pairs from TEXCOORD9
#: (fork V2's vertex packing).
@forward_translator('vfx_actor_unique_deathScreen_combined')
def _l4_death_screen_combined_ps(slot):
    if slot['retail'][0]['perm'] != 0:
        return None
    return ('vfx_forward_ps_main', ['VfxDeathScreenCombined', alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in dict(screenCut=2, distortion=3, distortion2=4, screenEdge=5, ripple=6, dissolve=7,
                                                     alpha2=8).items()] +
            ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxShapeSampler=s2', 'D4_S_vfxNoiseSampler=s3'])


#: The spirit tear (graphs/vfx/actor_spirit_tear.slang): fork C's spirit realm actor's two noises;
#: its pairs from TEXCOORD9 (fork V4's vertex packing), the vertex fresnel after them; its
#: samplers as fork C's.
@forward_translator('igc_vfx_spiritTear')
def _l4_spirit_tear_ps(slot):
    if slot['retail'][0]['perm'] != 3:
        return None
    return ('vfx_forward_ps_main', ['VfxActorSpiritTear<VfxTrailAberratedNoiseTwo>', alpha_test(slot)],
            vfx_pairs(dict(noise1=2, noise2=3, mask=8, distortion=9, distortion2=10, color=11, aberration=12, shape=13,
                           shapeAlt=16, colorMask=17, dissolve=18), slot) +
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_vfxShapeSampler=s3',
             'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


# ---- V5 round 3 (fork L3) ----
# The unlit actor ubers fork B left: the three-noise skinned forms (graphs/vfx/
# actor_blend_three_noise.slang). Each program's sets are read from it.

#: The plain unlit skinned forms' samplers past the ramp, material and exposure: shape, noise,
#: the scene's depth.
_L3_SKIN_SAMPLERS = _VFX_BLEND_SKIN_SAMPLERS + ['D4_S_vfxShapeSampler=s3', 'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']

#: The three-noise forms' (form, sets) by shader.
_L3_THREE_NOISE = {
    'MM_inarius_uvScale_3noise_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided': ('VfxThreeNoiseInarius', dict(
        noise1=4, noise2=5, noise1Alt=6, noise2Alt=8, distortion=12, distortion2=13, distortionAlt=14, color=15,
        distortion2Alt=16, shape=17, noise3=19, mask=20, colorMask=21, dissolve=22)),
    'MM_3noise_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided': ('VfxThreeNoisePlain', dict(
        noise1=2, noise2=3, noise1Alt=4, noise2Alt=5, distortion=10, distortion2=11, distortionAlt=12, color=13,
        distortion2Alt=14, shape=15, noise3=17, mask=18, noise3Alt=19, colorMask=20, dissolve=21)),
}


@forward_translator(*_L3_THREE_NOISE)
def _l3_three_noise_ps(slot):
    r = slot['retail'][0]
    if r['perm'] != 0:
        return None
    form, sets = _L3_THREE_NOISE[r['shader']]
    return ('vfx_forward_ps_main', ['VfxActorBlendThreeNoise<%s>' % form, alpha_test(slot)],
            vfx_pairs(sets, slot) + _L3_SKIN_SAMPLERS)


#: The forms of graphs/vfx/actor_blend_unlit_forms.slang by (shader, permutation): the uber's
#: policies and the sets.
_L3_UNLIT_FORMS = {
    ('vfx_actor_blend_uber_unlit_fakeReflection', 0): (
        'VfxActorVertex, VfxNoiseOne, VfxDistortionOff, VfxFormAlphaTest, VfxBlendFogPlain, VfxBlendUnlitFakeReflection',
        dict(noise1=2, mask=4, color=5, shape=6, colorMask=7, shapeAlt=8, dissolve=9)),
    ('vfx_actor_blend_uber_unlit_vertexAnim_noise_directional_skinEabled', 3): (
        'VfxActorSkinned, VfxNoiseTwo, VfxDistortionOff, VfxFormAlphaTest, VfxBlendFogPlain, VfxBlendUnlitMaskGlow',
        dict(noise1=7, noise2=8, mask=11, color=12, shape=13, colorMask=14, shapeAlt=15, dissolve=16)),
}


@forward_translator(*{shader for shader, _ in _L3_UNLIT_FORMS})
def _l3_unlit_forms_ps(slot):
    r = slot['retail'][0]
    form = _L3_UNLIT_FORMS.get((r['shader'], r['perm']))
    if form is None:
        return None
    return ('vfx_forward_ps_main', ['VfxActorBlendUnlitFormed<%s>' % form[0], alpha_test(slot)],
            vfx_pairs(form[1], slot) + _L3_SKIN_SAMPLERS)


#: The instanced flipbook form's sets (graphs/vfx/actor_blend_flipbook.slang), from its
#: permutation 1; its dissolve takes the program's one CBMatTex transform.
_L3_FLIPBOOK_SETS = dict(alpha2=4, noise1=5, noise2=6, mask=7, maskAlt=8, distortion=9, distortionPM=10, color=11,
                         shape=12, colorAlt=13, shapePM=14, colorMask=15)


@forward_translator('vfx_actor_blend_uber_unlit_flipbookVerticalScroll_noise1uv2')
def _l3_flipbook_ps(slot):
    if slot['retail'][0]['perm'] != 1:
        return None
    return ('vfx_forward_ps_main', ['VfxActorBlendFlipbookScroll', alpha_test(slot)],
            vfx_pairs(_L3_FLIPBOOK_SETS, slot) + ['D4_MATTEX_VFX_DISSOLVE=%d' % mattex_row(slot)] + _VFX_BLEND_SKIN_SAMPLERS +
            ['D4_S_vfxNoiseSampler=s3', 'D4_S_pass4=s4'])


#: The polar actor's sets by permutation (graphs/vfx/actor_blend_polar.slang); 9 reads the
#: polar distortion. The emissive mask's polar tiling is the offset of the program's one
#: CBMatTex transform.
_L3_POLAR_SETS = {
    3: dict(noise1=2, noise2=3, color=4, shape=5, colorMask=6, dissolve=7),
    9: dict(noise1=2, noise2=3, distortion=5, color=6, shape=7, colorMask=8, dissolve=9),
}


@forward_translator('vfx_actor_blend_uber_unlit_polar')
def _l3_polar_ps(slot):
    perm = slot['retail'][0]['perm']
    sets = _L3_POLAR_SETS.get(perm)
    if sets is None:
        return None
    distortion = 'VfxDistortionPolar' if 'distortion' in sets else 'VfxDistortionOff'
    return ('vfx_forward_ps_main', ['VfxActorBlendPolar<%s>' % distortion, alpha_test(slot)],
            vfx_pairs(sets, slot) + ['D4_VFX_MASK_TRANSFORM=%d' % (mattex_row(slot) // 4)] + _L3_SKIN_SAMPLERS)

#: The simply lit variants (graphs/vfx/actor_blend_simple_shaped.slang), by first shader and
#: permutation: UV sets (from TEXCOORD8), fresnel interpolant (None: the last), distortion, form,
#: facing, variant and samplers. The tornado binds one VFX sampler (s4) for its shape and noises.
_L3_SIMPLE_SHAPED = {
    ('vfx_actor_blend_uber_lit_simpleLighting_vertexAnim_skinEnabled_tornado', 0): (
        dict(normal=0, noise1=1, noise2=2, mask=5, distortion=6, distortion2=7, color=8, colorMask=10, shape=11,
             dissolve=13),
        None, 'VfxDistortionTwoMaps', 'VfxSimpleMapped<VfxPbrConstant, false>', 'VfxLitFacingNever',
        'VfxSimpleShapingTornado',
        ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
         'D4_S_vfxNoiseSampler=s4', 'D4_S_passShadow=s5', 'D4_S_pass4=s6']),
    ('vfx_actor_unique_dark_shroud', 3): (
        dict(normal=0, noise1=1, noise2=2, mask=3, distortion=4, distortion2=5, color=6, shape=7, colorMask=8,
             shapeAlt=9, dissolve=10),
        14, 'VfxDistortionTwoMapsUnscaled', 'VfxSimpleMappedDielectric', 'VfxLitFacingAlways', 'VfxSimpleShapingShroud',
        _VFX_BLEND_SIMPLE_SAMPLERS + ['D4_VFX_FRESNEL_EMISSIVE=15']),
}


@forward_translator('vfx_actor_blend_uber_lit_simpleLighting_vertexAnim_skinEnabled_tornado', 'vfx_actor_unique_dark_shroud')
def _l3_simple_shaped_ps(slot):
    r = slot['retail'][0]
    form = _L3_SIMPLE_SHAPED.get((r['shader'], r['perm']))
    if form is None:
        return None
    sets, fresnel, distortion, lit, facing, shaping, samplers = form
    return ('vfx_forward_ps_main', ['VfxActorBlendSimpleShaped<VfxActorSkinned, VfxNoiseTwo, %s, VfxFormVertexAnim, '
                                    '%s, %s, %s>' % (distortion, lit, facing, shaping), alpha_test(slot)],
            vfx_pairs(sets, slot, fresnel) + samplers)


# ---- V5 round 3 (fork L5) ----
# The last lit model surfaces: the additive-mask uber (graphs/vfx/actor_additive_mask_lit.slang),
# Akarat's golden ghost (graphs/vfx/actor_golden_ghost.slang), the extruded glow's shell
# (graphs/vfx/actor_extruded_glow.slang), the tornado and the masked noise
# (graphs/vfx/actor_rough_lit.slang) and the actor's fake depth of field
# (graphs/vfx/actor_fake_dof.slang), under roots/vfx/particle_ps.slang; the distance-scaled gizmo
# (graphs/vfx/actor_gizmo_lit.slang) under roots/vfx/forward_velocity_ps.slang.

#: The additive-mask uber's samplers: the lit uber's with the blue noise's point sampler at s3,
#: the probes' cubes on the noise sampler, and the shape map's last.
_L5_ADDITIVE_SAMPLERS = ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
                         'D4_S_pass1=s4', 'D4_S_pass2=s5', 'D4_S_vfxNoiseSampler=s6', 'D4_S_passShadow=s7',
                         'D4_S_pass4=s8', 'D4_S_vfxShapeSampler=s9']
#: Its UV pairs (from TEXCOORD8), permutation 5's: the vertex program packs pairs 2..5, 8 and 10
#: for its own noises.
_L5_ADDITIVE_SETS = {5: dict(noise1=0, noise2=1, additiveGlow=6, color=7, shape=9, additiveColor=11, normal=12,
                             additiveMask=13, normalAlt=14, mask=15, colorMask=16)}


@forward_translator('actor_gBuffer_lit_vertexAnimation_additiveMask')
def _l5_additive_mask_ps(slot):
    sets = _L5_ADDITIVE_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    return ('vfx_forward_ps_main', ['VfxActorAdditiveMaskLit', alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + _L5_ADDITIVE_SAMPLERS)


# The golden ghost's pairs: the dissolve's own on the last (the vertex program's first UV again),
# the first, the occlusion, the albedo and the normal; the dissolve's cylinder through the
# program's one map transform. The exposure and the fog volumes' far depth share s1; the
# volumes and the split sum s2, the clouds s3, the reflections' cubes s4, the scene depth s6.
@forward_translator('akarat_goldenGhost')
def _l5_golden_ghost_ps(slot):
    return ('vfx_forward_ps_main', ['VfxGoldenGhost', alpha_test(slot)],
            ['D4_VFX_PAIR_dissolveAlt=0', 'D4_VFX_PAIR_ao=1', 'D4_VFX_PAIR_color=2', 'D4_VFX_PAIR_normal=3',
             'D4_VFX_PAIR_dissolve=4', 'D4_MATTEX_GOLDEN_DISSOLVE=%d' % mattex_row(slot),
             'D4_S_material=s0', 'D4_S_exposureSampler=s1', 'D4_S_pass1=s2', 'D4_S_pass2=s3', 'D4_S_pass3=s4',
             'D4_S_passShadow=s5', 'D4_S_pass4=s6'])



# The extruded glow's shell: its mask on the vertex program's seventh pair (uv0's transform 3), the
# blue noise's point sampler at s2, the lights' passes after it.
@forward_translator('prop_def_gbuff_basic_vertanim_noise_extrudedGlow', 'scene_def_gbuff_basic_vertanim_noise_extrudedGlow')
def _l5_extruded_glow_ps(slot):
    return ('vfx_forward_ps_main',
            ['VfxActorTransparent<VfxLitFrontExtrudedGlow, VfxLitFacingNone, VfxLitDimmedRoughGlowing>', alpha_test(slot)],
            ['D4_VFX_PAIR_glowMask=6', 'D4_S_material=s0', 'D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_pass1=s3',
             'D4_S_pass2=s4', 'D4_S_pass3=s5', 'D4_S_passShadow=s6', 'D4_S_pass4=s7'])


# The tornado: the normal map on the first pair; the damage ramp at s0, the noises and the
# reflections' cubes on one sampler (s5).
@forward_translator('vfx_actor_tornado_projectile')
def _l5_tornado_ps(slot):
    return ('vfx_forward_ps_main', ['VfxTornado', alpha_test(slot)],
            ['D4_VFX_PAIR_normal=0', 'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3',
             'D4_S_pass2=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_passShadow=s6', 'D4_S_pass4=s7'])


# The gizmo: its colour and mask on the first two pairs, the vertex fresnel after them.
@forward_translator('actor_gizmo_distanceScaling')
def _l5_gizmo_ps(slot):
    return ('vfx_forward_velocity_ps_main',
            ['VfxActorTransparent<VfxLitFrontGizmo, VfxLitFacingNone, VfxLitOpenRough>', alpha_test(slot)],
            ['D4_VFX_PAIR_color=0', 'D4_VFX_PAIR_mask=1', 'D4_VFX_FRESNEL=9', 'D4_S_rampSampler=s0', 'D4_S_material=s1',
             'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4', 'D4_S_pass3=s5', 'D4_S_passShadow=s6'])


# The masked noise: the distortion, noise 1, noise 2 and the mask on the four pairs; the colour
# map at s5, the reflections' cubes at s6.
@forward_translator('vfx_maskedNoise_vertAnim')
def _l5_masked_noise_ps(slot):
    return ('vfx_forward_ps_main', ['VfxMaskedNoise', alpha_test(slot)],
            ['D4_VFX_PAIR_distortion=0', 'D4_VFX_PAIR_noise1=1', 'D4_VFX_PAIR_noise2=2', 'D4_VFX_PAIR_mask=3',
             'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4',
             'D4_S_vfxNoiseSampler=s5', 'D4_S_pass3=s6', 'D4_S_passShadow=s7', 'D4_S_pass4=s8'])

# The fake depth of field on an actor: the colour, sharp shape, dissolve and blurred shape on the
# four pairs, the vertex fresnel after them; the exposure and the fog volumes' far depth share
# s1, the volumes s2, the shapes and colour s3, the dissolve s4, the scene depth s5.
@forward_translator('environmentVFX_actor_transparent_lit_fakeDoF_noShadows_noDoF_translucent_mmos')
def _l5_fake_dof_ps(slot):
    return ('vfx_forward_ps_main', ['VfxActorFakeDoF<VfxActorSkinned>', alpha_test(slot)],
            vfx_pairs(dict(color=0, shape=1, dissolve=2, shapeAlt=3), slot) +
            ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_pass1=s2', 'D4_S_vfxShapeSampler=s3',
             'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


# ---- V5 round 3 (fork L6) ----
# The lit transparent surfaces fork E left, fronts on its VfxActorTransparent under
# roots/vfx/particle_ps.slang: the banners and the eyelid (graphs/vfx/actor_transparent_env.slang),
# the two-set actor (actor_transparent_sets.slang), the cinematics' flat surfaces
# (actor_transparent_igc.slang) and the world boss's starry water (world_boss_stars.slang). Per shader: its graph and its samplers' registers, by the role the
# graph reads them in.

#: Fork E's samplers with the blue noise's point sampler: the maps, the fog's far depth (the
#: exposure's), the blue noise, the pass's, the clouds', the probes' cubes, the shadows' compare.
_L6_LIT_NOISE = 'material=s0 exposureSampler=s1 point=s2 pass1=s3 pass2=s4 pass3=s5 passShadow=s6'
#: The same without the blue noise.
_L6_LIT = 'material=s0 exposureSampler=s1 pass1=s2 pass2=s3 pass3=s4 passShadow=s5'

_L6_PS = {
    'prop_fwd_trans_basic_alphablend_doublesided_vertanim_banner':
        ('VfxActorTransparent<VfxLitFrontBanner<VfxLitEnvBannerUvs, true>, VfxLitFacingAlways, VfxLitOccluded>',
         _L6_LIT_NOISE + ' pass4=s7'),
    'scene_fwd_trans_basic_alphablend_doublesided_vertanim_banner':
        ('VfxActorTransparent<VfxLitFrontBanner<VfxLitEnvSceneBannerUvs, false>, VfxLitFacingAlways, '
         'VfxLitOccludedDielectric>', _L6_LIT_NOISE + ' pass4=s7'),
    # No fog, so no exposure's sampler.
    'prop_def_gbuff_basic_doublesided_eyelid_movement':
        ('VfxActorTransparentUnfogged<VfxLitFrontEyelid, VfxLitFacingAlways, VfxLitOccluded>',
         'material=s0 point=s1 pass1=s2 pass2=s3 pass3=s4 passShadow=s5'),
    # The alpha masks' second reads take a sampler of their own, after the exposure's.
    'actor_transparent_textureSet2_colorMult_uvDist2':
        ('VfxActorTransparent<VfxLitFrontColorMult, VfxLitFacingNone, VfxLitDimmed>',
         'material=s0 exposureSampler=s1 vfxNoiseSampler=s2 pass1=s3 pass2=s4 pass3=s5 passShadow=s6'),
    'igc_atmo_gradient':
        ('VfxActorTransparent<VfxLitFrontAtmoGradient, VfxLitFacingNone, VfxLitDimmedRoughGlowing>', _L6_LIT),
    'igc_swipefx': ('VfxActorTransparent<VfxLitFrontSwipe, VfxLitFacingAlways, VfxLitDimmedRoughGlowing>', _L6_LIT),
    'worldBoss_abyssLord_spawnpool_DELETE_starswater':
        ('VfxActorTransparent<VfxLitFrontStarsWater, VfxLitFacingNone, VfxLitDimmedRough>', _L6_LIT + ' pass4=s6'),
    'actor_blend_trans':
        ('VfxActorTransparent<VfxLitFrontBlendTrans, VfxLitFacingNone, VfxLitDimmed>', _L6_LIT + ' pass4=s6'),
    # The gradient's colour map takes a sampler of its own, before the probes'.
    'waterfall_blend_trans_am2x_cGrad_aGrad_uvDist2x':
        ('VfxActorTransparent<VfxLitFrontWaterfall, VfxLitFacingNone, VfxLitDimmedDielectric>',
         'material=s0 exposureSampler=s1 pass1=s2 pass2=s3 vfxNoiseSampler=s4 pass3=s5 passShadow=s6 pass4=s7'),
}


@forward_translator(*_L6_PS)
def _l6_ps(slot):
    graph, samplers = _L6_PS[slot['retail'][0]['shader']]
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


# ---- V5 round 4 (integrator) ----
# The surfaces laid over the opaque G-buffer (layers 22 and 18) take the G-buffer's graphs
# under roots/blend/gbuffer_blend_ps.slang, with the blend's alpha a policy.


# ---- V5 round 4 (fork S1) ----
# The environment's basic and blend-direction soft surfaces (layer 22, `*_gsoft_basic*`,
# `*_gsoft_blenddir*`): their own graphs (graphs/env/soft_basic/) under the blend root, the soft
# edge as the alpha, RT1.xy through the decal template's floored encode.

def _s1_facing(slot):
    """facing() for the decal template's encode."""
    return 'Decal' + facing(slot)


#: The soft programs' samplers: the maps, the exposure's, the blue noise's, the depth's.
_S1_SAMPLERS = 'exposureSampler=s1 point=s2 pass4=s3'

#: The dissolves': the gradient's, the maps, the exposure's, the blue noise's, the depth's.
_S1_DISSOLVE_SAMPLERS = 'gradientSampler=s0 material=s1 exposureSampler=s2 point=s3 pass4=s4'

#: Each slot's first shader -> its graph, samplers and the blend's alpha: the soft edge, or
#: (the forms whose tested alpha carries the edge) the graph's alpha.
_S1_PS = {
    'scene_def_gsoft_basic': ('EnvSoftWorldDyeHsv', _S1_SAMPLERS),
    'prop_def_gsoft_basic': ('EnvSoftPropBasic', _S1_SAMPLERS),
    # The virtual texture's page table, then its caches after the depth's.
    'scene_def_gsoft_basic_vtex': ('EnvSoftBasicVtex<VtexScene>', 'pageSampler=s1 point=s2 pass4=s3 cacheSampler=s4'),
    'prop_def_gsoft_basic_dissolve': ('EnvSoftPropDissolve', _S1_DISSOLVE_SAMPLERS, 'BlendGraphAlpha'),
    'scene_def_gsoft_blenddir': ('EnvSoftBlendDir', 'point=s1 pass4=s2'),
    'prop_def_gsoft_blenddir': ('EnvSoftPropBlendDir', 'point=s1 pass4=s2'),
    'prop_def_gsoft_blenddir_dissolve': ('EnvSoftPropBlendDirDissolve', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
    'prop_def_gsoft_basic_emissive': ('EnvSoftPropEmissive', 'point=s1 gradientSampler=s2 pass4=s3'),
    'prop_def_gsoft_basic_fuzzy_alphaControl_dissolve': ('EnvSoftPropFuzzyDissolve', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
    'scene_def_gsoft_basic_alphablend_doublesided_vertanim_banner': ('EnvSoftBanner', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
    'prop_def_gsoft_basic_alphablend_doublesided_vertanim_banner': ('EnvSoftPropBanner', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
    # `noise`: the pulse noise's map transform (its CBMatTex row).
    'prop_def_gsoft_basic_vertanim_pulseVertically': ('EnvSoftPulseVertical', 'point=s1 gradientSampler=s2 pass4=s3 noise',
                                                      'BlendGraphAlpha'),
    # No soft edge: the pulsing props' graph (the hit flash's rim through the frame once, not
    # twice as the G-buffer banner's), its albedo's alpha blended by.
    'prop_def_gsoft_emissive_pulsing_vertanim_banner_alphatest_doublesided': (
        'EnvPropPulsing', 'exposureSampler=s1 point=s2 gradientSampler=s3 noise', 'BlendGraphAlpha'),
    'prop_def_gsoft_emissive_pulsing': ('EnvPropPulsing', 'exposureSampler=s1 point=s2 gradientSampler=s3 noise',
                                        'BlendGraphAlpha'),
    # No soft edge either: the G-buffer sibling's graph, its tested alpha blended by.
    'scene_def_gsoft_basic_bluenoise_alphatest_doublesided': ('EnvBlueNoiseDyed<BlueNoisePlain>', 'point=s1',
                                                              'BlendGraphAlpha'),
    'prop_def_gsoft_basic_bluenoise_alphatest_doublesided': ('EnvSoftBlueNoise', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
    'scene_def_gsoft_basic_alphablend_doublesided': ('EnvPropDyed<PropLayoutAt7>', 'point=s1', 'BlendGraphAlpha'),
    'scene_def_gsoft_basic_skittering': ('EnvSoftSkittering',
                                         'point=s1 skitterSampler=s2 pass4=s3 skitterColorSampler=s4'),
    'prop_def_gsoft_basic_emissive_pulsing_vertanim_breathing': ('EnvSoftPropSteady', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
    'scene_def_gsoft_basic_fuzzy_vertanim_banner_alphaControl': ('EnvSoftFuzzyBanner', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
    # The G-buffer sibling's graph under the soft edge.
    'prop_def_gsoft_emissive_pulseVertically': ('EnvPropPulseVertical',
                                                'exposureSampler=s1 point=s2 gradientSampler=s3 pass4=s4 noise'),
    'prop_def_gsoft_basic_vao': ('EnvSoftPropVao', 'point=s1 pass4=s2'),
    'scene_def_gsoft_ditheredAlpha_alphaTested': ('EnvSoftDitheredAlpha', 'point=s1 pass4=s2', 'BlendGraphAlpha'),
}


def _s1_define(token, slot):
    """A sampler's define, or `noise`'s map transform row."""
    return 'D4_MATTEX_NOISE=%d' % mattex_row(slot) if token == 'noise' else 'D4_S_' + token


@forward_translator(*_S1_PS)
def _s1_ps(slot):
    graph, samplers, *blend = _S1_PS[slot['retail'][0]['shader']]
    return ('gbuffer_blend_ps_main', [graph, alpha_test(slot), _s1_facing(slot), (blend or ['BlendSoftEdge'])[0]],
            [_s1_define(s, slot) for s in samplers.split()])


def _s1_like(shader):
    """The opaque sibling's vertex translator, asked on this program."""
    return lambda slot: VERTEX_TRANSLATORS[shader](slot)


#: Each vs_forward program of the soft surfaces -> its spec; the shaders' other slots decline.
_S1_VS = {
    # 5: the dissolve's position and box, then its sets.
    '02426a733475ebb3': lambda slot: ('object_vs_main', [_env_list('P BoxO 0 [1] [0] 2 3 -')]),
    # 52: the vertex colour in linear, the fade on COLOR1.
    '1f06a365c8a6bbed': lambda slot: ('object_vs_main', [_env_list('0 [1] [0] 2', 'RawLinearColor')]),
    # 159: the scene flutter, its noise through transform 2.
    '5ace60bfa662b042': lambda slot: _instanced_anim(slot, _env_list('I16 0 1 2 3 [3] [1] 4 5 6 -'), 'VertexBanner'),
    # 229: the same flutter on a prop.
    '8c93cc9311d64504': lambda slot: ('object_anim_vs_main', [_env_list('0 1 2 3 [3] [1] 4 5 6 -', first=8),
                                                              'VertexPropFlutter<2>']),
    # 246: the opaque pulseVertically's sets; the pulse's wave under its band.
    '9b099181def2f70a': lambda slot: ('object_anim_vs_main', [_env_list('P u0 - 0 1 2 -'), 'VertexPulseVertical']),
    'cbce07b4dcd8e63f': _s1_like('scene_def_gbuff_basic_fuzzy_vertanim_banner'),
    # 362: uv0 raw, then the sets.
    'eb4e8587fbf99bda': _instanced(_env_list('u0 - 0 [1] [0] 2')),
    'f06148521848709e': _s1_like('prop_def_gbuff_basic_emissive_pulsing_vertanim_breathing'),
}


@vertex_translator('prop_def_gsoft_basic_fuzzy_alphaControl_dissolve', 'prop_def_gsoft_basic_vao',
                   'scene_def_gsoft_basic_alphablend_doublesided_vertanim_banner',
                   'prop_def_gsoft_basic_alphablend_doublesided_vertanim_banner',
                   'prop_def_gsoft_basic_vertanim_pulseVertically',
                   'scene_def_gsoft_basic_fuzzy_vertanim_banner_alphaControl', 'scene_def_gsoft_basic_skittering',
                   'prop_def_gsoft_basic_emissive_pulsing_vertanim_breathing')
def _s1_vs(slot):
    fn = _S1_VS.get(slot['program'])
    return fn(slot) if fn else None


# ---- V5 round 4 (fork S2) ----
# The environment's other soft surfaces (layer 22): parallax occlusion, glass, ice, the two-layer
# blends, hatred, triplanar (graphs/env/soft/), under the blend root with the soft edge as the
# alpha and fork S1's decal-template encode of RT1.xy.

#: The soft programs' samplers past the maps': the blue noise's, the parallax's, the depth's.
_S2_POM_SAMPLERS = ['D4_S_point=s1', 'D4_S_pomSampler=s2', 'D4_S_pass4=s3']
#: The blue noise's and the depth's.
_S2_SAMPLERS = ['D4_S_point=s1', 'D4_S_pass4=s2']
#: The dissolves': the edge's gradient first, then the maps', the blue noise's, the depth's.
_S2_DISSOLVE_SAMPLERS = ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_point=s2', 'D4_S_pass4=s3']
#: The props' world dissolves': the exposure's before the blue noise's.
_S2_WORLD_SAMPLERS = ['D4_S_gradientSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
                      'D4_S_pass4=s4']


def _s2_flowing(slot, flow, plain):
    """The flowing permutation's graph where the program reads the flow map (88)."""
    return flow if 88 in slot['retail'][0]['textures'] else plain


#: Per shader: its graph (or a function of the slot that names it) and its samplers.
_S2_PS = {
    'scene_def_gsoft_parallaxocclusion': ('EnvSoftParallaxOcclusion', _S2_POM_SAMPLERS),
    'scene_def_gsoft_parallaxocclusion_emissive_flicker': ('EnvSoftParallaxEmissiveFlicker', _S2_POM_SAMPLERS),
    # The distortion map has its own sampler, between the parallax's and the depth's.
    'scene_def_gsoft_parallaxocclusion_wo_normals_distort2': ('EnvSoftParallaxDistorted', [
        'D4_S_point=s1', 'D4_S_pomSampler=s2', 'D4_S_uvNoiseSampler=s3', 'D4_S_pass4=s4']),
    'scene_def_gsoft_hatred': (lambda slot: _s2_flowing(slot, 'EnvSceneHatredFlow', 'EnvSceneHatredPlain'),
                               _S2_SAMPLERS),
    'prop_def_gsoft_hatred_dissolve': (lambda slot: 'EnvSoftHatredDissolve<%s>' % _s2_flowing(
        slot, 'HatredFlow', 'HatredPlain'), _S2_DISSOLVE_SAMPLERS),
    'prop_def_gsoft_hatred_dissolve_world': (lambda slot: 'EnvSoftHatredDissolveWorld<%s>' % _s2_flowing(
        slot, 'HatredFlow, HatredWorldAt12', 'HatredPlain, HatredWorldAt11'), _S2_WORLD_SAMPLERS),
    'scene_def_gsoft_hatred_dissolve_world_sine': (
        'EnvSoftSceneHatredDissolveWorldSine<HatredPlain, HatredWorldAt11>', _S2_DISSOLVE_SAMPLERS),
    'prop_def_gsoft_hatred': (lambda slot: 'EnvSoftPropHatred<%s>' % _s2_flowing(slot, 'HatredScene', 'HatredScenePlain'),
                              _S2_SAMPLERS),
    'scene_def_gsoft_layered_2_directional_blend': ('EnvLayered2Directional', _S2_SAMPLERS),
    'scene_def_gsoft_layered_2_mask_blend': ('EnvLayered2MaskBlend', _S2_SAMPLERS),
    'prop_def_gsoft_layered_2_directional_blend': ('EnvSoftLayered2Prop', _S2_SAMPLERS),
    'scene_def_gsoft_layered_2_directional_blend_HSVcontrol': ('EnvLayered2HsvControl', _S2_SAMPLERS),
    'scene_def_gsoft_layered_2_directional_blend_softBlendControl': ('EnvLayered2SoftBlend', _S2_SAMPLERS),
    # The glass covers by its albedo's alpha, no soft edge (fork W's BlendGraphAlpha).
    'scene_def_gsoft_glass': ('EnvSoftGlass', ['D4_S_point=s1'], 'BlendGraphAlpha'),
    'scene_def_gsoft_basic_emissive': ('EnvSoftSceneEmissive', ['D4_S_point=s1', 'D4_S_gradientSampler=s2',
                                                                'D4_S_pass4=s3']),
}


@forward_translator(*_S2_PS)
def _s2_ps(slot):
    graph, samplers, *blend = _S2_PS[slot['retail'][0]['shader']]
    graph = graph(slot) if callable(graph) else graph
    return ('gbuffer_blend_ps_main', [graph, alpha_test(slot), 'Decal' + facing(slot), (blend or ['BlendSoftEdge'])[0]],
            samplers)


#: The forms that build their normal in view space, on fork W's view-graph blend root, each
#: covering by its graph's alpha: the graph (None declines the slot) and the samplers.
_S2_VIEW_PS = {
    'scene_def_gsoft_glass_simple': (lambda slot: 'EnvSoftGlassSimple', ['D4_S_exposureSampler=s1', 'D4_S_point=s2']),
    'scene_def_gsoft_triplanar_dirShrink_narrowAlpha': (
        lambda slot: {0: 'EnvSoftTriplanarNarrow', 2: 'EnvSoftTriplanarFuzzyNarrow'}.get(slot['retail'][0]['perm']),
        ['D4_S_pass4=s1']),
    'scene_def_gsoft_ice_parallax': (lambda slot: 'EnvSoftIceParallax', _S2_SAMPLERS),
}


@forward_translator(*_S2_VIEW_PS)
def _s2_view_ps(slot):
    graph, samplers = _S2_VIEW_PS[slot['retail'][0]['shader']]
    graph = graph(slot)
    if graph is None:
        return None
    return ('water_blend_ps_main', [graph, alpha_test(slot), 'Decal' + facing(slot), 'BlendGraphAlpha'], samplers)


# The vertex halves: the opaque siblings' programs with the soft forms' outputs. The parallax
# forces its normal up where EnvForceVertNormalUp says (roots/blend/soft_instanced_vs.slang).
vertex_translator('scene_def_gsoft_parallaxocclusion')(
    lambda slot: ('soft_instanced_up_vs_main', VERTEX_TRANSLATORS['scene_def_gbuff_parallaxocclusion'](slot)[1]))
for _s2_soft, _s2_opaque in {
    'prop_def_gsoft_hatred_dissolve': 'prop_def_gbuff_hatred_dissolve',
    'prop_def_gsoft_hatred_dissolve_world': 'prop_def_gbuff_hatred_dissolve_world',
    'scene_def_gsoft_hatred_dissolve_world_sine': 'scene_def_gbuff_hatred_dissolve_world',
    'scene_def_gsoft_triplanar_dirShrink_narrowAlpha': 'scene_def_gbuff_triplanar_noAlbedo_dirShrink',
}.items():
    vertex_translator(_s2_soft)(VERTEX_TRANSLATORS[_s2_opaque])
# The scenery hatred's flowing permutation is 4 here (8 in the opaque one).
vertex_translator('scene_def_gsoft_hatred')(lambda slot: _instanced_anim(
    slot, 'HatredFlickerUvs<%s>' % _env_list('u0 - I16 0 -'), 'VertexHatredMagnet') if slot['retail'][0]['perm'] == 4
    else _instanced_anim(slot, 'HatredFlickerAtUvs<%s, 9>' % _env_list('I16 0 -'), 'VertexHatredMagnet'))
# The props' hatred: uv0 raw where it flows, transform 0, the flicker (graphs/vertex/env/soft_uvs.slang).
vertex_translator('prop_def_gsoft_hatred')(lambda slot: ('object_anim_vs_main', [
    'HatredPropFlickerUvs<%s, 10>' % _env_list('u0 - - - 0 -') if slot['retail'][0]['perm'] == 12 else
    'HatredPropFlickerUvs<%s, 9>' % _env_list('0 -', first=8), 'VertexHatredDissolve']))
# The glass's and the basic emissive's shared program: transforms 0 to 4 on uv0.
vertex_translator('scene_def_gsoft_glass', 'scene_def_gsoft_basic_emissive')(
    lambda slot: ('instanced_vs_main', [_env_list('0 1 2 3 4 -'), normal_frame(slot)]))
# The distorted parallax: the instance's TEXCOORD16 on TEXCOORD7, transforms 0 and 1 on uv0.
vertex_translator('scene_def_gsoft_parallaxocclusion_wo_normals_distort2')(
    lambda slot: ('instanced_vs_main', ['InstanceRow16Uvs<%s>' % _env_list('0 1', first=8), normal_frame(slot)]))


# ---- V5 round 4 (fork W) ----
# Layer 18's water (`*_gwatr_*`, the actor, IGC and VFX water): the G-buffer's targets over the
# refraction copy (roots/blend/water_blend_ps.slang). A vertex translator here answers only
# its own vs_forward programs, so the shaders' other slots keep their specs.

def _w_like(shader):
    """The opaque sibling's vertex translator, asked on this program."""
    return lambda slot: VERTEX_TRANSLATORS[shader](slot)


def _w_spec(entry, *specialize):
    return lambda slot: (entry, list(specialize))


def _w_stretched(scale, routing, first=7):
    """An env list on uv0 stretched by the instance's or the object's scale (graphs/water/vertex.slang)."""
    return _env_list(routing, first=first).replace('EnvUvList<', 'WaterStretchedList<Water%sScale, ' % scale)


def _w_wave(transforms, pairs):
    """The blood wave's: the skinned wind noise (textures 100, 99 and 108's transforms), the
    pairs as the program packs them, the alpha's fresnel after them."""
    anim = 'VertexWindNoise<WindNoiseSkinned, %d, %d, %d>' % transforms
    return _w_spec('object_anim_vs_main', 'VfxActorListUvs<VfxActorMovedSpace<VfxActorSkinnedSpace, %s>, '
                   'WaterFresnelAlpha, %d, %d, %d>' % (anim, *_wind_pairs(pairs)), anim)


#: Each vs_forward program of the water's -> its spec. Most are their opaque siblings' programs
#: with the water's outputs.
_W_VS = {
    # 322: the flat simulations: the opaque va_flat's pose, its fade on COLOR0.
    'd12a7fc261d29bf8': _w_like('prop_def_gbuff_va_flat'),
    # 87: the simulated water: the opaque simulation's pose, its emissive fresnel alone.
    '375fb1043a725c67': _w_spec('object_pose_vs_main', 'WaterSimulationUvs', 'VfxSimulationPose'),
    # 107, 340: the IGC blood's held simulation, with the values baked beside it.
    '4221551259d34ef5': _w_spec('object_pose_vs_main', 'WaterHeldValuesUvs', 'SimulationPoseHeld'),
    'df873c87a49aeedb': _w_spec('object_pose_vs_main', 'WaterHeldValuesUvs', 'SimulationPoseHeld'),
    # 170, 270: the IGC blood's VAT3 lookup.
    '5f4a31725b6ebee7': _w_like('IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3'),
    'a90e3342d7a28282': _w_like('IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3'),
    # 108, 283, 265: the blood wave's uber.
    '431f46efad7dea70': _w_wave((3, 2, 7), '0 1 2 [2] 3 [3] 4 5 6 7 8 [6] [7] 9'),
    'b3d5265999837a45': _w_wave((4, 3, 9), '0 1 2 3 4 [3] [4] 5 6 7 8 9 10 [8] [9] 11'),
    'a74cb67cc9f404f6': _w_wave((3, 2, 8), '0 1 2 3 [2] [3] 4 5 6 7 8 9 [7] [8] 10'),
    # 117: the parallax's, on the stretched uv0.
    '477799e243a80a0c': _instanced(_w_stretched('Instance', '0 1 2 -')),
    # 123: the two-layer blend's.
    '49dfc1c934d16477': _w_like('scene_def_gbuff_layered_2_directional_blend_vtex'),
    # 166: the rigid VAT, its raw sets and pairs on the stretched uv0.
    '5de2472b1673a3b0': lambda slot: _vat(slot, _w_stretched('Object', 'P u0 - u1 - u2 - u3 - 0 [1] [0] 2 3 4'),
                                          'VatRigid<%s, VatNoSettle>'),
    # 190: the glass's pairs and the flicker seed.
    '6f34ab9f93b6e85c': _w_spec('object_vs_main', _env_list('0 1 2 [2] [1] 3 4 5 6 - SeedO')),
    # 225, 273, 297: the ice's position, uv0 and pairs; the props' and `scene_def_gwatr_ice`'s
    # uv0 stretched.
    '8b7a053777373075': _w_spec('object_vs_main', _w_stretched('Object', 'P u0 - 0 1 [2] [0] 3 4')),
    'a9c5f14065e2ee38': _instanced(_env_list('P u0 - 0 1 [2] [0] 3 4')),
    'bea7919222384a78': _instanced(_w_stretched('Instance', 'P u0 - 0 1 [2] [0] 3 4')),
    # 313: the hero's glass.
    'ca0872a0e54756f9': _w_spec('object_vs_main', _env_list('P u0 - 0 1 2 [1] [2] 3 4 5 6 - SeedO')),
    # 335: the soulstone's eleven transforms on the stretched uv0.
    'd9414c698aecabdc': _w_spec('object_vs_main', _w_stretched('Object', '0 1 2 3 4 5 6 7 8 9 10 -')),
    # 365: the IGC water, at rest.
    'ec7a0ecd0f809c04': _w_spec('object_pose_vs_main', _env_list('0 1 2 -', first=8), 'ObjectRestPose<NoVertexAnim>'),
    # 69, 99, 350: the ripple field's uv, then the pairs; the rising water's calm after them.
    '28d845f273dd2713': _instanced('WaterRisingUvs<WaterWorldInstance, WaterRippleUvs<WaterWorldInstance, %s>>'
                                   % _env_list('0 1 2 3 4 -', first=8)),
    '3e7b9a6a04dd6700': _w_spec('object_vs_main', 'WaterRippleUvs<WaterWorldSkinned, %s>' % _env_list('0 [1] 2 -', first=8)),
    'e279f39b689e9172': _w_spec('object_pose_vs_main', 'WaterRippleUvs<WaterWorldRest, %s>' % _env_list(''),
                                'ObjectRestPose<NoVertexAnim>'),
    # 243: the dissolving liquid: the position, no raw sets, then its pairs.
    '985368c1461b184b': _w_spec('object_anim_vs_main', _env_list('[0] 1 2 3 4 [3] 5 [5] 6 7 8 9 0 -', 'RawPosition', 9),
                                'VertexLiquidWaves'),
    # 232: the world-space liquid: the wind noise at rest, its pairs alone.
    '8fd9939280be8c32': _w_spec('object_pose_vs_main', 'WaterVfxPairs<VfxActorRestSpace, %d, %d, %d>'
                                % _wind_pairs('0 1 2 3 4 [4] 5 [5] 6 7 [7] 8'),
                                'ObjectRestPose<VertexWindNoise<WindNoiseRest, 5, 4, 7>>'),
}

_W_SHADERS = ('prop_def_gwatr_ice_regularUV', 'vfx_actor_unique_bloodWave', 'prop_water_liquid_dissolve_skinned',
              'scene_def_gwatr_ice_regularUV', 'vfx_actor_unique_worldSpaceLiquid', 'scene_def_gwatr_icicle',
              'vfx_actor_gBufferWater_simulation_lit_pbr_water', 'IGC_actor_water_pbr_blood_static',
              'prop_def_gwatr_va_flat', 'scene_def_gwatr_ice', 'prop_def_gwatr_ice',
              'prop_def_gsoft_glass_wigglyHighlight', 'scene_def_gsoft_ice_parallax_B',
              'scene_def_gsoft_parallax_ice_soulstone', 'scene_def_gwatr_water',
              'Actor_water_pbr_stochastic_vertAnim_flat', 'IGC_actor_water_pbr_blood_glob_FBX',
              'prop_def_gwatr_ice_vertAnim_vat_rigid_body_dynamic', 'vfx_actor_unique_ancient_gsoft',
              'IGC_actor_gbuff_pbr_blood_VAT3', 'IGC_actor_gbuff_pbr_blood_mblur_VAT', 'IGC_actor_water_pbr_blood_VAT',
              'IGC_actor_water_pbr_blood_VAT3', 'IGC_water', 'procgen_water_golem', 'treasure_goblin_socketable',
              'IGC_actor_gbuff_pbr_blood_static', 'hero_opaque_gsoft_glass_wigglyHighlight',
              'scene_def_gsoft_blendheight', 'scene_def_gsoft_parallax', 'scene_def_gsoft_parallax_ice',
              'scene_def_gwatr_basic', 'scene_def_gwatr_rising', 'scene_def_gwatr_worldUV',
              'vfx_actor_gwater_unique_waterfall')


@vertex_translator(*_W_SHADERS)
def _w_vs(slot):
    fn = _W_VS.get(slot['program'])
    return fn(slot) if fn else None

#: Each pixel slot's first shader -> its graph, its blend's alpha and its samplers: the depth's
#: (pass4), the refraction copy's (pass3), the maps' (material), the blue noise's (point).
_W_PS = {
    'prop_def_gwatr_va_flat': ('WaterFlatSoft', 'BlendGraphAlpha', 'pass4=s1 pass3=s0'),
    'Actor_water_pbr_stochastic_vertAnim_flat': ('WaterFlatStochastic', 'BlendGraphAlpha', 'point=s0 pass3=s1 pass4=s2'),
    'IGC_actor_water_pbr_blood_VAT3': ('WaterIgcHeld<WaterHeldAt8Uvs>', 'BlendWhole', 'pass4=s1 pass3=s0'),
    'IGC_actor_water_pbr_blood_VAT': ('WaterIgcHeld<WaterHeldAt7Uvs>', 'BlendWhole', 'pass4=s1 pass3=s0'),
    'IGC_actor_gbuff_pbr_blood_VAT3': ('WaterIgcBlood<WaterHeldAt8Uvs>', 'BlendGraphAlpha', 'point=s0 pass4=s1'),
    'IGC_actor_gbuff_pbr_blood_mblur_VAT': ('WaterIgcBlood<WaterHeldAt7Uvs>', 'BlendGraphAlpha', 'point=s0 pass4=s1'),
    'IGC_actor_gbuff_pbr_blood_static': ('WaterIgcBloodStatic', 'BlendWhole', ''),
    'IGC_actor_water_pbr_blood_glob_FBX': ('WaterIgcGlob', 'BlendWhole', 'point=s0 pass4=s2 pass3=s1'),
    'scene_def_gwatr_water': ('WaterRippled', 'BlendGraphAlpha', 'pass4=s2 pass3=s1'),
    'IGC_actor_water_pbr_blood_static': ('WaterIgcStatic', 'BlendWhole', 'pass4=s2 pass3=s1'),
}


@forward_translator(*_W_PS)
def _w_ps(slot):
    graph, blend, samplers = _W_PS[slot['retail'][0]['shader']]
    return ('water_blend_ps_main', [graph, alpha_test(slot), 'Decal' + facing(slot), blend],
            ['D4_S_' + s for s in samplers.split()])


# fork W2
# The water programs fork W left: the ice (graphs/water/ice.slang).

#: The ice's samplers: the maps', the page table's, the blue noise's, the refraction copy's, the
#: depth's, the virtual texture caches'.
_W2_ICE_SAMPLERS = ['D4_S_pageSampler=s1', 'D4_S_point=s2', 'D4_S_pass3=s3', 'D4_S_pass4=s4', 'D4_S_cacheSampler=s5']


@forward_translator('prop_def_gwatr_ice', 'scene_def_gwatr_ice', 'prop_def_gwatr_ice_vertAnim_vat_rigid_body_dynamic')
def _w2_ice(slot):
    """The scenes' ice takes no hit flash; the rigid VAT's sets ride three interpolants further on;
    the forms flagged 16 read the depth colour's red alone."""
    r = slot['retail'][0]
    uvs = 'WaterIceAt12Uvs' if r['shader'].endswith('_dynamic') else 'WaterIceAt9Uvs'
    hit = 'WaterIceUnhit' if r['shader'].startswith('scene_') else 'WaterIceHit'
    color = 'WaterIceDepthGrey' if r['flags'] & 16 else 'WaterIceDepthRgb'
    return ('water_blend_ps_main', ['WaterIce<%s, %s, %s>' % (uvs, hit, color), alpha_test(slot),
                                    'Decal' + facing(slot), 'BlendWhole'], _W2_ICE_SAMPLERS)


@forward_translator('prop_water_liquid_dissolve_skinned')
def _w2_liquid(slot):
    """The skinned liquid (graphs/water/liquid.slang): its samplers the exposure's, the blue
    noise's, the distortion's and the depth's."""
    return ('water_blend_ps_main', ['WaterLiquidDissolve', alpha_test(slot), 'Decal' + facing(slot), 'BlendSoftEdge'],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_uvNoiseSampler=s3', 'D4_S_pass4=s4'])


@forward_translator('vfx_actor_gBufferWater_simulation_lit_pbr_water')
def _w2_vfx_simulation(slot):
    """The effects' simulated water (graphs/water/vfx.slang) on the G-buffer's template."""
    return ('gbuffer_blend_ps_main', ['WaterVfxSimulation', alpha_test(slot), 'Decal' + facing(slot),
                                      'BlendGraphAlpha'],
            ['D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_pass3=s3', 'D4_S_pass4=s4'])


@forward_translator('vfx_actor_unique_worldSpaceLiquid')
def _w2_world_liquid(slot):
    """The effects' world-space liquid (graphs/water/vfx.slang)."""
    return ('water_blend_ps_main', ['WaterWorldLiquid', alpha_test(slot), 'Decal' + facing(slot), 'BlendGraphAlpha'],
            ['D4_S_pass3=s1', 'D4_S_uvNoiseSampler=s2', 'D4_S_pass4=s3'])


#: The blood wave's sets by permutation, read from its pixel programs (its vertex program packs
#: them by its switches), and its vertex fresnel's TEXCOORD.
_W2_BLOOD_UV_SETS = {
    0: (dict(normal=0, noise1=1, mask=6, color=7, shape=8, colorMask=10, shapeAlt=11, dissolve=13), 15),
    6: (dict(normal=0, noise1=1, mask=6, distortion=7, color=8, shape=9, colorMask=11, shapeAlt=12, dissolve=14), 16),
    9: (dict(normal=0, noise1=1, noise2=2, mask=7, distortion=8, color=9, shape=10, colorMask=12, shapeAlt=13,
             dissolve=15), 16),
}


@forward_translator('vfx_actor_unique_bloodWave')
def _w2_blood_wave(slot):
    """The blood wave (graphs/water/vfx.slang): the uber's noise and distortion by the maps present."""
    r = slot['retail'][0]
    sets = _W2_BLOOD_UV_SETS.get(r['perm'])
    if sets is None:
        return None
    noise = 'VfxNoiseTwo' if 98 in r['textures'] else 'VfxNoiseOne'
    distortion = 'VfxDistortionMapped' if 105 in r['textures'] else 'VfxDistortionOff'
    return ('gbuffer_blend_ps_main', ['WaterVfxBloodWave<%s, %s>' % (noise, distortion), alpha_test(slot),
                                      'Decal' + facing(slot), 'BlendGraphAlpha'],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in sets[0].items()] + ['D4_VFX_FRESNEL=%d' % sets[1]] +
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass3=s3',
             'D4_S_vfxShapeSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6'])


@forward_translator('scene_def_gwatr_icicle')
def _w2_icicle(slot):
    """The icicle (graphs/water/icicle.slang)."""
    return ('water_blend_ps_main', ['WaterIcicle', alpha_test(slot), 'Decal' + facing(slot), 'BlendGraphAlpha'],
            ['D4_S_point=s1', 'D4_S_pass3=s2', 'D4_S_pass4=s3'])


# ---- V5 round 4 (fork A) ----
# The characters' and the effects' soft surfaces (layer 22): the heroes', items' and mounts'
# `*_gsoft*` on the character template with one alpha in the w lanes
# (roots/blend/actor_blend_ps.slang), the effects' on the environment's (gbuffer_blend_ps).

#: The character programs' samplers with the depth's after the blue noise's.
_A_ACTOR_SAMPLERS = ['D4_S_pass4=s3']


def _a_actor(graph, blend='ActorBlendSoftEdge'):
    """A character soft surface: its graph under the actor blend root."""
    return lambda slot: ('actor_blend_ps_main', [graph, alpha_test(slot), 'Decal' + facing(slot), clip_volume(slot),
                                                 blend], actor_defines(slot) + _A_ACTOR_SAMPLERS)


def _a_color_noise(graph, blend='ActorBlendSoftEdge', rows=(16, 20, 44, 48)):
    """The colour noise's: the gradient through s3, the noise through s4, the depth through s5;
    the transforms of 51, 99, 10 and 11 in CBMatTex @p rows (the mounts' 16, 20, 44 and 48)."""
    return lambda slot: ('actor_blend_ps_main', [graph, alpha_test(slot), 'Decal' + facing(slot), clip_volume(slot),
                                                 blend],
                         [d for d in actor_defines(slot) if not d.startswith('D4_MATTEX_')] + [
                             'D4_S_uvNoiseSampler=s4', 'D4_S_pass4=s5'] + [
                             'D4_MATTEX_%s=%d' % kv for kv in zip(
                                 ('CNOISE_NORMAL', 'CNOISE_NOISE', 'CNOISE_DISTORTION', 'EMISSIVE'), rows)])


def _a_hero_color_noise(layout, slot, rows=(16, 20, 44, 48)):
    """The heroes' soft colour noise in @p layout's places: by the druid's dissolve (its noise
    map through the material's sampler, as read), the rest as the mounts'."""
    druid = reads(slot, 'cb3', 62)
    graph = 'HeroSoftColorNoise<%s, %s>' % ('HeroDissolveDruid' if druid else 'HeroDissolveOff', layout)
    entry, specialize, defines = _a_color_noise(graph, rows=rows)(slot)
    if druid:
        defines = [d for d in defines if not d.startswith('D4_S_dissolveNoiseSampler=')] + [
            'D4_S_dissolveNoiseSampler=s0']
    return entry, specialize, defines


def _a_vfx_soft_anim(slot):
    """The VFX uber's soft `_vertexAnim`: the G-buffer form's sets by permutation, its dissolve
    softened over the depth gap (the depth's sampler after the noise's), its alpha blended by."""
    sets = _VFX_FORM_UV_SETS.get(('vfx_actor_gBuffer_uber_lit_pbr_vertexAnim', slot['retail'][0]['perm']))
    if sets is None:
        return None
    pbr = 'VfxPbrMapped' if 112 in slot['retail'][0]['textures'] else 'VfxPbrConstant'
    return ('gbuffer_blend_ps_main', ['VfxActorSoftUberAnim<%s, %s, %s, %s>' % (*vfx_actor_policies(slot), pbr),
                                      alpha_test(slot), 'Decal' + facing(slot), 'BlendGraphAlpha'],
            vfx_pairs(sets, slot) + _VFX_DITHERED_SAMPLERS + ['D4_S_pass4=s6'])


def _a_vfx_soft_tested(form, samplers):
    """The skinned `_vertexAnim` uber's soft forms (the waterfall, the G-buffer water): the G-buffer
    form's sets by permutation, its alpha softened and faded, blended by."""
    def spec(slot):
        sets = _VFX_ANIM_UV_SETS.get(slot['retail'][0]['perm'])
        if sets is None:
            return None
        noise = 'VfxNoiseTwo' if 98 in slot['retail'][0]['textures'] else 'VfxNoiseOne'
        return ('gbuffer_blend_ps_main', ['VfxActorSoftUberTested<VfxActorSkinned, %s, VfxDistortionTwoMaps, %s, '
                                          'VfxNormalPlain>' % (noise, form), alpha_test(slot), 'Decal' + facing(slot),
                                          'BlendGraphAlpha'],
                ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] + ['D4_VFX_FRESNEL=%d' % last_texcoord(slot)] + samplers)
    return spec


def _a_with(spec, defines):
    """@p spec with @p defines added."""
    entry, specialize, extra = spec
    return entry, specialize, extra + defines


#: Each pixel slot's first shader -> its translator.
_A_PS = {
    'vfx_actor_gSoft_uber_lit_pbr_vertexAnim': _a_vfx_soft_anim,
    # The blue noise's sampler before the shape's (the dithered coverage), the depth's last.
    'vfx_actor_gbuffer_unique_waterfall': _a_vfx_soft_tested('VfxFormWaterfall',
                                                             _VFX_DITHERED_SAMPLERS + ['D4_S_pass4=s6']),
    'vfx_actor_gBufferWater_uber_lit_pbr_vertexAnim_skinEnabled': _a_vfx_soft_tested(
        'VfxFormVertexAnim', _VFX_TESTED_SAMPLERS + ['D4_S_pass4=s5']),
    'item_gsoft': _a_actor('ItemOpaque<ItemLayoutPulse, ItemOpacityAlbedo, ItemShadingStandard>'),
    'mount_gsoft': _a_actor('MountOpaque<MountOpacityAlbedo>'),
    'mount_gsoft_colorNoise_emissive': _a_color_noise('MountColorNoise<MountOpacityColorNoiseAlbedo>'),
    'hero_gsoft_colorNoise_emissive': lambda slot: _a_hero_color_noise('HeroSoftNoiseMountLayout', slot),
    'hero_gsoft_alphatest_colorNoise_emissive': lambda slot: _a_hero_color_noise('HeroSoftNoiseMountLayout', slot),
    # The vertex noise's places move the transforms' rows too.
    'hero_gsoft_colorNoise_emissive_vertAnim_noise_directional': lambda slot: _a_hero_color_noise(
        'HeroSoftNoiseDirectionalLayout', slot, (36, 8, 24, 28)),
    # The G-buffer particle's root (every w lane 0) and pairs; the depth's sampler after the noise's.
    'vfx_particle_gSoft_uber_lit_dithered': lambda slot: (
        'vfx_particle_gbuffer_ps_main',
        ['VfxParticleGSoftDithered<%s, VfxParticleSoftFresnel%s>' % (
            _vfx_particle_gbuffer_switches(slot['retail'][0]['textures']),
            'On' if slot['retail'][0]['flags'] & 16 else 'Off'),
         'VfxParticleAlphaTestHalf', facing(slot)],
        _vfx_particle_gbuffer_pairs(_VFX_GBUFFER_PAIRS, slot['retail'][0]['textures']) + [
            'D4_S_rampSampler=s0', 'D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_vfxShapeSampler=s3',
            'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5']),
    # The view-space normal's blend root; the damage ramp through s0, the maps through s1.
    'vfx_actor_unique_bloodCover': lambda slot: (
        'water_blend_ps_main', ['VfxBloodCover', alpha_test(slot), 'Decal' + facing(slot), 'BlendGraphAlpha'],
        ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass4=s3']),
    # The distortion through s2 as the opaque lava's, the depth through s3.
    'procgen_lava_monster_opaque_pbr_rock': lambda slot: _a_with(
        _a_actor('ProcgenLavaRock', 'ActorBlendSoftFade')(slot), ['D4_S_uvNoiseSampler=s2']),
    'aaikman_shaderTest': lambda slot: ('water_blend_ps_main', ['EnvShaderTest', alpha_test(slot),
                                                                'Decal' + facing(slot), 'BlendWhole']),
}


@forward_translator(*_A_PS)
def _a_ps(slot):
    return _A_PS[slot['retail'][0]['shader']](slot)


def _a_like(shader):
    """The opaque sibling's vertex translator, asked on this program."""
    return lambda slot: VERTEX_TRANSLATORS[shader](slot)


def _a_red_masked(spec):
    """@p spec's wind masked by the vertex colour's red too (V1's VertexWindNoiseRedMask)."""
    entry, specialize, *extra = spec
    return (entry, [s.replace('VertexWindNoise<', 'VertexWindNoiseRedMask<') for s in specialize], *extra)


#: Each vs_forward program of the soft surfaces -> its spec; the shaders' other slots decline.
_A_VS = {
    # 171: the skinned `_vertexAnim` uber's wind noise and pairs; 179, the waterfall's, its wind
    # masked by the vertex red where Use Vertex Red for Vert Anim Mask is on.
    '5f6b99d7239a1a69': _a_like('vfx_actor_gbuffer_uber_lit_pbr_vertexAnim_skinEnabled'),
    '6572be89e809b4b2': lambda slot: _a_red_masked(
        VERTEX_TRANSLATORS['vfx_actor_gbuffer_uber_lit_pbr_vertexAnim_skinEnabled'](slot)),
    # 289: the heroes' colour noise: the mounts' sets (the raw normal at TEXCOORD11, fourteen
    # transforms from 12, zeros after), the fade alone on COLOR0.
    'b74a2c6dab831477': _a_like('mount_opaque_colorNoise_emissive'),
    # 88: the same sets and one more transform, the noise directional's maps through transforms
    # 4 and 2, zeros on to TEXCOORD20 (the animation's offset).
    '376437caaab5b07d': lambda slot: ('object_anim_vs_main', [
        _env_list(' '.join(map(str, range(15))) + ' - - -', 'ActorRawNormalAt<11>', 12),
        'VertexNoiseDirectionalAt<4, 2>']),
    # 379: the blood cover, instanced as the sphere map's: six sets on uv1 from TEXCOORD7.
    'f9379ac5e54c3e1b': lambda slot: ('instanced_vs_main', ['VfxBloodCoverVertexUvs', normal_frame(slot)]),
    # 186: the lava rock: the actor sets, the colour raw at TEXCOORD14, pushed along the normal.
    '69b80f733d7efccc': lambda slot: ('object_anim_vs_main', [
        'ActorColorAtUvs<%s, 14>' % _actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs'), 'VertexNormalOffset']),
    # 81: the shader test's bare frame.
    '3409fb6094ee4b50': lambda slot: ('object_pose_vs_main', [_env_list(''), 'ObjectRestPose<NoVertexAnim>']),
}

_A_VS_SHADERS = ('vfx_actor_gbuffer_unique_waterfall', 'vfx_actor_gBufferWater_uber_lit_pbr_vertexAnim_skinEnabled',
                 'hero_gsoft_alphatest_colorNoise_emissive', 'hero_gsoft_colorNoise_emissive',
                 'hero_gsoft_colorNoise_emissive_vertAnim_noise_directional', 'vfx_actor_unique_bloodCover',
                 'procgen_lava_monster_opaque_pbr_rock', 'aaikman_shaderTest')


@vertex_translator(*_A_VS_SHADERS)
def _a_vs(slot):
    fn = _A_VS.get(slot['program'])
    return fn(slot) if fn else None


# ---- V5 round 4 (fork K) ----
# The sky (layer 2, drawn in the lit stage): its domes, textured cards and clouds under
# roots/sky/, each writing three targets (the colour less the sky's emission share, the
# velocity, the share).

#: Each pixel slot's first shader -> its graph under sky_ps_main.
_K_PS = {
    'sky': 'SkyAtmosphere',
    'sky_blizzcon2019': 'SkyGraded',
    'sky_bg': 'SkyBackground',
    'sky_bg_fogged': 'SkyBackgroundFogged',
    'IGC_sla_sky_bg': 'SkyCinematicBackground',
    'lighting_lookdev_SkyShader_test_01': 'SkyLookdev',
    'sky_transparent': 'SkyTransparent',
    'cloud_2d_dynamic_horizon': 'SkyCloudHorizon',
    'cloud_2d_dynamic_nofade': 'SkyCloudsOvercast',
    'cloud_2d_blizzcon2019': 'SkyCloudsGraded',
}
#: The glowing ones, under sky_glow_ps_main.
_K_GLOW_PS = {
    'sky_transparent_glow': 'SkyTransparentGlow',
    'IGC_moon_sky_transparent_glow': 'SkyMoon',
}


@forward_translator(*_K_PS, *_K_GLOW_PS)
def _k_ps(slot):
    shader = slot['retail'][0]['shader']
    if shader in _K_GLOW_PS:
        return 'sky_glow_ps_main', [_K_GLOW_PS[shader]]
    return 'sky_ps_main', [_K_PS[shader]]


#: Each vs_forward program of the sky -> its placing and graph; the shaders' other slots decline.
_K_VS = {
    '38fe732d73f0587d': ['SkyPlaceRaw', 'SkyCloudWindUvs'],          # 92: the clouds
    '72b85b631d541e4f': ['SkyPlaceRaw', _env_list('')],              # 198: the domes
    'a7dc8bf1d49037f8': ['SkyPlaceRaw', 'SkyMoonUvs'],               # 266: the moon
    'b58524d06c41aa76': ['SkyPlaceRaised', _env_list('u0 -')],      # 286: the horizon's clouds
    'e5632c2f5eea02bb': ['SkyPlaceRaw', _env_list('0 -')],          # 355: the textured cards
    'ea4ac43c6bc1359f': ['SkyPlaceScaled', _env_list('')],          # 359: sky_bg
    'f5a165cfea7a452e': ['SkyPlaceScaled', _env_list('')],          # 374: sky_bg_fogged
}


@vertex_translator(*_K_PS, *_K_GLOW_PS)
def _k_vs(slot):
    spec = _K_VS.get(slot['program'])
    return ('sky_vs_main', list(spec)) if spec else None


# ---- V5 round 4 (fork W3) ----
# The water and soft surfaces forks W and W2 left: each pixel slot's first shader below, and
# the vertex programs of _W3_VS, which fork W's translator declines.

def _w3_view(graph, samplers, blend='BlendGraphAlpha', extra=()):
    """A graph building its normal in view space, under fork W's water_blend root."""
    return lambda slot: ('water_blend_ps_main', [graph, alpha_test(slot), 'Decal' + facing(slot), blend],
                         ['D4_S_' + s for s in samplers.split()] + list(extra))


def _w3_soft(graph, samplers, blend='BlendSoftEdge'):
    """A graph with its normal in the tangent frame, under the G-buffer blend root."""
    return lambda slot: ('gbuffer_blend_ps_main', [graph, alpha_test(slot), 'Decal' + facing(slot), blend],
                         ['D4_S_' + s for s in samplers.split()])


#: Each pixel slot's first shader -> its translator.
_W3_PS = {
    # The exposure through s1, the blue noise through s2; the heroes' druid ramp through s3.
    'prop_def_gsoft_glass_wigglyHighlight': _w3_view('EnvSoftGlassWiggly<SoftGlassPropLayout, SoftGlassFormNone>',
                                                     'exposureSampler=s1 point=s2'),
    'hero_opaque_gsoft_glass_wigglyHighlight': _w3_view('EnvSoftGlassWiggly<SoftGlassHeroLayout, SoftGlassFormDruid>',
                                                        'exposureSampler=s1 point=s2 dissolveSampler=s3'),
    # The blue noise through s1, the refraction copy through s2, the depth through s3.
    'scene_def_gsoft_ice_parallax_B': _w3_view('WaterIceLayered', 'point=s1 pass3=s2 pass4=s3', 'BlendWhole'),
    # The page table through s1, the blue noise through s2, the depth through s3, the caches through s4.
    'scene_def_gsoft_parallax_ice': _w3_view('WaterIceParallax', 'pageSampler=s1 point=s2 pass4=s3 cacheSampler=s4',
                                             'BlendWhole'),
    # The page table through s1, the refraction copy through s2, the depth through s3, the caches through s4.
    'scene_def_gsoft_parallax_ice_soulstone': _w3_view('WaterIceSoulstone',
                                                       'pageSampler=s1 pass3=s2 pass4=s3 cacheSampler=s4', 'BlendWhole'),
    # The damage ramp through s0, the maps through s1, the exposure through s2, the noise through
    # s3, the depth through s4, the gradient through s5.
    'vfx_actor_unique_ancient_gsoft': _w3_view('VfxActorAncientSoft', 'rampSampler=s0 material=s1 exposureSampler=s2 '
                                               'vfxNoiseSampler=s3 pass4=s4 gradientSampler=s5'),
    # The blue noise through s0, the refraction copy through s1, the maps through s2, the depth through s3.
    'IGC_water': _w3_view('WaterIgcDistorted', 'point=s0 pass3=s1 material=s2 pass4=s3', 'BlendWhole'),
    # The maps through s0, the exposure through s1, the blue noise through s2; the emissive
    # colour's transform at CBMatTex 20.
    'treasure_goblin_socketable': _w3_view('GoblinSocketable', 'exposureSampler=s1 point=s2',
                                           extra=['D4_MATTEX_EMISSIVE=20']),
    # The maps through s0, the blue noise through s1, the refraction copy through s2, the
    # noises through s3, the depth through s4; the emissive colour's transform at CBMatTex 28.
    'procgen_water_golem': _w3_view('WaterGolem', 'point=s1 pass3=s2 uvNoiseSampler=s3 pass4=s4',
                                    extra=['D4_MATTEX_EMISSIVE=28']),
    # The maps through s0, the blue noise through s1, the depth through s2.
    'scene_def_gsoft_blendheight': _w3_soft('EnvSoftBlendHeight', 'point=s1 pass4=s2'),
    # The scene's soft basic (fork S1's graph) laid as water: no exposure.
    'scene_def_gwatr_basic': _w3_soft('EnvSoftWorldDyeHsv', 'point=s1 pass4=s2'),
    # The maps through s0, the blue noise through s1, the refraction copy and the ripples
    # through s2, the depth through s3.
    'scene_def_gwatr_worldUV': _w3_view('WaterWorldUv', 'point=s1 pass3=s2 pass4=s3', 'BlendSoftEdge'),
    # The maps through s0, the depth through s1.
    'scene_def_gsoft_parallax': _w3_soft('EnvSoftParallaxDepthColor', 'pass4=s1'),
    # The maps through s0, the refraction copy and the ripples through s1, the depth through s2.
    'scene_def_gwatr_rising': _w3_view('WaterRising', 'pass3=s1 pass4=s2'),
    # Layer 18's waterfall: fork A's layer-22 waterfall (`vfx_actor_gbuffer_unique_waterfall`) as it is.
    'vfx_actor_gwater_unique_waterfall': _a_vfx_soft_tested('VfxFormWaterfall',
                                                            _VFX_DITHERED_SAMPLERS + ['D4_S_pass4=s6']),
}


@forward_translator(*_W3_PS)
def _w3_ps(slot):
    return _W3_PS[slot['retail'][0]['shader']](slot)


_W3_WS_NOISE = 'VertexWsNoiseAt<WsNoiseObject, VertexWindNoise<WindNoiseRest, 1, 0, 2>>'

#: Each vs_forward program of _W3_VS -> its spec: the IGC blood's value noise
#: (graphs/vertex/water_noise.slang), on the instance stream or at rest.
_W3_VS = {
    # 109: the static water's, its instance's TEXCOORD16 on TEXCOORD7; the normal rows it reads
    # turn the noise alone, its normal takes view . world. No fade floor.
    '448a68ce060a1809': _w_spec('instanced_anim_fade_vs_main', _env_list('I16 0 1 2 [1] 3 [2] [3] -'), 'WorldViewFrame',
                                'VertexWsNoiseAt<WsNoiseInstance, VfxInstanceWindNoise<2, 1, 3>>', 'FadeUnfloored'),
    # 116: the glob's, the vertex colour in linear; 128: the static blood's.
    '464699e62eb9dc0e': _w_spec('object_pose_vs_main', _env_list('0 1 [0] 2 [1] [2]', 'RawLinearColor', 8),
                                'ObjectRestPose<%s>' % _W3_WS_NOISE),
    '4c4dd7c92fbd4554': _w_spec('object_pose_vs_main', _env_list('0 1 [0] 2 [1] [2]', first=8),
                                'ObjectRestPose<%s>' % _W3_WS_NOISE),
    # 327: the ancient's point and uvs raw, four pairs from TEXCOORD11, the alpha's fresnel after.
    'd3b00d89c03b628e': _w_spec('object_vs_main', 'VfxActorRawListUvs<VfxActorSkinnedSpace, WaterPositionUv01Raw, '
                                'WaterFresnelAlpha, 11, %d, %d, %d, %d>' % _v1_list_pairs('0 1 2 3')),
    # 62: the water golem's rise (graphs/vertex/water_golem.slang), its uninverted fresnel at 17.
    '26783e68880a954f': _w_spec('object_anim_vs_main', 'WaterGolemUvs<VertexGolemNoise, WaterFresnelUninverted>',
                                'VertexGolemNoise'),
    # 302: layer 18's waterfall, as fork A's layer-22 one (the wind masked by the vertex red).
    'c2ae0d44f9306305': lambda slot: _a_red_masked(
        VERTEX_TRANSLATORS['vfx_actor_gbuffer_uber_lit_pbr_vertexAnim_skinEnabled'](slot)),
}


def _w3_vs(earlier):
    """The vertex translator of _W3_VS's programs, the shader's earlier one for the rest."""
    return lambda slot: _W3_VS[slot['program']](slot) if slot['program'] in _W3_VS else earlier(slot)


for _w3_shader in ('IGC_actor_water_pbr_blood_static', 'IGC_actor_water_pbr_blood_glob_FBX',
                   'IGC_actor_gbuff_pbr_blood_static', 'vfx_actor_unique_ancient_gsoft', 'procgen_water_golem',
                   'vfx_actor_gwater_unique_waterfall'):
    VERTEX_TRANSLATORS[_w3_shader] = _w3_vs(VERTEX_TRANSLATORS[_w3_shader])


# ---- V5 round 4 (fork A2) ----
# The layer-22 actor and effect surfaces fork A left: the unique uber's membranes, the inferno
# and the zeal afterimage, the toxified monster, the lava rock's layered dissolve and the
# item's colour noise.

def _a2_membrane(slot):
    """The membranes: the G-buffer uber's sets (vfx_uv_defines), the depth's sampler last."""
    policies = vfx_actor_policies(slot)
    form = 'VfxMembraneSkinned' if policies[0] == 'VfxActorSkinned' else 'VfxMembraneRigid'
    return ('water_blend_ps_main', ['VfxActorSoftMembrane<%s, %s, %s, %s>' % (*policies, form), alpha_test(slot),
                                    'Decal' + facing(slot), 'BlendGraphAlpha'],
            vfx_uv_defines(slot) + _VFX_DITHERED_SAMPLERS + ['D4_S_pass4=s6'])


def _a2_item_color_noise(slot):
    """The item's colour noise: the unique wings' graph, sets and samplers (it reads no depth),
    laid over the G-buffer by the graph's own alpha (opacity map by albedo alpha)."""
    spec = _actor_item_unique_wings(slot)
    if spec is None:
        return None
    return ('actor_blend_ps_main', [spec[1][0], alpha_test(slot), 'Decal' + facing(slot), clip_volume(slot),
                                    'ActorBlendGraph'], spec[2])


def _a2_inferno(slot):
    """The inferno and the zeal afterimage: the simple hit flash's samplers, the depth's last."""
    return ('water_blend_ps_main', ['VfxUniqueInferno', alpha_test(slot), 'Decal' + facing(slot), 'BlendGraphAlpha'],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
             'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


#: Each pixel slot's first shader -> its translator.
_A2_PS = {
    'vfx_actor_unique_uber_lit_pbr_pbrTex_membrane': _a2_membrane,
    'vfx_actor_unique_uber_lit_pbr_pbrTex_skinEnabled_membrane': _a2_membrane,
    'vfx_actor_unique_inferno': _a2_inferno,
    'vfx_actor_unique_zeal_afterimage': _a2_inferno,
    # The character root, the graph's alpha softened by itself; the depth's sampler last.
    'toxified_monster_opaque_pbr': _a_actor('MonsterToxified', 'ActorBlendGraph'),
    # The distortion through s2 as the rock's, the depth through s3.
    'procgen_lava_monster_opaque_pbr_rock_layeredDissolve': lambda slot: _a_with(
        _a_actor('ProcgenLavaRockLayered', 'ActorBlendSoftFade')(slot), ['D4_S_uvNoiseSampler=s2']),
    'item_gosft_colorNoise_emissive': _a2_item_color_noise,
}


@forward_translator(*_A2_PS)
def _a2_ps(slot):
    return _A2_PS[slot['retail'][0]['shader']](slot)


def _a2_uber_uvs(space, root):
    """The G-buffer uber's sets and its alpha and emissive fresnel, @p space's vertex."""
    graph = lambda slot: 'VfxActorUvs<%s, VfxFresnelAlphaEmissive, %d>' % (space, _transform_count(slot))
    if root == 'instanced':
        return lambda slot: ('instanced_vs_main', [graph(slot), normal_frame(slot)])
    return lambda slot: ('object_vs_main', [graph(slot)])


#: Each vs_forward program of these shaders -> its spec; their other slots decline.
_A2_VS = {
    '71891bab30189f8f': _a2_uber_uvs('VfxActorInstance', 'instanced'),       # 196: the membrane
    '67dcfc21204143b6': _a2_uber_uvs('VfxActorInstance', 'instanced'),       # 183: with distortion
    'd37f32b8400da7e6': _a2_uber_uvs('VfxActorSkinnedSpace', 'object'),      # 326: skinned
    '13b1ae4ac922638d': _a2_uber_uvs('VfxActorSkinnedSpace', 'object'),      # 32: skinned, distortion
    # 249: the inferno's and the zeal's five pairs from TEXCOORD7, the fresnel at TEXCOORD10.
    '9b612a73e99918d1': lambda slot: ('object_vs_main', [
        'VfxActorIndexedUvs<VfxActorSkinnedSpace, VfxFresnelInversePower, 7, %d, 0>' % _transform_count(slot)]),
    # 356: the toxified monster: the actor sets, the colour raw at TEXCOORD15.
    'e7cbaf6530fea3dd': lambda slot: ('object_vs_main', [
        'ActorColorAtUvs<%s, 15>' % _actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs')]),
    # 195: the lava rock's layered dissolve: the dissolve's sets, the colour raw at TEXCOORD15.
    '70cbefe7920eb39f': lambda slot: ('object_vs_main', ['LavaRockLayeredUvs']),
}

_A2_VS_SHADERS = ('vfx_actor_unique_uber_lit_pbr_pbrTex_membrane',
                  'vfx_actor_unique_uber_lit_pbr_pbrTex_skinEnabled_membrane', 'vfx_actor_unique_inferno',
                  'vfx_actor_unique_zeal_afterimage', 'toxified_monster_opaque_pbr',
                  'procgen_lava_monster_opaque_pbr_rock_layeredDissolve')


@vertex_translator(*_A2_VS_SHADERS)
def _a2_vs(slot):
    fn = _A2_VS.get(slot['program'])
    return fn(slot) if fn else None


# ---- V5 round 5 (integrator) ----
# The programs round 3 left open (glass, eyes, Mephisto's, translucency, the declined folds) and the
# backdrop skies that share one vertex program.


# ---- V5 round 5 (fork K2) ----
# The backdrop skies (layer 2): one flat colour each under roots/sky/, on one vertex program
# that writes the position and last frame's clip alone.

#: Each backdrop's graph (graphs/sky/backdrop.slang), under sky_ps_main or the glowing root.
_K2_PS = {'IconMatteSkybox': ('sky_ps_main', 'SkyMatte'),
          'sky_goldenimage_color': ('sky_glow_ps_main', 'SkyGoldenImage')}


@forward_translator(*_K2_PS)
def _k2_ps(slot):
    entry, graph = _K2_PS[slot['retail'][0]['shader']]
    return entry, [graph]


#: The backdrops' vs_forward program (9); their other slots decline.
_K2_VS = {'04922656d5cfdf5f': ['SkyPlaceRaw', _env_list('')]}


@vertex_translator(*_K2_PS)
def _k2_vs(slot):
    spec = _K2_VS.get(slot['program'])
    return ('sky_vs_main', list(spec)) if spec else None


# ---- V5 round 5 (fork T1) ----
# The physically translucent env surfaces drawn forward on the opaque layer
# (graphs/vfx/actor_physical_translucent.slang): their G-buffer forms' surfaces lit with the light
# through them (nodes/vfx/actor_lighting_through.slang), the velocity beside.

#: Their samplers: the material's, the fog's far depth (the exposure's), the blue noise's, the
#: pass's (fog volumes, split sum, probes' cubes), the shadows' compare, the scene's depth.
_T1_THROUGH_SAMPLERS = ['material', 'exposureSampler', 'point', 'pass1', 'pass2', 'pass3', 'passShadow', 'pass4']

#: Per shader, its front and its samplers (the dissolve's edge gradient first).
_T1_THROUGH_FRONTS = {
    'scene_def_opaque_softBlendDithered_PhysicalTranslucency': ('VfxThroughScene', _T1_THROUGH_SAMPLERS),
    'prop_def_opaque_softBlendDithered_physicalTranslucency_dissolve':
        ('VfxThroughPropDissolve', ['gradientSampler'] + _T1_THROUGH_SAMPLERS),
}


@forward_translator(*_T1_THROUGH_FRONTS)
def _t1_through_ps(slot):
    front, samplers = _T1_THROUGH_FRONTS[slot['retail'][0]['shader']]
    graph = 'VfxActorPhysicalTranslucent<%s, %s>' % (front, _vfx_lit_surface_facing(slot))
    return ('vfx_forward_velocity_ps_main', [graph, alpha_test(slot)],
            ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(samplers)])


# The lit uber's flip-blend lit through (graphs/vfx/actor_blend_lit_flip.slang): its sets by
# permutation; the lit uber's samplers but the shape's, which the material's reads.
_T1_FLIP_BLEND = 'vfx_actor_blend_uber_lit_flipBlendVerticalScroll_translucent'
_T1_FLIP_BLEND_SETS = {
    3: dict(normal=0, noise1=1, noise2=2, mask=3, distortion=4, color=5, shape=6, colorMask=7, dissolve=8),
}
_T1_FLIP_BLEND_SAMPLERS = ['rampSampler', 'material', 'exposureSampler', 'pass1', 'pass2', 'vfxNoiseSampler', 'passShadow',
                           'pass4']


@forward_translator(_T1_FLIP_BLEND)
def _t1_flip_blend_ps(slot):
    sets = _T1_FLIP_BLEND_SETS.get(slot['retail'][0]['perm'])
    if sets is None:
        return None
    graph = ('VfxActorBlendLitThrough<VfxActorVertex, VfxShaperFlipBlend<VfxNoiseTwo>, VfxDistortionMapped, '
             'VfxFormAlphaTest, VfxPbrMaterial, VfxLitFacingNone>')
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            vfx_pairs(sets, slot) + ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(_T1_FLIP_BLEND_SAMPLERS)])


# The cinematics' paint (graphs/vfx/actor_paint.slang): no maps; the damage ramp's, the exposure's
# (and the fog's far depth), the pass's, the probes' cubes (pass 3) and the shadows' compare.
@forward_translator('IGC_vfx_actor_transparent_paint_vertexAnim_lit')
def _t1_paint_ps(slot):
    samplers = ['rampSampler', 'exposureSampler', 'pass1', 'pass2', 'pass3', 'passShadow']
    return ('vfx_forward_ps_main', ['VfxActorPaint', alpha_test(slot)],
            ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(samplers)])


# The monsters drawn forward (graphs/vfx/actor_monster_transparent.slang): the material's, the
# exposure's (and the fog's far depth), the pass's and the shadows' compare.
@forward_translator('monster_transparent')
def _t1_monster_ps(slot):
    samplers = ['material', 'exposureSampler', 'pass1', 'passShadow']
    return ('vfx_forward_ps_main', ['VfxMonsterTransparent<%s>' % _vfx_lit_surface_facing(slot), alpha_test(slot)],
            ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(samplers)])


# ---- V5 round 5 (fork M) ----
# Mephisto's bubbles (graphs/vfx/actor_mephisto_bubble.slang): the skinned lit uber's sets with the
# normal's, from TEXCOORD8 (the `_vat3_sbd` copies' a TEXCOORD later); the lit uber's samplers.
_MEPHISTO_BUBBLES = {
    'vfx_actor_unique_mephisto_bubble': ('VfxBubbleGlowUber', 0),
    'igc_blb_vfx_actor_unique_mephisto_bubble': ('VfxBubbleGlowCinematic', 0),
    'igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd': ('VfxBubbleGlowCinematic', 2),
}


@forward_translator(*_MEPHISTO_BUBBLES)
def _mephisto_bubble_ps(slot):
    glow, shift = _MEPHISTO_BUBBLES[slot['retail'][0]['shader']]
    sets = {name: k + shift for name, k in _with_normal(_VFX_BLEND_UV_SETS)[9].items()}
    return ('vfx_forward_ps_main', ['VfxActorMephistoBubble<%s>' % glow, alpha_test(slot)],
            vfx_pairs(sets, slot) + _VFX_BLEND_LIT_SAMPLERS)


# Mephisto's veins (the same file): their maps' sets among the bubble's, packed from TEXCOORD9.
_MEPHISTO_VEIN_SETS = dict(noise1=2, noise2=3, veinOverdrive=4, veinGlow=5, distortion=6, veinDetail=7, color=8, shape=9,
                           veinMask=10, shapeAlt=11, normal=12, veinPulse=13, veinNormal=14, mask=15, colorMask=16,
                           dissolve=17)

forward_translator('IGC_BLB_FX_vein_actor_unique_mephisto_bubble')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorMephistoVein', alpha_test(slot)],
    vfx_pairs(_MEPHISTO_VEIN_SETS, slot) + _VFX_BLEND_LIT_SAMPLERS))

# The UDIM veins (the same file): their maps' sets from TEXCOORD8, uv2 and the vertex fresnel in the
# last; texture 209 their height. `_vat` reads its colour through the gradient's sampler where the
# lit uber has the shape's; `_vat_static` has neither, nor the pulse map.
TEXTURE_ROLES[209] = 'tex209'
_MEPHISTO_UDIM_VEINS = {
    'IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat': (
        'VfxVeinColorGradient', 'VfxVeinPulsed',
        dict(normal=2, veinPulse=3, noise1=4, veinHeight=5, noise2=6, veinOverdrive=7, veinGlow=8, mask=9, distortion=10,
             veinDetail=11),
        [s.replace('vfxShapeSampler', 'gradientSampler') for s in _VFX_BLEND_LIT_SAMPLERS]),
    'IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat_static': (
        'VfxVeinColorMasked', 'VfxVeinSteady',
        dict(normal=0, noise1=1, veinHeight=2, noise2=3, veinOverdrive=4, veinGlow=5, mask=6, distortion=7, veinDetail=8,
             color=9, colorMask=10),
        ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(['rampSampler', 'material', 'exposureSampler', 'pass1', 'pass2',
                                                              'vfxNoiseSampler', 'passShadow', 'pass4'])]),
}


@forward_translator(*_MEPHISTO_UDIM_VEINS)
def _mephisto_udim_vein_ps(slot):
    color, pulse, sets, samplers = _MEPHISTO_UDIM_VEINS[slot['retail'][0]['shader']]
    return ('vfx_forward_ps_main', ['VfxActorMephistoUdimVein<%s, %s>' % (color, pulse), alpha_test(slot)],
            vfx_pairs(sets, slot) + samplers)


# ---- V5 round 5 (fork T2) ----
def _t2_lit_surface(slot, graph, root='vfx_forward_ps_main', extra=()):
    """A lit transparent surface's spec (_vfx_lit_surface_ps's samplers) for its whole @p graph."""
    frame = _VFX_LIT_SURFACE_SAMPLERS[:1] + (['point'] if 40 in slot['retail'][0]['textures'] else []) + \
        _VFX_LIT_SURFACE_SAMPLERS[1:]
    count = sum(1 for r in slot['measured']['resources'] if r[0] == 1)
    names = (['material'] if count > len(frame) + len(extra) else []) + frame + list(extra)
    return root, [graph, alpha_test(slot)], ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(names)]


# The golden ghost's hair (graphs/vfx/actor_golden_ghost_hair.slang): its pairs from TEXCOORD8 (uv1
# first, for the sway map); the dissolve's cylinder through the program's one map transform. The
# colour gradient's ramp sampler at s0, the material's s1, the exposure and the fog volumes' far
# depth s2, the frame's passes after them.
forward_translator('akarat_goldenGhost_hair')(lambda slot: (
    'vfx_forward_ps_main', ['VfxGoldenGhostHair', alpha_test(slot)],
    ['D4_VFX_PAIR_sway=0', 'D4_VFX_PAIR_dissolveAlt=2', 'D4_VFX_PAIR_noise1=3', 'D4_VFX_PAIR_color=4',
     'D4_VFX_PAIR_ao=5', 'D4_VFX_PAIR_normal=6', 'D4_VFX_PAIR_distortion=7', 'D4_VFX_PAIR_alphaNoise=8',
     'D4_VFX_PAIR_noise2=9', 'D4_VFX_PAIR_dissolve=11', 'D4_VFX_PAIR_roughness=12',
     'D4_MATTEX_GOLDEN_DISSOLVE=%d' % mattex_row(slot),
     'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4',
     'D4_S_pass3=s5', 'D4_S_passShadow=s6', 'D4_S_pass4=s7']))


# A body burning away (graphs/vfx/actor_fire_pseudo.slang), lit as skin and unfogged: its maps'
# pairs from TEXCOORD8, its noise's own sampler between the clouds' and the probes'.
forward_translator('death_damageType_firePseudo_hell')(lambda slot: (
    'vfx_forward_ps_main',
    ['VfxActorTransparentUnfogged<VfxLitFrontFirePseudo, %s, VfxLitWrapped>' % _vfx_lit_surface_facing(slot),
     alpha_test(slot)],
    ['D4_FWD_PAIR_metal=2', 'D4_FWD_PAIR_ao=3', 'D4_FWD_PAIR_albedo=4', 'D4_FWD_PAIR_normal=5',
     'D4_FWD_PAIR_emissive=6', 'D4_FWD_PAIR_noise=7', 'D4_FWD_PAIR_roughness=8', 'D4_FWD_PAIR_dissolve=9',
     'D4_S_material=s0', 'D4_S_point=s1', 'D4_S_pass1=s2', 'D4_S_pass2=s3', 'D4_S_vfxNoiseSampler=s4',
     'D4_S_pass3=s5', 'D4_S_passShadow=s6']))


# The cinematics' transparent actor (graphs/vfx/actor_transparent_profiled.slang): its normal, detail
# and distortion maps' pairs from TEXCOORD8, read through the probes' sampler; the scene's depth
# through pass4's, after the shadows'.
forward_translator('IGC_actor_transparent')(lambda slot: (
    'vfx_forward_ps_main',
    ['VfxActorTransparent<VfxLitFrontIgcActor, VfxLitFacingNone, VfxLitDimmedProfiled>', alpha_test(slot)],
    ['D4_FWD_PAIR_normal=2', 'D4_FWD_PAIR_detail=3', 'D4_FWD_PAIR_distortion=4',
     'D4_S_exposureSampler=s0', 'D4_S_point=s1', 'D4_S_pass1=s2', 'D4_S_pass2=s3', 'D4_S_pass3=s4',
     'D4_S_passShadow=s5', 'D4_S_pass4=s6']))


# The deprecated two-UV lit uber (graphs/vfx/actor_blend_lit_deprecated.slang): its shape masked by a
# second map on its own pair, its light dimmed and never discarded.
forward_translator('DEPRECATED_vfx_actor_transparent_vertexAnimation_twoSided_2UVs')(lambda slot: (
    'vfx_forward_ps_main',
    ['VfxActorBlendLitMaskMapped<VfxActorSkinned, VfxNoiseTwo, VfxDistortionMapped, VfxFormAlphaTest, '
     'VfxPbrConstant, VfxLitFacingNone, VfxBlendLitDeprecated>', alpha_test(slot)],
    vfx_pairs(dict(noise1=0, noise2=1, distortion=6, color=7, shape=9, shapeAlt=11, shapeMask=12, shapeMaskAlt=13,
                   normal=14, mask=15, colorMask=16, dissolve=17), slot) +
    ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4',
     'D4_S_vfxNoiseSampler=s5', 'D4_S_passShadow=s6', 'D4_S_pass4=s7']))


# ---- V5 round 5 (fork G) ----
# The cinematics' glass (graphs/vfx/actor_glass.slang) under roots/vfx/particle_ps.slang: an env
# surface lit by nodes/vfx/pixel_lighting_glass.slang, the probes' light refracted through it.

#: Per shader, its glass form.
_G_GLASS_FORMS = {
    'igc_glass': 'VfxGlassScene<true>',
    'igc_fluid_test': 'VfxGlassScene<false>',
    'igc_glass_actor': 'VfxGlassActor',
}

#: The glass's samplers: the maps', the fog's far depth (the exposure's), the blue noise's, the
#: pass's (the split sum, projected textures, fog volumes), the clouds', the probes' cubes, the
#: shadows' compare.
_G_GLASS_SAMPLERS = ['material', 'exposureSampler', 'point', 'pass1', 'pass2', 'pass3', 'passShadow']


@forward_translator(*_G_GLASS_FORMS)
def _g_glass_ps(slot):
    graph = 'VfxActorGlass<%s, %s>' % (_G_GLASS_FORMS[slot['retail'][0]['shader']], _vfx_lit_surface_facing(slot))
    return ('vfx_forward_ps_main', [graph, alpha_test(slot)],
            ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(_G_GLASS_SAMPLERS)])


# The stained glass: a lit transparent front of its own, under fork E's graph and samplers.
_VFX_LIT_SURFACE_FRONTS['IGC_def_Transparent_StainedGlass'] = _vfx_lit('VfxLitFrontStainedGlass',
                                                                       light='VfxLitOccludedUnlit')
forward_translator('IGC_def_Transparent_StainedGlass')(_vfx_lit_surface_ps)

# The refracting VAT actor (graphs/vfx/actor_vat_refract.slang): no maps, the frame's samplers.
forward_translator('IGC_actor_gBuffer_vertexAnim_VAT_refract')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorVatRefract<%s>' % _vfx_lit_surface_facing(slot), alpha_test(slot)],
    ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(_VFX_LIT_SURFACE_SAMPLERS)]))

# Its screen-mapped variant, lit at roughness 0: its map's sampler, then the frame's.
forward_translator('IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorVatRefractScreen<%s>' % _vfx_lit_surface_facing(slot), alpha_test(slot)],
    ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(['material'] + _VFX_LIT_SURFACE_SAMPLERS)]))


# ---- V5 round 5 (fork Y) ----
# The eyes (graphs/vfx/actor_eye.slang): fronts on VfxActorTransparent (the IGC eyelid's on its
# unfogged sibling, whose light takes its specular level), fork E's samplers. The dilating eye is
# fork Y2's, below.

#: Per shader: its graph ('%s' its facing) and root.
_Y_EYES = {
    'igc_pfv_3110_vani_eye': ('VfxActorTransparent<VfxLitFrontEyeVani, %s, VfxLitOccluded>',
                              'vfx_forward_velocity_ps_main'),
    'Hero_Eye_WetPool': ('VfxActorTransparent<VfxLitFrontWetPool, %s, VfxLitDimmedWet>', 'vfx_forward_ps_main'),
    'IGC_trans_pbr_world_position_opacity_eyelid_movement': (
        'VfxActorTransparentSpecularUnfogged<VfxLitFrontIgcEyelid, %s, VfxLitOccludedSpecular>', 'vfx_forward_ps_main'),
}


@forward_translator(*_Y_EYES)
def _y_eye_ps(slot):
    graph, root = _Y_EYES[slot['retail'][0]['shader']]
    return _t2_lit_surface(slot, graph % _vfx_lit_surface_facing(slot), root)


# ---- V5 round 5 (fork Y2) ----
# The IGC eye whose pupil breathes (graphs/vfx/actor_eye_dilation.slang): the eyelid's scalar layers
# on a graph whose light picks the deferred lights' shading model per pixel; fork E's samplers.
forward_translator('IGC_opaque_subsurface_pbr_eye_dilation')(lambda slot: _t2_lit_surface(
    slot, 'VfxActorTransparentModelUnfogged<VfxLitFrontIgcEyeDilation, %s, VfxLitModelsOccluded>'
    % _vfx_lit_surface_facing(slot)))


# ---- V6 (fork P: layer 4 and 23 particles and trails) ----
# The particles, trails and ropes that move the scene (roots/vfx/screen_vector_ps.slang over
# graphs/screen/particle_distortion.slang, particle_motion_blur.slang and trail.slang), and their
# vertex programs (roots/vfx/particle_unfogged_vs.slang and trail_vs.slang).

_SCREEN_DISTORTION = 'VfxScreenParticle<VfxScreenWarpTwoMaps, %s, VfxScreenEdgeSoft>'
_SCREEN_VELOCITY = 'VfxScreenParticle<VfxScreenWarpVelocity, VfxScreenCoverageBlurShape, %s>'
_SCREEN_SAMPLERS = ['D4_S_vfxShapeSampler=s0', 'D4_S_vfxNoiseSampler=s1', 'D4_S_pass4=s2']
#: Each screen particle's pixel graph by shader and permutation, its UV pairs in the order they are
#: packed from TEXCOORD7 (`+` a polar form's corner after them; the values follow), and its samplers.
_SCREEN_PARTICLE_PS = {
    ('vfx_particle_post_distortion', 0): (
        _SCREEN_DISTORTION % 'VfxScreenCoverageShape', 'distortion distortion2 shape', _SCREEN_SAMPLERS),
    ('vfx_particle_post_distortion', 1): (
        _SCREEN_DISTORTION % 'VfxScreenCoverageNoise', 'noise1 distortion noise2 distortion2 shape', _SCREEN_SAMPLERS),
    ('vfx_particle_post_distortion_fullScreen', 0): (
        'VfxScreenParticle<VfxScreenWarpTwoMaps, VfxScreenCoverageShape, VfxScreenEdgeNone>',
        'distortion distortion2 shape', _SCREEN_SAMPLERS),
    ('vfx_particle_post_distortion_polar', 0): (
        _SCREEN_DISTORTION % 'VfxScreenCoveragePolar<VfxScreenCoverageShape>',
        'noise1 distortion distortion2 shape +', _SCREEN_SAMPLERS),
    ('vfx_particle_post_distortion_polar', 1): (
        _SCREEN_DISTORTION % 'VfxScreenCoveragePolar<VfxScreenCoverageNoise>',
        'noise1 distortion noise2 distortion2 shape +', _SCREEN_SAMPLERS),
    ('IGC_vfx_particle_post_distortion', 1): (
        'VfxScreenParticle<VfxScreenWarpFlowed, VfxScreenCoverageNoise, VfxScreenEdgeSoft>',
        'flow noise1 distortion noise2 distortion2 mask shape',
        ['D4_S_material=s0', 'D4_S_vfxShapeSampler=s1', 'D4_S_vfxNoiseSampler=s2', 'D4_S_pass4=s3']),
    ('IGC_vfx_particle_SightlessEye_post_distortion', 1): (
        'VfxScreenParticleSightlessEye', 'distortion noise1 noise2 shape dissolve', _SCREEN_SAMPLERS),
    ('vfx_particle_post_motionBlur', 0): (
        'VfxScreenParticleMotion', 'shape', ['D4_S_vfxShapeSampler=s0', 'D4_S_pass4=s1']),
    ('vfx_particle_post_motionBlur_uvDist', 0): (
        _SCREEN_VELOCITY % 'VfxScreenEdgeSoft', 'distortion distortion2 shape', _SCREEN_SAMPLERS),
    ('vfx_particle_post_motionBlur_uvDist_twoSided', 0): (
        _SCREEN_VELOCITY % 'VfxScreenEdgeSoft', 'distortion distortion2 shape', _SCREEN_SAMPLERS),
    ('vfx_particle_post_motionBlur_uvDist_fullscreen', 0): (
        _SCREEN_VELOCITY % 'VfxScreenEdgeNone', 'distortion distortion2 shape', _SCREEN_SAMPLERS),
    ('vfx_particle_post_blur', 0): ('VfxScreenParticleAxisBlur', 'noise1 shape', ['D4_S_vfxNoiseSampler=s0']),
}


@forward_translator(*sorted({shader for shader, _ in _SCREEN_PARTICLE_PS}))
def _screen_particle_ps(slot):
    r = slot['retail'][0]
    form = _SCREEN_PARTICLE_PS.get((r['shader'], r['perm']))
    if form is None:
        return None
    graph, pairs, samplers = form
    names = pairs.rstrip(' +').split()
    values = 7 + (len(names) + 1) // 2 + (1 if '+' in pairs else 0)
    return ('screen_vector_ps_main', [graph, alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(names)] + ['D4_VFX_FRESNEL=%d' % (values + 1)] + samplers)


#: Each screen trail's pixel graph and its UV pairs from TEXCOORD8.
_SCREEN_TRAIL_PS = {
    'trail_blend_postD': ('VfxScreenTrailLegacy', 'distortion shape'),
    'vfx_ropeOrTrail_motionblur': ('VfxScreenTrailBlur', 'mask'),
    'vfx_ropeOrTrail_postDistortion': ('VfxScreenTrailDistortion', 'distortion distortionPM shape shapePM'),
}


@forward_translator(*_SCREEN_TRAIL_PS)
def _screen_trail_ps(slot):
    graph, pairs = _SCREEN_TRAIL_PS[slot['retail'][0]['shader']]
    return ('screen_vector_ps_main', [graph, alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(pairs.split())] +
            ['D4_S_vfxShapeSampler=s0', 'D4_S_vfxNoiseSampler=s1'])


def _screen_particle_vs(uvs: str):
    return lambda slot: ('vfx_particle_unfogged_vs_main', [uvs % _unlit_variant_sets(slot), 'VfxParticleUnlit'])


vertex_translator(
    'vfx_particle_post_distortion', 'vfx_particle_post_distortion_fullScreen', 'IGC_vfx_particle_post_distortion',
    'vfx_particle_post_motionBlur', 'vfx_particle_post_motionBlur_uvDist',
    'vfx_particle_post_motionBlur_uvDist_twoSided', 'vfx_particle_post_motionBlur_uvDist_fullscreen',
)(_screen_particle_vs('VfxParticleSetsUvsWith<%d, VfxParticleTailNoAux>'))
vertex_translator('vfx_particle_post_distortion_polar')(_screen_particle_vs('VfxParticleCornerUvs<%d, VfxParticleTailNoAux>'))
vertex_translator('vfx_particle_post_blur')(_screen_particle_vs('VfxParticleTangentUvs<%d>'))

#: A ring on the water (V9, roots/vfx/ripple_ps.slang over graphs/vfx/particle_ripple.slang).
vertex_translator('particle_water_sim')(_screen_particle_vs('VfxParticleCornerUvs<%d, VfxParticleTailNone>'))
forward_translator('particle_water_sim')(lambda slot: (
    'ripple_ps_main', ['VfxParticleRipple', alpha_test(slot)],
    ['D4_VFX_PAIR_distortion=0', 'D4_VFX_PAIR_shape=1', 'D4_VFX_PAIR_dissolve=2', 'D4_VFX_FRESNEL=11',
     'D4_S_vfxNoiseSampler=s0', 'D4_S_vfxShapeSampler=s1']))

vertex_translator('trail_blend_postD')(
    lambda slot: ('vfx_trail_vs_main', ['VfxActorRawPairs<VfxRopeRaw, 8, %d, %d, %d, %d>' % _v1_list_pairs('0 1')]))
vertex_translator('vfx_ropeOrTrail_motionblur')(
    lambda slot: ('vfx_trail_vs_main', ['VfxActorRawPairs<WindNoiseUv0Raw, 8, %d, %d, %d, %d>' % _v1_list_pairs('0')]))
# Transforms 0 and 1, each plain then per meter: VfxRopeUvs's codes 0 to 3.
vertex_translator('vfx_ropeOrTrail_postDistortion')(
    lambda slot: ('vfx_trail_vs_main', ['VfxRopeFadeUvs<4, %d, 0, 0>' % sum(c << (4 * c) for c in range(4))]))


# ---- V6 (fork A: layer 4 and 23 VFX actors and monsters) ----
# The model surfaces that move the scene (graphs/screen/actor_blur.slang, actor_distortion.slang,
# distortion_sphere.slang, apparition_blur.slang): per shader, its graph and its samplers'
# registers by the role the graph reads them in (material s0 where unsaid).
_A6_PS = {
    'vfx_actor_blur': ('ActorBlur', ''),
    'vfx_andariel_stormBlur': ('StormBlur', ''),
    'vfx_actor_post_motionBlur_uvDist': ('ActorDistortedBlur', 'material=s0 vfxNoiseSampler=s1 pass4=s2'),
    'vfx_actor_blend_uber_lit_pbr_postDist': ('ActorPostDistortion<true>', 'material=s0 vfxNoiseSampler=s1'),
    'vfx_actor_blend_unique_sorc_ice_armor': ('ActorPostDistortion<false>', 'material=s0 vfxNoiseSampler=s1'),
    'vfx_actor_distortion_singlePass_masked': ('ActorMaskedDistortion', 'material=s0 pass4=s1'),
    'IGC_vfx_Actor_SightlessEye_post_distortion': ('SightlessEyeDistortion', 'material=s0 vfxNoiseSampler=s1'),
    'vfx_actor_distortionSphere': ('DistortionSphere<VfxActorSkinned, DistortionSphereVertexFresnel>', ''),
    'vfx_actor_distortionSphere_hitflash': ('DistortionSphere<VfxActorSkinned, DistortionSphereVertexFresnel>', ''),
    'vfx_actor_distortionSphere_singlePass': ('DistortionSphere<VfxActorVertex, DistortionSphereMasked>', ''),
    'monster_opaque_apparitions': ('ApparitionBlur', ''),
    'monster_opaque_apparitions_addon': ('ApparitionBlur', ''),
}


@forward_translator(*_A6_PS)
def _a6_ps(slot):
    graph, samplers = _A6_PS[slot['retail'][0]['shader']]
    return 'screen_vector_ps_main', [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


#: Their vertex programs, on V3's roots and pairs (_v3f_pairs): the root form ('skin', 'rest',
#: 'inst'), the raw policy (over the form's space, %s), the TEXCOORD the pairs start at, the
#: pairs, and the colour on COLOR0 (None: the root's fade, or none).
_A6_DISTORTION_FRESNEL = 'VfxActorFresnelRaw<VfxNoRaw, %s, VfxFresnelPostDistortion, 8>'
_A6_VS = {
    'vfx_actor_blur': ('inst', 'VfxActorFresnelRaw<VfxNoRaw, %s, ActorFresnelPlain, 8>', 7, '0 1', None),
    'vfx_andariel_stormBlur': ('rest', 'VfxActorPositionRaw<%s>', 9, '0 1', None),
    'vfx_actor_post_motionBlur_uvDist': ('inst', 'VfxActorSpaceRaw<%s>', 8, '0 1 2', 'VfxVertexColor'),
    'vfx_actor_blend_uber_lit_pbr_postDist': ('inst', _A6_DISTORTION_FRESNEL, 7, '0 1', None),
    'vfx_actor_blend_unique_sorc_ice_armor': ('inst', _A6_DISTORTION_FRESNEL, 7, '0', None),
    'vfx_actor_distortion_singlePass_masked': ('inst', 'VfxActorSpaceRaw<%s>', 8, '0 1', None),
    'IGC_vfx_Actor_SightlessEye_post_distortion': ('skin', 'VfxNoRaw', 8, '0 1 2', None),
    'vfx_actor_distortionSphere': ('skin', _A6_DISTORTION_FRESNEL, 7, '', None),
    'vfx_actor_distortionSphere_hitflash': ('skin', _A6_DISTORTION_FRESNEL, 7, '', None),
    'vfx_actor_distortionSphere_singlePass': ('inst', 'VfxActorSpaceRaw<%s>', 8, '0', None),
    'monster_opaque_apparitions': ('skin', 'VfxPositionWindRaw', 7, '', None),
    'monster_opaque_apparitions_addon': ('skin', 'VfxPositionWindRaw', 7, '', None),
}


def _a6_vs(shader):
    kind, raw, first, pairs, colour = _A6_VS[shader]
    graph = _v3f_pairs(colour or 'VfxNoColor', raw.replace('%s', _V3F_SPACE[kind]), first, pairs)
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', [graph, 'NoVertexAnim']
    if kind == 'rest':
        return 'actor_blend_pose_vs_main', [graph, 'ObjectRestPose<NoVertexAnim>']
    return 'actor_blend_vs_main', [graph]


for _a6_shader in _A6_VS:
    vertex_translator(_a6_shader)(lambda slot, spec=_a6_vs(_a6_shader): spec)


# ---- V6 (fork L: layer 4 legacy actors) ----
# The old actors that distort the scene. Their vertex programs are fork V3's forms (_V3F_VS: a
# root form, the animation, the raw policy, the pairs), but the liquid a texture animates.
_V3F_VS.update({
    ('actor_distortionSphere_uber', 0): ('rest', None, 'VfxNoRaw', 8, '0 1', None),
    ('werewolf_stealth_cleankThisShaderUp', 0): ('skin', None, 'VfxNoRaw', 8, '0 1', None),
    ('distortionSphere_lit', 0): ('rest', None, 'VfxNoRaw', 7, '', None),
    ('particle_actor_shockWave', 0): ('rest', None, 'VfxNoRaw', 7, '', None),
    ('particle_actor_shockWave_am2x_doubleSided', 0): ('rest', None, 'VfxNoRaw', 7, '0 1', None),
    ('actor_postDistortion_color', 0): ('rest', None, 'VfxActorSpaceRaw<%s>', 8, '0 1 2 3', None),
    ('actor_simpleMaskedDistortion', 0): ('rest', None, 'VfxNoRaw', 8, '0 1 2 3', None),
    ('actor_postDist_liquidReflection', 0):
        ('rest', 'VertexLiquidPush<2, 1, 6>', 'VfxNoRaw', 8, '0 1 2 [1] [2] 3 4 5 6 [6]', None),
    ('actor_postDist_liquidReflection_B', 0):
        ('rest', 'VertexLiquidPush<2, 1, 4>', 'VfxNoRaw', 8, '0 1 2 [1] [2] 3 4 5 [4]', None),
})
vertex_translator('actor_distortionSphere_uber', 'werewolf_stealth_cleankThisShaderUp', 'distortionSphere_lit',
                  'particle_actor_shockWave', 'particle_actor_shockWave_am2x_doubleSided', 'actor_postDistortion_color',
                  'actor_simpleMaskedDistortion', 'actor_postDist_liquidReflection',
                  'actor_postDist_liquidReflection_B')(_v3f_vs)
vertex_translator('actor_postDist_liquidReflection_vertAnim')(
    lambda slot: ('actor_blend_pose_vs_main', [_v3f_pairs('VfxNoColor', 'VfxNoRaw', 7, ''), 'SimulationPoseHeld']))

#: Per shader: its graph (graphs/screen/legacy_sphere.slang, legacy_masked.slang,
#: liquid_reflection.slang) and its samplers' registers, by the role the graph reads them in.
_LEGACY_SCREEN_PS = {
    'actor_distortionSphere_uber': ('VfxLegacySphereUber', 'material=s0 vfxNoiseSampler=s1 pass4=s2'),
    'werewolf_stealth_cleankThisShaderUp': ('VfxLegacySphereUber', 'material=s0 vfxNoiseSampler=s1 pass4=s2'),
    'distortionSphere_lit': ('VfxLegacySphereLit', 'material=s0'),
    'particle_actor_shockWave': ('VfxLegacyShockWave', 'material=s0'),
    'particle_actor_shockWave_am2x_doubleSided': ('VfxLegacyShockWaveMasked', 'material=s0 vfxNoiseSampler=s1'),
    'actor_postDistortion_color': ('VfxLegacyPostDistortion', 'material=s0 vfxNoiseSampler=s1 pass4=s2'),
    'actor_simpleMaskedDistortion': ('VfxLegacySimpleMasked', 'material=s0 pass4=s1'),
    'actor_postDist_liquidReflection':
        ('VfxLiquidReflection<VfxLiquidMapped>', 'material=s0 vfxShapeSampler=s1 vfxNoiseSampler=s2 pass4=s3'),
    'actor_postDist_liquidReflection_B':
        ('VfxLiquidReflection<VfxLiquidNoise>', 'material=s0 vfxShapeSampler=s1 vfxNoiseSampler=s2 pass4=s3'),
    'actor_postDist_liquidReflection_vertAnim': ('VfxLiquidReflectionBare', ''),
}


@forward_translator(*_LEGACY_SCREEN_PS)
def _legacy_screen_ps(slot):
    graph, samplers = _LEGACY_SCREEN_PS[slot['retail'][0]['shader']]
    return 'screen_vector_ps_main', [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


# ---- Later passes (fork G: ghosts and hair) ----
# The colour passes of the ghosts, the soft fringe over a hero's opaque hair, Akarat's golden
# ghost and the keyhole: pass 1 of each shader, its pass 0 laying the depth (or the opaque hair).

#: Their vertex programs, on fork V3's forms (_V3F_VS): by shader and permutation, the root
#: form, the animation, the raw policy, the TEXCOORD the pairs start at and the pairs. The
#: ghosts keep pass 0's drift (_V3F_GHOST) over more UV sets.
_LPG_VS = {
    ('monster_ghost2', 0): ('skin', _V3F_GHOST % (4, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4 5'),
    ('monster_ghost2', 3): ('skin', _V3F_GHOST % (5, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4 5 6'),
    ('monster_ghost2', 6): ('skin', _V3F_GHOST % (5, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4 5 6'),
    ('monster_ghost', 0): ('skin', _V3F_GHOST % (3, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3'),
    ('mount_ghost', 6): ('skin', _V3F_GHOST % (2, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1 2'),
    ('mount_ghost_armor', 0): ('skin', _V3F_GHOST % (4, 'true'), 'VfxActorPositionRaw<%s>', 9, '0 1 2 3 4 5'),
    ('item_ghost', 0): ('skin', _V3F_GHOST % (1, 'false'), 'VfxActorPositionRaw<%s>', 9, '0 1'),
    ('monster_ghost_hollowSwipe', 0):
        ('skin', _V3F_GHOST % (8, 'false'), 'VfxSkinnedPositionUvsRaw', 10, '0 1 2 3 4 5 6 7 8 9 10 11'),
    ('scene_fwd_emis_ghost', 0):
        ('instFrame', 'VfxGhostDrift<VfxGhostInstanceFrame, 1, false>', 'VfxInstancePositionValuesRaw', 9, '0 1'),
    ('global_keyhole', 0): ('skin', None, 'VfxActorPositionRaw<%s>', 8, '0'),
    ('akarat_goldenGhost', 0): ('skin', None, 'VfxSkinnedPositionUvsRaw', 9, '[0] 1 2 3 4 5 6 0'),
    ('hero_hair_high', 0):
        ('skin', None, 'VfxActorNormalAtRaw<VfxSkinnedPositionUvsRaw, 10>', 11, '0 1 2 3 4 5 6 7'),
    ('hero_armorHair_store_high', 0):
        ('skin', None, 'VfxActorNormalAtRaw<VfxSkinnedPositionUvsRaw, 10>', 11, '0 1 2 3 4 5 6 7 8 9'),
}


@vertex_translator(*sorted({'%s/pass1' % s for s, _ in _LPG_VS}))
def _lpg_vs(slot):
    kind, anim, raw, first, pairs = next(
        _LPG_VS[(r['shader'], r['perm'])] for r in slot['retail'] if (r['shader'], r['perm']) in _LPG_VS)
    graph = _v3f_pairs('VfxNoColor', raw.replace('%s', _V3F_SPACE[kind]), first, pairs)
    if kind == 'instFrame':
        return 'actor_blend_instanced_frame_vs_main', [graph, normal_frame(slot), anim]
    return ('actor_blend_anim_vs_main', [graph, anim]) if anim else ('actor_blend_vs_main', [graph])


#: The ghosts' colours (graphs/actor/monster/ghost_color.slang), fronts over VfxActorTransparent
#: on ActorGhostLight: by shader and permutation, the front, its UV sets and the emissive colour
#: map's CBMatTex row.
_LPG_GHOSTS = {
    ('monster_ghost2', 0): ('ActorGhostRamped<ActorGhostNoiseOff>',
                            dict(mask=2, emissive=3, normal=4, emissiveColor=5, dissolve=7), 12),
    ('monster_ghost2', 3): ('ActorGhostRamped<ActorGhostNoiseMapped>',
                            dict(mask=2, noise1=3, emissive=4, normal=5, emissiveColor=6, dissolve=8), 16),
    ('monster_ghost2', 6): ('ActorGhostRamped<ActorGhostNoisePolar>',
                            dict(mask=2, emissive=4, normal=5, emissiveColor=6, dissolve=8), 16),
    ('monster_ghost', 0): ('ActorGhostFaded', dict(emissive=2, normal=3, emissiveColor=4), 8),
    ('mount_ghost', 6): ('ActorGhostMount', dict(normal=3), 0),
    ('mount_ghost_armor', 0): ('ActorGhostArmorColor',
                               dict(innerNormal=2, color=3, distortion=4, normal=5, mask=7), 0),
    ('item_ghost', 0): ('ActorGhostItem', dict(normal=2), 0),
    ('scene_fwd_emis_ghost', 0): ('ActorGhostScene', dict(normal=2), 0),
    ('monster_ghost_hollowSwipe', 0): ('ActorGhostHollow',
                                       dict(normal=6, mask=7, emissive=8, distortion=9, emissiveColor=11, dissolve=15), 28),
}

#: The hollow layer's CBMatTex rows, as _actor_hollow_swipe's.
_LPG_HOLLOW_ROWS = ['D4_MATTEX_HOLLOW_%s=%d' % kv for kv in
                    dict(NORMAL=0, ROUGHNESS=4, EMISSIVE=24, ALBEDO=36, LAYER=40).items()]

#: The light and the samplers; the item's and the scene's ghosts reflect the probes too.
_LPG_GHOST_LIGHT = ('ActorGhostLight',
                    'material=s0 exposureSampler=s1 pass1=s2 dissolveSampler=s3 passShadow=s4 pass4=s5')
_LPG_GHOST_LIGHTS = dict.fromkeys(
    ('item_ghost', 'scene_fwd_emis_ghost'),
    ('VfxLitDimmedRoughGlowing',
     'material=s0 exposureSampler=s1 point=s2 pass1=s3 pass2=s4 pass3=s5 passShadow=s6 pass4=s7'))
_LPG_GHOST_LIGHTS['monster_ghost_hollowSwipe'] = (
    'VfxLitDimmedDielectric',
    'material=s0 exposureSampler=s1 pass1=s2 pass2=s3 pass3=s4 passShadow=s5 pass4=s6')


@forward_translator(*sorted({'%s/pass1' % s for s, _ in _LPG_GHOSTS}))
def _lpg_ghost_ps(slot):
    r = slot['retail'][0]
    ghost = _LPG_GHOSTS.get((r['shader'], r['perm']))
    if ghost is None:
        return None
    front, sets, emissive = ghost
    light, samplers = _LPG_GHOST_LIGHTS.get(r['shader'], _LPG_GHOST_LIGHT)
    return ('vfx_forward_ps_main',
            ['VfxActorTransparent<%s, VfxLitFacingTwoSided, %s>' % (front, light), alpha_test(slot)],
            ['D4_VFX_PAIR_%s=%d' % kv for kv in sets.items()] +
            ['D4_MATTEX_EMISSIVE=%d' % emissive, 'D4_MATTEX_GHOST_NOISE=4'] + _LPG_HOLLOW_ROWS +
            ['D4_S_' + s for s in samplers.split()])


#: The soft fringes (graphs/actor/hair/fringe.slang), by pass; the druid's dissolve maps have a
#: sampler before the cubes'.
_LPG_FRINGES = {'hero_hair_high/pass1': 'HairFringeHigh', 'hero_armorHair_store_high/pass1': 'HairFringeArmor'}


@forward_translator(*_LPG_FRINGES)
def _lpg_fringe_ps(slot):
    druid = reads(slot, 'cb3', 62)
    samplers = ('material=s0 exposureSampler=s1 pass1=s2 pass2=s3 ' +
                ('dissolveSampler=s4 pass3=s5 passShadow=s6' if druid else 'pass3=s4 passShadow=s5'))
    return ('vfx_forward_ps_main',
            ['HairFringe<%s, %s, %s>' % (_LPG_FRINGES[params_key(slot)],
                                         'HairDissolveDruid' if druid else 'HeroDissolveOff', clip_volume(slot)),
             alpha_test(slot)],
            ['D4_S_' + s for s in samplers.split()])


#: The keyhole's clouded surface (graphs/vfx/actor_keyhole.slang).
forward_translator('global_keyhole/pass1')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorTransparent<VfxLitFrontKeyhole, VfxLitFacingTwoSided, VfxLitSimpleUnshadowed>',
                            alpha_test(slot)], ['D4_S_material=s0', 'D4_S_exposureSampler=s1', 'D4_S_pass1=s2']))


#: Akarat's golden ghost (graphs/vfx/actor_golden_ghost_color.slang), its samplers its hair's.
_LPG_GOLDEN = dict(emissive=0, dissolveAlt=2, color=3, ao=4, sparkle2=5, sparkle1=6, normal=7, distortion=8, dissolve=9)

forward_translator('akarat_goldenGhost/pass1')(lambda slot: (
    'vfx_forward_ps_main', ['VfxGoldenGhostColor', alpha_test(slot)],
    ['D4_VFX_PAIR_%s=%d' % kv for kv in _LPG_GOLDEN.items()] +
    ['D4_MATTEX_GOLDEN_DISSOLVE=%d' % mattex_row(slot),
     'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass1=s3', 'D4_S_pass2=s4',
     'D4_S_pass3=s5', 'D4_S_passShadow=s6', 'D4_S_pass4=s7']))


# ---- Later passes (fork U: uber, spectral and unique effects) ----
# The colour passes these shaders draw over their first pass (its distortion or its depth).

#: The lit uber's, as _VFX_BLEND_LIT_FORMS: `_pbrTex` with no face to turn the normal by.
_U_BLEND_LIT = {
    'vfx_actor_blend_uber_lit_pbr_postDist/pass1': (None, 'VfxFormAlphaTest', 'VfxPbrMapped', 'VfxLitFacingNone',
                                                    'VfxBlendLitUnmovedNormal'),
}


@forward_translator(*_U_BLEND_LIT)
def _u_blend_lit_ps(slot):
    return _vfx_blend_lit_graph(slot, _U_BLEND_LIT[params_key(slot)])


#: The pairs of the lit uber's later vertex programs (instanced), by pass and permutation.
_U_BLEND_VS = {
    ('vfx_actor_blend_uber_lit_pbr_postDist/pass1', 0): '0 1 2 3 4 5 6 7 [6] 8',
    ('vfx_actor_blend_uber_lit_pbr_postDist/pass1', 2): '0 1 2 3 4 5 6 7 8 [7] 9',
    ('vfx_actor_blend_uber_lit_pbr_postDist/pass1', 3): '0 1 2 3 4 5 6 7 8 9 [8] 10',
    ('vfx_actor_blend_unique_sorc_ice_armor/pass1', 0): '0 1 2 3 4 5 6 [5] 7',
    ('vfx_actor_blend_unique_sorc_ice_armor/pass1', 1): '0 1 2 3 4 5 6 7 [6] 8',
    ('vfx_actor_blend_unique_sorc_ice_armor/pass1', 2): '0 1 2 3 4 5 6 7 [6] 8',
}


@vertex_translator('vfx_actor_blend_uber_lit_pbr_postDist/pass1', 'vfx_actor_blend_unique_sorc_ice_armor/pass1')
def _u_blend_vs(slot):
    r = slot['retail'][0]
    return 'actor_blend_instanced_vs_main', [_v1_graph('VfxActorInstance', 'VfxFresnelAlphaEmissive',
                                                       _U_BLEND_VS[pass_name(r), r['perm']]), 'NoVertexAnim']


#: The spiritborn ruler's colour (graphs/vfx/actor_spectral_color.slang): the shape's, second
#: alpha's and damage ramp's sampler s0, the blue noise's s3, the colour gradient's s4. Its vertex
#: half is pass 0's (_L4_RULER_VS) over a set less, so the wind's transforms are each one lower.
_U_RULER = ('sprint_cat_spectral/pass1', 'vfx_actor_unique_spiritborn_ruler/pass1')
_U_RULER_WIND = 'VertexWindNoise<WindNoiseSkinned, 4, 3, 9>'

forward_translator(*_U_RULER)(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorSpectralColor', alpha_test(slot)],
    ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_point=s3',
     'D4_S_gradientSampler=s4', 'D4_S_vfxNoiseSampler=s5', 'D4_S_pass4=s6']))
vertex_translator(*_U_RULER)(lambda slot: ('actor_blend_anim_vs_main', [
    _l4_pairs('VfxVertexColor', 'VfxActorFresnelRaw<VfxSkinnedPositionUvsRaw, VfxActorMovedSpace<VfxActorSkinnedSpace, %s>, '
              'VfxFresnelSquareRoot, 23>' % _U_RULER_WIND, 11,
              '0 [0] 1 2 [1] 3 4 [3] [4] 5 6 7 [5] [7] 8 9 [8] [9] 10 [10] 11 [11] 12 13'), _U_RULER_WIND]))


#: The skinned colour passes' vertex halves (graphs/vertex/vfx/actor_color_pass.slang), as fork
#: V3's _V3F_VS: by pass and permutation, the raw policy, the TEXCOORD the pairs start at, the
#: pairs, the colour on COLOR0 (None: the root's fade), and the motion of those that have one.
_U_SPIRIT_RAW = ('VfxActorFresnelRaw<VfxActorNormalAtRaw<VfxActorPositionUv0Raw<VfxActorSkinnedSpace>, 10>, '
                 'VfxActorSkinnedSpace, VfxFresnelSpiritRealm, %d>')
_U_PET_RULER_RAW = 'VfxActorHeightFresnelRaw<VfxSkinnedPositionUvsRaw, VfxActorSkinnedSpace, %d>'
_U_SKINNED_VS = {
    ('X1_SpiritRealm/pass1', 0): (_U_SPIRIT_RAW % 13, 11, '0 1 2', None),
    ('X1_SpiritRealm_Tainted/pass1', 0): (_U_SPIRIT_RAW % 14, 11, '0 1 2 3 4', 'VfxVertexColor'),
    ('pet_spiritborn_ruler_dissolve/pass1', 0): (_U_PET_RULER_RAW % 14, 10, '0 1 [0] 2 3 [2] 4 5', 'VfxVertexColor'),
    ('pet_spiritborn_ruler_dissolve/pass1', 3): (_U_PET_RULER_RAW % 16, 11, '0 1 [0] 2 3 [2] 4 5 6', 'VfxVertexColor'),
    ('goatman_corrupted/pass1', 0): ('VfxNoRaw', 7, '', None),
    ('vfx_actor_unique_zeal_afterimage/pass2', 0): (
        'VfxActorInnerGlowRaw<VfxActorSkinnedSpace>', 8, '', 'VfxVertexColor', 'VfxVertexOffset'),
    ('npc_mirage/pass2', 0): ('VfxMirageRaw<VfxActorSkinnedSpace>', 9, '0', None, 'VfxMirageNoise<2>'),
    ('werewolf_stealth_cleankThisShaderUp/pass1', 0): (
        'VfxActorFresnelRaw<VfxActorSpaceRaw<VfxActorSkinnedSpace>, VfxActorSkinnedSpace, ActorFresnelPlain, 11>', 8,
        '0 1 2 3 4 5', 'VfxVertexColor'),
}


@vertex_translator(*sorted({name for name, _ in _U_SKINNED_VS}))
def _u_skinned_vs(slot):
    r = slot['retail'][0]
    raw, first, pairs, colour, *motion = _U_SKINNED_VS[pass_name(r), r['perm']]
    return ('actor_blend_anim_vs_main' if motion else 'actor_blend_vs_main',
            [_v3f_pairs(colour or 'VfxNoColor', raw, first, pairs), *motion])


#: The masked shock wave's colour poses its vertex as its distortion does (_V3F_VS).
vertex_translator('particle_actor_shockWave_am2x_doubleSided/pass1')(lambda slot: (
    'actor_blend_pose_vs_main', [_v3f_pairs('VfxNoColor', 'VfxNoRaw', 7, '0 1'), 'ObjectRestPose<NoVertexAnim>']))

#: The short colours (graphs/vfx/actor_unlit_pass.slang, graphs/actor/npc/mirage.slang, and lit
#: graphs/vfx/actor_shock_wave_lit.slang), each with its samplers.
_U_UNLIT = {
    'goatman_corrupted/pass1': ('VfxHitFlashOverlay', ''),
    'particle_actor_shockWave/pass1': ('VfxShockWaveMirror', 'material=s0 exposureSampler=s1'),
    'vfx_actor_unique_zeal_afterimage/pass2': ('VfxZealInnerGlow', 'rampSampler=s0 exposureSampler=s1 point=s2'),
    'npc_mirage/pass2': ('ActorMirageColor', 'material=s0 exposureSampler=s1'),
    'particle_actor_shockWave_am2x_doubleSided/pass1': (
        'VfxShockWaveLit', 'material=s0 pass1=s1 pass2=s2 vfxNoiseSampler=s3 passShadow=s4 pass4=s5'),
}


@forward_translator(*_U_UNLIT)
def _u_unlit_ps(slot):
    graph, samplers = _U_UNLIT[params_key(slot)]
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


#: The spirit realm's colour (graphs/vfx/actor_spirit_realm.slang): the dissolve map's sampler s2.
_U_SPIRIT_REALM = {'X1_SpiritRealm/pass1': 'VfxSpiritRealm', 'X1_SpiritRealm_Tainted/pass1': 'VfxSpiritRealmTainted'}


@forward_translator(*_U_SPIRIT_REALM)
def _u_spirit_realm_ps(slot):
    return ('vfx_forward_ps_main', [_U_SPIRIT_REALM[params_key(slot)], alpha_test(slot)],
            ['D4_S_material=s0', 'D4_S_exposureSampler=s1', 'D4_S_vfxNoiseSampler=s2', 'D4_S_pass4=s3'])


#: The ruler pet's ethereal pass (graphs/vfx/actor_pet_ruler.slang), by permutation: its
#: distortion, the TEXCOORD its pairs start at, and its dissolve's CBMatTex row.
_U_PET_RULER = {0: ('VfxDistortionOff', 10, 20), 3: ('VfxDistortionMapped', 11, 24)}


@forward_translator('pet_spiritborn_ruler_dissolve/pass1')
def _u_pet_ruler_ps(slot):
    distortion, first, dissolve = _U_PET_RULER[slot['retail'][0]['perm']]
    return ('vfx_forward_ps_main', ['VfxPetRuler<%s, %d>' % (distortion, first), alpha_test(slot)],
            vfx_pairs(dict(distortion=13), slot) +
            ['D4_MATTEX_RULER_NOISE=12', 'D4_MATTEX_RULER_DISSOLVE=%d' % dissolve,
             'D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_gradientSampler=s3',
             'D4_S_vfxNoiseSampler=s4', 'D4_S_pass4=s5'])


#: The sorceress's ice armor (graphs/vfx/actor_ice_armor.slang), by permutation: its noise and
#: distortion, and its UV pairs in their order.
_U_ICE_ARMOR = {
    0: ('VfxNoiseOne, VfxDistortionOff', 'normal noise1 mask mask2 color shape colorMask shapeAlt dissolve'),
    1: ('VfxNoiseTwo, VfxDistortionOff', 'normal noise1 noise2 mask mask2 color shape colorMask shapeAlt dissolve'),
    2: ('VfxNoiseOne, VfxDistortionMapped',
        'normal noise1 mask mask2 distortion color shape colorMask shapeAlt dissolve'),
}


@forward_translator('vfx_actor_blend_unique_sorc_ice_armor/pass1')
def _u_ice_armor_ps(slot):
    policies, sets = _U_ICE_ARMOR[slot['retail'][0]['perm']]
    return ('vfx_forward_ps_main', ['VfxIceArmor<%s>' % policies, alpha_test(slot)],
            vfx_pairs({name: k for k, name in enumerate(sets.split())}, slot) + _VFX_BLEND_LIT_SAMPLERS)


#: The stealthed werewolf's colour (graphs/vfx/actor_werewolf_stealth.slang).
forward_translator('werewolf_stealth_cleankThisShaderUp/pass1')(lambda slot: (
    'vfx_forward_ps_main', ['VfxWerewolfStealth', alpha_test(slot)], _VFX_BLEND_LIT_SAMPLERS))


# ---- Later passes (fork S: spheres, lit surfaces, G-buffer and pre-pass) ----

#: The lit forms' samplers where a ramp has the first.
_LPS_RAMPED_LIT = 'rampSampler=s0 material=s1 exposureSampler=s2 pass1=s3 pass2=s4 pass3=s5 passShadow=s6'

#: What an opaque surface lays over itself, and the lit spheres: by pass, the front over
#: VfxActorTransparent with its facing and its light, and the samplers.
_LPS_ACTOR_LIT = {
    'prop_def_gbuff_legendaryFish/pass1': ('VfxLitFrontFishGlitter', 'VfxLitFacingTwoSided',
                                           'VfxLitDimmedRoughGlowing', _L6_LIT),
    'mount_opaque_pbr_glass/pass1': ('VfxLitFrontInnerGlow', 'VfxLitFacingTwoSided', 'VfxLitDimmedRoughGlowing', _L6_LIT),
    'IGC_emissive_eyeControl/pass1': ('VfxLitFrontEyeGlow<true>', 'VfxLitFacingTwoSided', 'VfxLitDimmedRoughGlowing',
                                      _L6_LIT),
    'IGC_emissive_eyeControl_basic/pass1': ('VfxLitFrontEyeGlow<false>', 'VfxLitFacingTwoSided',
                                            'VfxLitDimmedRoughGlowing', _L6_LIT),
    'distortionSphere_lit/pass1': ('VfxLitFrontMirrorSphere', 'VfxLitFacingNone', 'VfxLitOpenRough', _LPS_RAMPED_LIT),
}


@forward_translator(*_LPS_ACTOR_LIT)
def _lps_actor_lit(slot):
    front, faces, light, samplers = _LPS_ACTOR_LIT[params_key(slot)]
    return ('vfx_forward_ps_main', ['VfxActorTransparent<%s, %s, %s>' % (front, faces, light), alpha_test(slot)],
            ['D4_S_' + s for s in samplers.split()])


#: The distortion spheres on the rough lit forms' tail: by pass, what they take from a hit.
_LPS_SPHERES = {'vfx_actor_distortionSphere/pass1': 'VfxSphereUnhit',
                'vfx_actor_distortionSphere_hitflash/pass1': 'VfxSphereHitFlash'}


@forward_translator(*_LPS_SPHERES)
def _lps_sphere(slot):
    return ('vfx_forward_ps_main', ['VfxDistortionSphereLit<%s>' % _LPS_SPHERES[params_key(slot)], alpha_test(slot)],
            ['D4_S_' + s for s in (_LPS_RAMPED_LIT + ' pass4=s7').split()])


#: Its motion alone, beside the colour its pass 0 lays.
forward_translator('death_damageType_firePseudo_hell/pass1')(lambda slot: ('vfx_velocity_ps_main', []))


#: The colour of the old actors that bend the scene: by pass, the graph and the samplers.
_LPS_LEGACY_LIT = {
    'actor_postDist_liquidReflection/pass1': (
        'VfxLiquidLit<VfxLiquidBodyMapped>', 'rampSampler=s0 material=s1 exposureSampler=s2 pass1=s3 pass2=s4 '
                                             'vfxShapeSampler=s5 vfxNoiseSampler=s6 passShadow=s7 pass4=s8'),
    'actor_postDist_liquidReflection_vertAnim/pass1': (
        'VfxLiquidLit<VfxLiquidBodyNoise>', 'rampSampler=s0 exposureSampler=s1 pass1=s2 pass2=s3 vfxNoiseSampler=s4 '
                                            'passShadow=s5 pass4=s6'),
    'actor_postDist_liquidReflection_B/pass1': (
        'VfxLiquidReflecting', 'material=s0 exposureSampler=s1 pass1=s2 pass2=s3 vfxShapeSampler=s4 vfxNoiseSampler=s5 '
                               'passShadow=s6 pass4=s7'),
    'actor_distortionSphere_uber/pass1': (
        'VfxSphereUber', 'rampSampler=s0 material=s1 exposureSampler=s2 vfxShapeSampler=s3 vfxNoiseSampler=s4 pass4=s5'),
    'actor_postDistortion_color/pass1': (
        'VfxPostDistortionColor', 'rampSampler=s0 exposureSampler=s1 pass1=s2 pass2=s3 vfxShapeSampler=s4 '
                                  'vfxNoiseSampler=s5 passShadow=s6 pass4=s7'),
}


@forward_translator(*_LPS_LEGACY_LIT)
def _lps_legacy_lit(slot):
    graph, samplers = _LPS_LEGACY_LIT[params_key(slot)]
    return 'vfx_forward_ps_main', [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


#: The apparition monster behind its own depth, and the ghost its addon lays over a monster.
@translator('monster_opaque_apparitions/pass2')
def _lps_monster_apparition(slot):
    rows = [d for d in actor_defines(slot) if d.startswith('D4_MATTEX')]
    return ('actor_ps_main', ['MonsterApparition', alpha_test(slot), facing(slot), clip_volume(slot)],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2'] + rows)


@forward_translator('monster_opaque_apparitions_addon/pass1')
def _lps_apparition_addon(slot):
    return ('water_blend_ps_main', ['EnvApparitionAddon', alpha_test(slot), 'Decal' + facing(slot), 'BlendGraphAlpha'],
            ['D4_S_rampSampler=s0', 'D4_S_material=s1', 'D4_S_exposureSampler=s2', 'D4_S_pass4=s3'])


PREPASS_TRANSLATORS['monster_opaque_apparitions/pass1'] = (
    lambda slot: ('speedtree_prepass_ps_main', ['MonsterApparitionDepth']))


#: The refracting glass over its screen-mapped pass 0, on the frame's samplers alone.
forward_translator('IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract/pass1')(lambda slot: (
    'vfx_forward_ps_main', ['VfxActorVatRefractBlood<%s>' % _vfx_lit_surface_facing(slot), alpha_test(slot)],
    ['D4_S_%s=s%d' % (name, k) for k, name in enumerate(_VFX_LIT_SURFACE_SAMPLERS)]))


#: The body under the extruded glow's shell, its pass 0.
@translator('prop_def_gbuff_basic_vertanim_noise_extrudedGlow/pass1',
            'scene_def_gbuff_basic_vertanim_noise_extrudedGlow/pass1')
def _lps_extruded_glow_body(slot):
    return ('env_basic_ps_main', ['EnvExtrudedGlowBody', alpha_test(slot), facing(slot)],
            ['D4_S_exposureSampler=s1', 'D4_S_point=s2', 'D4_S_gradientSampler=s3',
             'D4_MATTEX_NOISE=%d' % mattex_row(slot)])


#: The vertex programs of the forward passes, on fork V3's forms (_V3F_VS): the root form, the
#: pose or the animation, the raw policy, the TEXCOORD the pairs start at, the pairs and the
#: colour on COLOR0.
_LPS_SPHERE_FRESNEL = 'VfxActorFresnelRaw<VfxNoRaw, %s, VfxFresnelColorPower, 8>'
_LPS_VS = {
    'prop_def_gbuff_legendaryFish/pass1': ('skin', 'VertexFishShell', 'VfxNoRaw', 7, '', None),
    'mount_opaque_pbr_glass/pass1': ('skin', None, 'VfxActorPositionRaw<%s>', 8, '', None),
    'IGC_emissive_eyeControl/pass1': ('skin', None, 'VfxNoRaw', 7, '0 1 2', None),
    'vfx_actor_distortionSphere/pass1': ('skin', None, _LPS_SPHERE_FRESNEL, 9, '', 'VfxVertexColor'),
    'vfx_actor_distortionSphere_hitflash/pass1': ('skin', None, _LPS_SPHERE_FRESNEL, 9, '', 'VfxVertexColor'),
    'distortionSphere_lit/pass1': ('rest', None, 'VfxNoRaw', 7, '', 'VfxVertexColor'),
    'actor_postDistortion_color/pass1': ('rest', None, 'VfxActorSpaceRaw<%s>', 7, '0 1 2 3', 'VfxVertexColor'),
    'actor_distortionSphere_uber/pass1':
        ('rest', None, 'VfxActorFresnelRaw<VfxActorSpaceRaw<%s>, %s, ActorFresnelPlain, 11>', 8, '0 1 2 3 4',
         'VfxVertexColor'),
    'actor_postDist_liquidReflection_B/pass1':
        ('rest', 'VertexLiquidPush<4, 3, 7>', 'VfxNoRaw', 8, '0 1 2 3 4 [3] [4] 5 6 7 [7]', 'VfxVertexColor'),
    'actor_postDist_liquidReflection/pass1':
        ('rest', 'VertexLiquidPush<3, 2, 4>', 'VfxNoRaw', 8, '0 1 2 3 [2] [3] 4 5 [4]', 'VfxVertexColor'),
    'actor_postDist_liquidReflection_vertAnim/pass1':
        ('pose', 'SimulationPoseHeld', 'VfxSimulationPlanarRaw', 9, '', 'VfxVertexColor'),
    'monster_opaque_apparitions/pass1': ('skin', None, 'VfxNoRaw', 7, '0', None),
}


@vertex_translator(*_LPS_VS)
def _lps_vs(slot):
    kind, anim, raw, first, pairs, colour = _LPS_VS[params_key(slot)]
    space = _V3F_SPACE['skin' if kind == 'skin' else 'rest']
    graph = _v3f_pairs(colour or 'VfxNoColor', raw.replace('%s', space), first, pairs)
    if kind == 'pose':
        return 'actor_blend_pose_vs_main', [graph, anim]
    if kind == 'rest':
        return 'actor_blend_pose_vs_main', [graph, 'ObjectRestPose<%s>' % (anim or 'NoVertexAnim')]
    return ('actor_blend_anim_vs_main', [graph, anim]) if anim else ('actor_blend_vs_main', [graph])


# Those that pass where the vertex stood last frame, on the object and instanced roots.
vertex_translator('monster_opaque_apparitions/pass2')(
    lambda slot: ('object_vs_main', [_actor_uvs(slot).replace('ActorUvs', 'ActorColorUvs')]))
vertex_translator('monster_opaque_apparitions_addon/pass1')(
    lambda slot: ('object_vs_main', [_env_list('P u0 - 0 1 2 -')]))
vertex_translator('death_damageType_firePseudo_hell/pass1')(
    lambda slot: ('object_vs_main', [_v3f_pairs('VfxNoColor', 'VfxNoRaw', 7, '')]))
vertex_translator('prop_def_gbuff_basic_vertanim_noise_extrudedGlow/pass1')(
    lambda slot: ('object_anim_vs_main', [_env_list('u0 - 0 1 2 [1] 3 [2] [3] -'), _wind_anim(slot, (2, 1, 3), True)]))
vertex_translator('scene_def_gbuff_basic_vertanim_noise_extrudedGlow/pass1')(
    lambda slot: _instanced_last(slot, _env_list('u0 - 0 1 2 [1] 3 [2] [3] -'), 'VertexWindNoiseInstanced<2, 1, 3>'))


# ---- Later blur and distortion (fork A: the weapon trails, the portals and the layered scene) ----
# Their pixel graphs (graphs/screen/weapon_trail_blur.slang, portal_blur.slang, unique_blur.slang,
# layered_wobble.slang) under roots/vfx/screen_vector_ps.slang, by pass: the graph, the samplers'
# registers by the role the graph reads them in (material s0 where unsaid), and the UV pairs'
# order from TEXCOORD7 where the graph names them.
_LBA_TRAIL_SAMPLERS = 'material=s0 vfxNoiseSampler=s1'
_LBA_LAYERED = 'scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble_distanceRender_distortion'
_LBA_PS = {
    'vfx_actor_weaponTrail_colorGradient_med/pass1':
        ('WeaponTrailBlur<WeaponTrailSwipeAlpha2, true, false>', _LBA_TRAIL_SAMPLERS, 'shape alpha2'),
    'vfx_actor_weaponTrail_colorGradient_scrollingShapeWrap_med/pass1':
        ('WeaponTrailBlur<WeaponTrailSwipeAlpha2, true, true>', _LBA_TRAIL_SAMPLERS, 'shape alpha2'),
    'vfx_actor_weaponTrail/pass1':
        ('WeaponTrailBlur<WeaponTrailSwipeAlpha2, false, true>', _LBA_TRAIL_SAMPLERS, 'shape alpha2'),
    'vfx_actor_weaponTrail_fresnel_vertexAnim/pass1':
        ('WeaponTrailBlur<WeaponTrailSwipeAlpha2, false, true>', _LBA_TRAIL_SAMPLERS, 'shape alpha2'),
    'vfx_actor_weaponTrail_blur/pass1':
        ('WeaponTrailBlur<WeaponTrailSwipeOwn, false, true>', _LBA_TRAIL_SAMPLERS, 'alpha2 shape'),
    'vfx_actor_uber_portal/pass1': ('PortalBlur', '', ''),
    'IGC_BLB_vfx_actor_unique_hellPortal_topper/pass1': ('PortalTopperBlur', '', ''),
    'vfx_actor_unique_treasureGoblin_portal/pass1': ('PortalStill', '', ''),
    'deathScreen_blur/pass1': ('DeathScreenBlur', '', ''),
    'vfx_actor_unique_ancient_gsoft/pass1': ('AncientBlur', '', ''),
    'environmentVFX_actor_transparent_lit_fakeDoF_noShadows_noDoF_translucent_mmos/pass1':
        ('SoftCardBlur', 'material=s0 pass4=s1', ''),
    _LBA_LAYERED + '/pass2': ('WobbleRing<WobbleRingDistortion>', '', ''),
    _LBA_LAYERED + '/pass3': ('WobbleRing<WobbleRingBlur>', '', ''),
}


@forward_translator(*_LBA_PS)
def _lba_ps(slot):
    graph, samplers, pairs = _LBA_PS[params_key(slot)]
    return ('screen_vector_ps_main', [graph, alpha_test(slot)],
            ['D4_S_' + s for s in samplers.split()] + ['D4_VFX_PAIR_%s=%d' % (n, k) for k, n in enumerate(pairs.split())])


#: Their vertex programs, on fork V3's forms (_V3F_VS), by their passes: the root form ('skin',
#: 'rest', 'inst'), the raw policy, the TEXCOORD the pairs start at, the pairs, the colour on
#: COLOR0 (None: the root's fade, or none) and the animation (None, or the anim).
_LBA_TRAIL = 'vfx_actor_weaponTrail'
_LBA_VS = {
    (_LBA_TRAIL + '_colorGradient_med/pass1', _LBA_TRAIL + '_colorGradient_scrollingShapeWrap_med/pass1',
     _LBA_TRAIL + '_prop_colorGradient_scrollingShapeWrap_unlit/pass1',
     _LBA_TRAIL + '_unlit_colorGradient_scrollingShapeWrap/pass1'): ('skin', 'VfxNoRaw', 7, '0 1', None, None),
    (_LBA_TRAIL + '/pass1', _LBA_TRAIL + '_blur/pass1', _LBA_TRAIL + '_unlit/pass1'):
        ('rest', 'VfxNoRaw', 7, '0 1', None, None),
    (_LBA_TRAIL + '_fresnel_vertexAnim/pass1', _LBA_TRAIL + '_vertexAnim/pass1', _LBA_TRAIL + '_colorSingle_med/pass1'):
        ('inst', 'VfxNoRaw', 7, '0 1', None, None),
    ('vfx_actor_uber_portal/pass1', 'vfx_actor_uber_portal_noDOF/pass1', 'vfx_actor_unique_hellPortal/pass1',
     'vfx_actor_unique_townPortal/pass1', 'IGC_BLB_vfx_actor_unique_hellPortal_topper/pass1'):
        ('skin', 'VfxNoRaw', 7, '[0]', None, None),
    ('vfx_actor_unique_ancient_gsoft/pass1',): ('skin', 'VfxNoRaw', 7, '0', None, None),
    ('deathScreen_blur/pass1', 'vfx_actor_unique_deathScreen_combined/pass1'): ('rest', 'VfxNoRaw', 7, '0', None, None),
    ('environmentVFX_actor_transparent_lit_fakeDoF_noShadows_noDoF_translucent_mmos/pass1',):
        ('rest', 'VfxNoRaw', 7, '0', 'VfxVertexColor', None),
    # The stream's point at TEXCOORD7, then the wobble of pass 0's vertex.
    (_LBA_LAYERED + '/pass2',):
        ('skin', 'VfxActorPositionRaw<VfxActorSkinnedSpace>', 9, '', None, 'VertexWobbleSeeded<ColorSwingObject>'),
    (_LBA_LAYERED + '/pass3',):
        ('skin', 'VfxActorPositionRaw<VfxActorSkinnedSpace>', 9, '0', None, 'VertexWobbleSeeded<ColorSwingObject>'),
}


def _lba_vs(kind, raw, first, pairs, colour, anim):
    graph = _v3f_pairs(colour or 'VfxNoColor', raw, first, pairs)
    if kind == 'inst':
        return 'actor_blend_instanced_vs_main', [graph, 'NoVertexAnim']
    if kind == 'rest':
        return 'actor_blend_pose_vs_main', [graph, 'ObjectRestPose<NoVertexAnim>']
    return ('actor_blend_anim_vs_main', [graph, anim]) if anim else ('actor_blend_vs_main', [graph])


for _lba_passes, _lba_form in _LBA_VS.items():
    vertex_translator(*_lba_passes)(lambda slot, spec=_lba_vs(*_lba_form): spec)


# ---- Later blur and distortion (fork B: the ghosts, the actors' velocity, the glass and the water) ----
#: A height field's heights [inferred], which its vertex program raises its grid by
#: (types/textures.slang).
TEXTURE_ROLES[140] = 'heightFieldMap'

# Their pixel graphs (graphs/screen/actor_velocity.slang, actor_warp.slang, ghost_blur.slang,
# height_field_water.slang, water_golem.slang) under roots/vfx/screen_vector_ps.slang, by pass: the
# graph, and the samplers off their default registers.
_LBB_ABERRATED = 'vfx_actor_blend_unique_unlit_spiritRealm_chromaticAberration_postDist_TEST/pass1'
_LBB_FIELD_WATER = 'height_field_water_1_layer_pbr_fwd/pass1'
_LBB_RULER =('vfx_actor_unique_spiritborn_ruler/pass2', 'sprint_cat_spectral/pass2')
_LBB_MOVED = ('vfx_actor_gbuffer_simple_lit_pbr_motionBlur_skinEnabled/pass1',
              'vfx_actor_gBuffer_unique_detailNormal_motionBlur_skinEnabled/pass1', 'pet_opaque_motionBlur/pass1')
_LBB_AFTERIMAGES = ('vfx_actor_unique_inferno/pass1', 'vfx_actor_unique_zeal_afterimage/pass1')
_LBB_PS = {
    'monster_ghost2/pass2': ('GhostMonsterBlur', ''),
    **dict.fromkeys(_LBB_RULER, ('GhostSpectralBlur', '')),
    'X1_SpiritRealm/pass2': ('GhostSpiritRealmBlur<false>', ''),
    'X1_SpiritRealm_Tainted/pass2': ('GhostSpiritRealmBlur<true>', ''),
    'mount_ghost_armor/pass2': ('GhostMountBlur', ''),
    **dict.fromkeys(_LBB_MOVED, ('ActorVelocityBlur<false>', '')),
    'vfx_actor_gBuffer_unique_detailNormal_motionBlur_skinEnabled/pass1': ('ActorVelocityBlur<true>', ''),
    **dict.fromkeys(_LBB_AFTERIMAGES, ('ActorAfterimageBlur', '')),
    'mount_opaque_pbr_glass/pass2': ('GlassWarp', ''),
    'npc_mirage/pass1': ('MirageWarp', ''),
    _LBB_ABERRATED: ('AberratedWarp', 'vfxNoiseSampler=s1 pass4=s2'),
    'procgen_water_golem/pass1': ('WaterGolemBlur', ''),
    'procgen_water_golem/pass2': ('WaterGolemPush', ''),
    # The force sim through s1.
    _LBB_FIELD_WATER: ('HeightFieldWaterPush', 'pigmentSampler=s1 pass4=s2'),
}


@forward_translator(*_LBB_PS)
def _lbb_ps(slot):
    graph, samplers = _LBB_PS[params_key(slot)]
    return 'screen_vector_ps_main', [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


#: Their vertex programs, by passes: the root, the raw policy, the TEXCOORD the pairs start at, the
#: pairs, the colour on COLOR0 (None: the root's fade, or none) and the animation (None: none).
#: The object roots pass where the vertex stood last frame, which the velocity is taken from.
_LBB_VS = {
    # Pass 0's drift, its mask read by transform 1.
    ('monster_ghost2/pass2',): ('object_anim_vs_main', 'VfxActorNormalAtRaw<VfxActorPositionRaw<VfxActorSkinnedSpace>, 9>',
                                10, '0 1', None, _V3F_GHOST % (1, 'false')),
    _LBB_MOVED + _LBB_AFTERIMAGES: ('object_vs_main', 'VfxNoRaw', 7, '', None, None),
    # Pass 0's wind, its noises and mask read by the transforms left.
    _LBB_RULER: ('object_anim_vs_main', 'VfxNoRaw', 7, '0 1 2 [1] 3 [2] [3]', None, 'VertexWindNoise<WindNoiseSkinned, 2, 1, 3>'),
    ('mount_opaque_pbr_glass/pass2',): ('actor_blend_vs_main', 'VfxActorPositionRaw<VfxActorSkinnedSpace>', 8, '', None, None),
    (_LBB_ABERRATED,): ('actor_blend_vs_main', 'VfxActorSpaceRaw<VfxActorSkinnedSpace>', 8, '0 1 2 3', None, None),
    # Pass 0's wobble, drifting half as fast.
    ('npc_mirage/pass1',): ('actor_blend_anim_vs_main', 'VfxActorPositionRaw<VfxActorSkinnedSpace>', 8, '', None, 'VfxMirageNoise<1>'),
    # The body unmoved, though the smear lies over pass 0's risen one; the push's rises as it.
    ('procgen_water_golem/pass1',): (
        'actor_blend_vs_main', 'VfxActorFresnelRaw<VfxPositionWindRaw, VfxActorSkinnedSpace, WaterFresnelUninverted, 9>', 10, '',
        None, None),
    ('procgen_water_golem/pass2',): (
        'actor_blend_anim_vs_main', 'WaterPositionUv01Raw', 10, '0 1 2', None, 'VertexGolemNoise'),
}


def _lbb_vs(root, raw, first, pairs, colour, anim):
    return root, [_v3f_pairs(colour or 'VfxNoColor', raw, first, pairs)] + ([anim] if anim else [])


for _lbb_passes, _lbb_form in _LBB_VS.items():
    vertex_translator(*_lbb_passes)(lambda slot, spec=_lbb_vs(*_lbb_form): spec)

# The height field's grid (roots/environment/height_field_vs.slang), its own stream and root.
vertex_translator(_LBB_FIELD_WATER)(lambda slot: ('height_field_vs_main', ['WaterHeightFieldUvs']))


# ---- Later blur and distortion (fork C: the vertex-animated and the cinematics') ----
# graphs/screen/vat_motion.slang and bubble.slang on the screen vectors' root, by pass: the graph
# and the samplers off their default registers.
_L2C_BUBBLES = ('vfx_actor_unique_mephisto_bubble', 'igc_blb_vfx_actor_unique_mephisto_bubble',
                'igc_mbv_vfx_actor_unique_mephisto_bubble', 'IGC_BLB_FX_vein_actor_unique_mephisto_bubble',
                'IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat',
                'IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat_static')
#: Those a soft body's texture moves, whose uv1 leads the UV sets.
_L2C_BUBBLES_VAT = ('igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd',
                    'igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd_udim')
_L2C_PS = {
    'IGC_POP_VAT_fire/pass1': ('VatMotionBlur<VatMotionCarried>', ''),
    'IGC_POP_VAT_fire_DOFSupport_Dithering/pass1': ('VatMotionBlur<VatMotionCarried>', ''),
    'IGC_actor_blood_mbVAT/pass1': ('VatMotionBlur<VatMotionMapped<7>>', ''),
    'IGC_actor_blood_mbVAT3/pass1': ('VatMotionBlur<VatMotionMapped<8>>', ''),
    'IGC_BLD1140_actor_blood_mbVAT3/pass1': ('VatMotionBlur<VatMotionMapped<8>>', ''),
    'IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided/pass1':
        ('VatMotionBlur<VatMotionHeldFrame>', ''),
    'IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3/pass1': ('VatMotionBlurDown', ''),
    'IGC_actor_gBuffer_vertexAnim_VAT_refract/pass1': ('VatMotionBlurDown', ''),
    'IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract/pass2': ('VatMotionBlurDown', ''),
    'IGC_actor_gbuff_pbr_blood_mblur_VAT/pass1': ('VatMotionBlurDown', ''),
    'IGC_vfx_actor_transparent_paint_vertexAnim_lit/pass1': ('VatMotionBlurDown', ''),
    'IGC_actor_gBuffer_vertexAnim_VAT_refract/pass2': ('VatRefractPush', ''),
    'IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract/pass3': ('VatRefractPush', ''),
    **{s + '/pass1': ('BubbleBlur', 'pass4=s0') for s in _L2C_BUBBLES + _L2C_BUBBLES_VAT},
    **{s + '/pass2': ('BubblePush<8>', '') for s in _L2C_BUBBLES},
    **{s + '/pass2': ('BubblePush<9>', '') for s in _L2C_BUBBLES_VAT},
}


@forward_translator(*_L2C_PS)
def _l2c_ps(slot):
    graph, samplers = _L2C_PS[params_key(slot)]
    return 'screen_vector_ps_main', [graph, alpha_test(slot)], ['D4_S_' + s for s in samplers.split()]


# Their vertex programs are the G-buffer's object, posed and VAT roots, which leave out the last
# frame these passes do not declare.
#: The simulations a lookup or a baked position moves: the UV sets, what the graph adds at
#: TEXCOORD8 and the pose.
_L2C_POSED_VS = {
    'IGC_POP_VAT_fire/pass1': ('u0 -', 'VatLookupMotionUvs<%s>', 'VatLookupPose'),
    'IGC_POP_VAT_fire_DOFSupport_Dithering/pass1': ('u0 -', 'VatLookupMotionUvs<%s>', 'VatLookupPose'),
    'IGC_actor_blood_mbVAT/pass1': ('0 -', '%s', 'SimulationPoseHeld'),
    'IGC_actor_blood_mbVAT3/pass1': ('u0 - 0 -', '%s', 'VatLookupPose'),
    'IGC_BLD1140_actor_blood_mbVAT3/pass1': ('u0 - 0 -', '%s', 'VatLookupPose'),
    'IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3/pass1': ('u0 -', '%s', 'VatLookupPose'),
    'IGC_actor_gBuffer_vertexAnim_VAT_refract/pass1': ('u0 -', '%s', 'VatLookupPose'),
    'IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract/pass2': ('u0 -', '%s', 'VatLookupPose'),
    'IGC_actor_gBuffer_vertexAnim_VAT_refract/pass2': ('u0 -', 'VatLookupNormalUvs<%s>', 'VatLookupPose'),
    'IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract/pass3': ('u0 -', 'VatLookupNormalUvs<%s>', 'VatLookupPose'),
    'IGC_actor_gbuff_pbr_blood_mblur_VAT/pass1': ('', '%s', 'SimulationPoseHeld'),
    'IGC_vfx_actor_transparent_paint_vertexAnim_lit/pass1': ('', '%s', 'SimulationPoseHeld'),
}


@vertex_translator(*_L2C_POSED_VS)
def _l2c_posed_vs(slot):
    routing, graph, pose = _L2C_POSED_VS[params_key(slot)]
    return 'object_pose_vs_main', [graph % _env_list(routing), pose]


# The bubbles as their mesh or its bones have them (the spirit realm's pass 2 shares the skinned
# blur's program).
@vertex_translator(*(s + '/pass%d' % n for s in _L2C_BUBBLES for n in (1, 2)), 'X1_SpiritRealm/pass2',
                   'X1_SpiritRealm_Tainted/pass2')
def _l2c_bubble_vs(slot):
    pushes = params_key(slot).startswith(_L2C_BUBBLES) and params_key(slot).endswith('/pass2')
    graph = _env_list('0 1 2 -', first=8) if pushes else _env_list('')
    if _skinned(slot):
        return 'object_vs_main', [graph]
    return 'object_pose_vs_main', [graph, 'ObjectRestPose<NoVertexAnim>']


#: The soft bodies' permutations that blend two frames, by pass and permutation.
_L2C_BLENDED = {('igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd_udim/pass1', 1),
                ('igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd_udim/pass2', 7)}


#: The sleeve, whose blur reads no normal and no rotation map.
_L2C_SLEEVE = 'IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided/pass1'


@vertex_translator(*(s + '/pass%d' % n for s in _L2C_BUBBLES_VAT for n in (1, 2)), _L2C_SLEEVE)
def _l2c_soft_body_vs(slot):
    blended = (params_key(slot), slot['retail'][0]['perm']) in _L2C_BLENDED
    graph = _env_list('u1 - - - 0 1 2 -' if params_key(slot).endswith('/pass2') else 'u1 -')
    body = 'VatSoftBodyMoved' if params_key(slot) == _L2C_SLEEVE else 'VatSoftBody<%s>' % (
        'VatTwoFrames' if blended else 'VatOneFrame')
    return 'vat_vs_main', [graph, 'VatSkinned' if _skinned(slot) else 'VatUnskinned', body]


# ---- decal translators ------------------------------------------------------------------
# The effect decals' pixel programs (the game's layers 3 and 15), keyed by shader. The game's
# own shader data names the texture each UV set is for and each sampler register's sampler
# (the manifest's `uvs` and `samplers`), so a slot's sets and samplers need no table here.

DECAL_TRANSLATORS: dict = {}


def decal_translator(*shaders, frame='VfxDecalFrameNone'):
    """A box decal's pixel translator; its vertex half is the box root's, passing `frame` on."""
    def wrap(fn):
        for s in shaders:
            assert s not in DECAL_TRANSLATORS, s
            DECAL_TRANSLATORS[s] = fn
        vertex_translator(*shaders)(lambda slot: ('vfx_decal_vs_main', [frame]))
        return fn
    return wrap


#: a decal's map (texture slot) -> the UV pair its graph reads it on (D4_VFX_PAIR_<name>).
DECAL_PAIRS = {1: 'color', 11: 'color', 3: 'normal', 47: 'normal', 48: 'detailNormal', 12: 'shape', 16: 'swipe',
               19: 'mask', 62: 'roughness', 112: 'roughness', 63: 'metal', 81: 'ao', 120: 'ao', 86: 'emissive',
               201: 'emissive', 88: 'flow', 94: 'dissolve', 97: 'noise1', 98: 'noise2', 105: 'distortion',
               106: 'distortion2'}
#: the engine's sampler -> the module's name for it in a decal.
DECAL_SAMPLERS = {0: 'exposureSampler', 2: 'pass1', 4: 'vfxShapeSampler', 5: 'vfxNoiseSampler', 6: 'rampSampler',
                  7: 'material', 9: 'pass4'}


def decal_defines(slot: dict) -> list:
    """Each map's UV set (-1 for a map without one, which reads its corner), and the samplers."""
    r = slot['retail'][0]
    sets = {}
    for t in r['textures']:
        if t in DECAL_PAIRS:
            sets.setdefault(DECAL_PAIRS[t], []).append(r['uvs'].index(t) if t in r['uvs'] else -1)
    return ['D4_VFX_PAIR_%s=%d' % (n, max(at)) for n, at in sorted(sets.items())] + [
        'D4_S_%s=s%d' % (DECAL_SAMPLERS[s], k) for k, s in enumerate(r['samplers']) if s in DECAL_SAMPLERS]


decal_translator('vfx_decal_unique_interactives')(
    lambda slot: ('vfx_decal_ps_main', ['VfxDecalInteractives', 'AlphaTestGreater']))

#: the uber decals' suffix (after vfx_decal_uber_lit / _unlit) -> (mask, relief, finish, glow) of
#: graphs/vfx/decal.slang. The other choices are the permutation's.
DECAL_UBERS = {
    'lit': ('Swiped', 'None', 'Plain', 'Even'),
    'lit_2xNormal': ('None', 'Detailed', 'Plain', 'Even'),
    'lit_AO_normal': ('Swiped', 'Mapped', 'Ao', 'Even'),
    'lit_AO_normal_roughness': ('Swiped', 'Mapped', 'RoughnessAo', 'Even'),
    'lit_emissive': ('Swiped', 'None', 'Plain', 'Masked'),
    'lit_emissive_normal_distortion': ('Grounded', 'Unturned', 'Plain', 'Moved'),
    'lit_emissive_normal_roughness_pbrTex': ('Swiped', 'Mapped', 'Roughness', 'Masked'),
    'lit_noUVDist_noSwipe_flatNormal': ('Grounded', 'None', 'Plain', 'Even'),
    'lit_normal': ('Swiped', 'Mapped', 'Plain', 'Even'),
    'lit_normal_dissolveNormal': ('Swiped', 'Dissolved', 'Plain', 'Even'),
    'lit_normal_emissive': ('None', 'Mapped', 'Plain', 'Moved'),
    'unlit': ('Swiped', '', '', 'Even'),
    'unlit_emissive': ('Swiped', '', '', 'Masked'),
    'unlit_noUVDist_noSwipe': ('Grounded', '', '', 'Even'),
}
#: ... and those that cut the empty shape away (VfxDecalShapeCut).
DECAL_CUT = {'lit_AO_normal', 'lit_AO_normal_roughness', 'lit_emissive_normal_roughness_pbrTex',
             'lit_noUVDist_noSwipe_flatNormal', 'unlit_noUVDist_noSwipe'}


def _decal_paint(slot: dict, name: str, mask: str) -> str:
    r = slot['retail'][0]
    maps = 'Still' if 105 not in r['textures'] else 'Driven<false>' if mask == 'None' else 'Distorted'
    return 'VfxDecalMaps%s, VfxDecalPainted<VfxDecalNoise%s, VfxDecalShape%s, VfxDecalColor%s, VfxDecalMask%s>' % (
        maps, 'Two' if 98 in r['textures'] else 'One', 'Cut' if name in DECAL_CUT else 'Soft',
        'Mapped' if 11 in r['uvs'] else 'Gradient', mask)


@decal_translator(*('vfx_decal_uber_' + n for n in DECAL_UBERS))
def _decal_uber(slot: dict):
    name = params_key(slot).removeprefix('vfx_decal_uber_')
    mask, relief, finish, glow = DECAL_UBERS[name]
    paint = _decal_paint(slot, name, mask)
    if not relief:
        return 'vfx_decal_forward_ps_main', ['VfxDecalUberUnlit<%s, VfxDecalGlow%s>' % (paint, glow), 'AlphaTestOff']
    return 'vfx_decal_ps_main', [
        'VfxDecalUber<%s, VfxDecalRelief%s, VfxDecalFinish%s, VfxDecalGlow%s>' % (paint, relief, finish, glow),
        'AlphaTestOff' if mask == 'None' else 'AlphaTestGreater']


# ---- Decals (fork A: polar and parallax) ----

#: the wound uber decals' suffix (before _polarUV) -> (mask, relief, finish, glow) of
#: graphs/vfx/decal_polar.slang.
DECAL_POLARS = {
    'lit_AO_normal_roughness': ('Swiped', 'ReliefPolar', 'FinishPolar<true>', 'GlowEven'),
    'lit_emissive': ('Swiped', 'ReliefNone', 'FinishPlain', 'GlowPolar'),
    'lit_emissive_normal': ('Grounded', 'ReliefPolar', 'FinishPlain', 'GlowPolar'),
    'lit_emissive_normal_roughness': ('Swiped', 'ReliefPolar', 'FinishPolar<false>', 'GlowPolar'),
    'lit_normal': ('Swiped', 'ReliefPolar', 'FinishPlain', 'GlowEven'),
    'lit_normal_dissolveNormal': ('Swiped', 'ReliefPolarDissolved', 'FinishPlain', 'GlowEven'),
    'unlit': ('Swiped', '', '', 'GlowEven'),
    'unlit_emissive': ('Swiped', '', '', 'GlowPolar'),
}


def _decal_polar_graph(slot: dict, maps: str, noise: str, color: str, last: tuple, parts: tuple) -> tuple:
    # last: the lanes of the dissolve's UV (kVfxDecalLast*) that add the offset last, where it is
    # read for the colour and where for the alpha.
    # The maps tell the emissive one from the rest by its UV set: none where the shader has none.
    defines = [] if 201 in slot['retail'][0]['textures'] else ['D4_VFX_PAIR_emissive=-1']
    mask, *rest = parts
    rest = ['VfxDecal' + x for x in rest if x]
    graph = ('VfxDecalUber%s<VfxDecalMapsPolar%s, VfxDecalPaintedPolar<VfxDecalPolarNoise%s, VfxDecalPolarColor%s, VfxDecalMask%s, '
             'kVfxDecalLast%s, kVfxDecalLast%s>, %s>') % (
        '' if len(rest) == 3 else 'Unlit', maps, noise, color, mask, *last, ', '.join(rest))
    if len(rest) == 1:
        return 'vfx_decal_forward_ps_main', [graph, 'AlphaTestOff'], defines
    return 'vfx_decal_ps_main', [graph, 'AlphaTestGreater'], defines


@decal_translator(*('vfx_decal_uber_%s_polarUV' % n for n in DECAL_POLARS))
def _decal_polar(slot: dict):
    r = slot['retail'][0]
    name = params_key(slot).removeprefix('vfx_decal_uber_').removesuffix('_polarUV')
    color = 'Mapped' if 11 in r['uvs'] else 'Gradient'
    if 105 not in r['textures']:
        maps, last = '', ('None', 'None')
    elif name == 'lit_emissive_normal':
        maps, last = 'Distorted', ('U', 'None')
    else:
        maps, last = 'Distorted', ('U', 'UV' if color == 'Gradient' else 'U')
    return _decal_polar_graph(slot, maps, 'Two' if 98 in r['textures'] else 'One', color, last, DECAL_POLARS[name])


decal_translator('vfx_decal_unique_simple_uvDist2_polarUV_lit')(
    lambda slot: _decal_polar_graph(slot, 'DistortedTwice', 'Product', 'Gradient', ('UV', 'None'),
                                    ('Grounded', 'ReliefNone', 'FinishPlain', 'GlowEven')))


#: the sunk decals' suffix (after vfx_decal_parallax_) -> (sink, dissolve, paint, normal map, AO
#: map) of graphs/vfx/decal_parallax.slang.
DECAL_PARALLAXES = {
    'colorNormal_emissiveNoise_med': ('Mapped<true>', 'Cut', 'Flowing', 'true', 'false'),
    'colorNormal_med': ('Mapped<false>', 'Cut', 'Masked', 'true', 'true'),
    'colorOnly_med': ('Mapped<false>', 'Eased', 'Even', 'false', 'false'),
    'normalAO_emissiveColor': ('Marched', 'Open', 'Heated', 'true', 'true'),
    'normalOnly_med': ('Across', 'Cut', 'Black', 'true', 'true'),
}


@decal_translator(*('vfx_decal_parallax_' + n for n in DECAL_PARALLAXES))
def _decal_parallax(slot: dict):
    r = slot['retail'][0]
    parts = DECAL_PARALLAXES[params_key(slot).removeprefix('vfx_decal_parallax_')]
    # The glow's own colour map (89) has a UV set; the march has a sampler.
    defines = ['D4_VFX_PAIR_gradient=%d' % r['uvs'].index(89)] if 89 in r['uvs'] else []
    if 3 in r['samplers']:
        defines += ['D4_S_pomSampler=s%d' % r['samplers'].index(3)]
    graph = 'VfxDecalSunk<VfxDecalSink%s, VfxDecalSunkDissolve%s, VfxDecalSunk%s, %s, %s>' % parts
    # The marched one alone draws whatever its alpha.
    return 'vfx_decal_ps_main', [graph, 'AlphaTestOff' if parts[0] == 'Marched' else 'AlphaTestGreater'], defines


# ---- Decals (fork B: world space and flow maps) ----

#: the world-space decals' maps, by the UV pair their routes ask for (graphs/vfx/decal_world.slang).
DECAL_ROUTED = ('color', 'dissolve', 'distortion', 'distortion2', 'emissive', 'noise1', 'noise2', 'normal', 'roughness',
                'shape', 'swipe')


def decal_world_defines(slot: dict) -> list:
    """The interpolant of the box's turn, and no UV set for a map the slot lacks, so that none
    takes another's route."""
    has = {DECAL_PAIRS[t] for t in slot['retail'][0]['textures'] if t in DECAL_PAIRS}
    return ['D4_VFX_WORLD_AT=2'] + ['D4_VFX_PAIR_%s=-1' % n for n in DECAL_ROUTED if n not in has]


def _decal_world(slot: dict, lit: bool, maps: str, shape: str, mask: str, gradient: str = 'Gradient') -> tuple:
    r = slot['retail'][0]
    graph = 'VfxDecalWorld%s<VfxDecalMapsWorld%s, VfxDecalPainted<VfxDecalNoise%s, VfxDecalShape%s, VfxDecalColor%s, VfxDecalMask%s>>' % (
        '' if lit else 'Unlit', maps, 'Two' if 98 in r['textures'] else 'One', shape,
        'Mapped' if 11 in r['uvs'] else gradient, mask)
    root = ('vfx_decal_ps_main', [graph, 'AlphaTestGreater']) if lit else ('vfx_decal_forward_ps_main', [graph, 'AlphaTestOff'])
    return *root, decal_world_defines(slot)


decal_translator('vfx_decal_uber_lit_emissive_normal_roughness_worldSpace', frame='VfxDecalFrameTurned<1>')(
    lambda slot: _decal_world(slot, True, '', 'CutScaled', 'Swiped'))
decal_translator('vfx_decal_uber_lit_emissive_normal_roughness_worldSpace_distortion', frame='VfxDecalFrameTurned<1>')(
    lambda slot: _decal_world(slot, True, 'Shifted', 'Product', 'Grounded'))
decal_translator('GENERATED_vfx_decal_uber_lit_emissive_normal_roughness_worldSpaceFull_Default_Medium_Base_516464')(
    lambda slot: _decal_world(slot, True, 'Full', 'CutScaled', 'Swiped', 'GradientCorner'))
decal_translator('vfx_decal_uber_unlit_emissive_worldSpace', frame='VfxDecalFrameTurned<1>')(
    lambda slot: _decal_world(slot, False, 'Distorted<VfxDecalWorldDistortionOne>' if 105 in slot['retail'][0]['textures'] else '',
                              'Product', 'Swiped'))
decal_translator('vfx_decal_uber_unlit_emissive_worldSpace_2distortion', frame='VfxDecalFrameTurned<1>')(
    lambda slot: _decal_world(slot, False, 'Distorted<VfxDecalWorldDistortionTwo>', 'Product', 'Swiped'))

#: the decals along a flow map (graphs/vfx/decal_flow.slang): shader -> permutation -> the maps
#: it moves (the bits of VfxDecalFlows). The lit ones always move the glow and the roughness.
_DECAL_FLOWS = dict(dissolve=1, shape=2, noise=4, color=8, emissive=16, normal=32, roughness=64)
DECAL_FLOWS = {
    'vfx_decal_uber_lit_emissive_normal_roughness_worldSpace_flowmap': {
        6: 'dissolve shape emissive roughness', 8: 'emissive roughness', 30: 'dissolve shape emissive normal roughness',
        39: 'dissolve shape noise emissive normal roughness'},
    'vfx_decal_uber_unlit_emissive_flowmap': {
        16: '', 18: 'noise', 21: 'dissolve', 22: 'dissolve noise', 35: 'noise color', 67: 'noise emissive',
        78: 'dissolve shape noise emissive', 79: 'dissolve shape noise emissive'},
}


def _decal_flow(slot: dict):
    r = slot['retail'][0]
    moved = DECAL_FLOWS[params_key(slot)].get(r['perm'])
    if moved is None:
        return None
    bits, mapped = sum(_DECAL_FLOWS[n] for n in moved.split()), 'true' if 11 in r['uvs'] else 'false'
    if '_lit_' in params_key(slot):
        return 'vfx_decal_ps_main', ['VfxDecalFlowWorld<%d, %s>' % (bits, mapped), 'AlphaTestGreater'], decal_world_defines(slot)
    noise = 'Two' if 98 in r['textures'] else 'One'
    return 'vfx_decal_forward_ps_main', ['VfxDecalFlowUnlit<%d, VfxDecalNoise%s, %s>' % (bits, noise, mapped), 'AlphaTestOff']


decal_translator('vfx_decal_uber_lit_emissive_normal_roughness_worldSpace_flowmap', frame='VfxDecalFrameTurned<1>')(_decal_flow)
decal_translator('vfx_decal_uber_unlit_emissive_flowmap')(_decal_flow)
decal_translator('vfx_decal_uber_lit_emissive_normal_roughness_worldSpace_flowmap_parallax', frame='VfxDecalFrameTurned<2>')(
    lambda slot: ('vfx_decal_ps_main', ['VfxDecalFlowSunk', 'AlphaTestGreater'], ['D4_VFX_WORLD_AT=2']))
decal_translator('vfx_decal_flowMap_lit_normal_environment')(lambda slot: (
    'vfx_decal_ps_main', ['VfxDecalDrifting<VfxDecalDriftNoise%s>' % ('Two' if 98 in slot['retail'][0]['textures'] else 'One'),
                          'AlphaTestOff']))


# ---- Decals (fork C: uniques, old particles and trails) ----
# The trails laid on the ground (graphs/vfx/decal_trail.slang): the forward trail's vertex pairs
# and sets by permutation (_VFX_TRAIL_VS_PAIRS, _VFX_TRAIL_UV_SETS), and a normal map's.

@vertex_translator('vfx_ropeOrTrail_uber_decalTrail', 'vfx_ropeOrTrail_uber_decalTrail_unlit')
def _decal_trail_vs(slot):
    if slot['retail'][0]['perm'] not in (0, 1, 3, 6, 7):
        return None
    root = 'vfx_trail_vs_main' if params_key(slot).endswith('_unlit') else 'vfx_rope_vs_main'
    return root, [_forward_trail_uvs(slot)]


#: The normal map's (per-meter, base) sets by permutation (5: the world-space form's).
_DECAL_TRAIL_NORMAL_SETS = {0: (2, 0), 1: (2, 1), 3: (2, 0), 5: (2, 0), 6: (2, 1), 7: (2, 1)}


def _decal_trail_graph(slot: dict, name: str) -> str:
    perm = slot['retail'][0]['perm']
    return '%s<%s, %s, %s>' % (name, 'VfxNoiseTwo' if perm & 4 else 'VfxNoiseOne',
                               'VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff',
                               'VfxDecalTrailColorGradient' if perm & 1 else 'VfxDecalTrailColorMapped')


def _decal_trail_ps(slot):
    perm = slot['retail'][0]['perm']
    if perm not in _DECAL_TRAIL_NORMAL_SETS:
        return None
    defines = _pair_defines(_VFX_TRAIL_UV_SETS[perm] | {'normal': _DECAL_TRAIL_NORMAL_SETS[perm]})
    if params_key(slot).endswith('_unlit'):
        return 'vfx_forward_ps_main', [_decal_trail_graph(slot, 'VfxDecalTrailUnlit'), alpha_test(slot)], defines
    return 'vfx_decal_surface_ps_main', [_decal_trail_graph(slot, 'VfxDecalTrail'), alpha_test(slot)], defines


DECAL_TRANSLATORS['vfx_ropeOrTrail_uber_decalTrail'] = _decal_trail_ps
DECAL_TRANSLATORS['vfx_ropeOrTrail_uber_decalTrail_unlit'] = _decal_trail_ps


_VFX_TRAIL_VS_PAIRS[5] = _VFX_TRAIL_VS_PAIRS[3]


@vertex_translator('vfx_ropeOrTrail_uber_decalTrail_worldSpace_unlit')
def _decal_trail_world_vs(slot):
    pairs = _VFX_TRAIL_VS_PAIRS[slot['retail'][0]['perm']].split()
    return 'vfx_rope_vs_main', ['VfxRopeWorldUvs<%s, %d>' % (_forward_trail_uvs(slot), 8 + len(pairs) // 2)]


def _decal_trail_world_ps(slot):
    """The object's turn follows the pairs; a map's world transform is its base set's."""
    perm = slot['retail'][0]['perm']
    codes = _VFX_TRAIL_VS_PAIRS[perm].split()
    sets = _VFX_TRAIL_UV_SETS[perm] | {'normal': _DECAL_TRAIL_NORMAL_SETS[perm]}
    defines = _pair_defines(sets) + ['D4_VFX_WORLD_AT=%d' % (8 + len(codes) // 2), 'D4_S_gradientSampler=s4'] + [
        'D4_VFX_WORLD_%s=%d' % (name, int(codes[sets[name][1]].rstrip('p')))
        for name in ('noise1', 'noise2', 'dissolve', 'normal')]
    graph = 'VfxDecalTrailWorld<VfxNoiseTwo, %s, VfxTrailWorldColorGradient>' % (
        'VfxRopeDistortionMapped' if perm & 2 else 'VfxRopeDistortionOff')
    return 'vfx_decal_surface_ps_main', [graph, alpha_test(slot)], defines


DECAL_TRANSLATORS['vfx_ropeOrTrail_uber_decalTrail_worldSpace_unlit'] = _decal_trail_world_ps

#: The scars trails leave (graphs/vfx/decal_trail_parallax.slang): one program packs the surface
#: maps' sets and the shape's.
_DECAL_SCARS = {'vfx_ropeOrTrail_uber_decalTrail_parallax_mid': 'VfxDecalTrailColored',
                'vfx_ropeOrTrail_uber_decalTrail_parallax_normalAOOnly_mid': 'VfxDecalTrailBare'}
vertex_translator(*_DECAL_SCARS)(
    lambda slot: ('vfx_rope_vs_main', ['VfxRopeUvs<4, %d, 0, 0>' % sum(c << (4 * j) for j, c in enumerate((0, 1, 2, 3)))]))


def _decal_scar_ps(slot):
    graph = 'VfxDecalTrailScar<%s, %s>' % ('VfxDecalTrailSunk' if 1 in slot['retail'][0]['textures'] else 'VfxDecalTrailFlat',
                                           _DECAL_SCARS[params_key(slot)])
    return 'vfx_decal_surface_ps_main', [graph, alpha_test(slot)], _pair_defines(dict(color=(1, 0), shape=(3, 2)))


DECAL_TRANSLATORS.update(dict.fromkeys(_DECAL_SCARS, _decal_scar_ps))

# The meshes laid over the scene (graphs/vfx/decal_surface.slang), drawn from the instance stream.
vertex_translator('vfx_actor_weaponTrail_grounded')(
    lambda slot: ('instanced_vs_main', ['VfxActorListUvs<VfxActorInstance, VfxFresnelNone, %d, %d, %d>'
                                        % _wind_pairs('0 1 2 3 4 5'), normal_frame(slot)]))
DECAL_TRANSLATORS['vfx_actor_weaponTrail_grounded'] = lambda slot: (
    'vfx_decal_surface_ps_main', ['VfxDecalWeaponTrail', alpha_test(slot)],
    ['D4_VFX_PAIR_swipe=%d' % slot['retail'][0]['uvs'].index(14)])
vertex_translator('scene_def_gdeca_basic')(
    lambda slot: ('instanced_vs_main', ['VfxDecalSceneUvs', normal_frame(slot)]))
DECAL_TRANSLATORS['scene_def_gdeca_basic'] = lambda slot: (
    'vfx_decal_surface_ps_main', ['VfxDecalScene', alpha_test(slot)])

#: The unique box decals (graphs/vfx/decal_unique.slang): the graph, and the registers of the
#: samplers and sets the manifest's names leave out.
for _shader, (_graph, _defines) in {
    'vfx_decal_unique_interactives_emisControl': ('VfxDecalInteractivesGlowing', lambda r: []),
    'vfx_decal_unique_interactives_emisControl_stroke':
        ('VfxDecalInteractivesStroked', lambda r: ['D4_S_pass3=s%d' % r['samplers'].index(3)]),
    'vfx_decal_unique_interactives_nonSDF': ('VfxDecalInteractivesAnywhere', lambda r: []),
    'vfx_decal_unique_normalAOOnly': ('VfxDecalScar', lambda r: ['D4_VFX_PAIR_swipe=%d' % r['uvs'].index(14)]),
    'decal_particle_footStep_residual_liquid': ('VfxDecalFootstep', lambda r: []),
}.items():
    decal_translator(_shader)((lambda g, d: lambda slot: (
        'vfx_decal_ps_main', [g, alpha_test(slot)], d(slot['retail'][0])))(_graph, _defines))
decal_translator('effectDecal_normalColorRoughAOEmis_pbr')(lambda slot: (
    'vfx_decal_ps_main', ['VfxDecalPulsing', alpha_test(slot)],
    ['D4_VFX_PAIR_detailNormal=%d' % slot['retail'][0]['uvs'].index(212)]))
decal_translator('vfx_hollow_goop_liquid_proc_decal', frame='VfxDecalFramePhased')(lambda slot: (
    'vfx_decal_ps_main', ['VfxDecalGoop', alpha_test(slot)],
    ['D4_S_vfxNoiseSampler=s%d' % slot['retail'][0]['samplers'].index(3)]))
decal_translator('DEPRECATED_decal_AO_normalOnly')(lambda slot: (
    'vfx_decal_ended_ps_main', ['VfxDecalScarOld', alpha_test(slot)],
    ['D4_VFX_PAIR_swipe=%d' % slot['retail'][0]['uvs'].index(14)]))

#: The old decal particles (graphs/vfx/decal_particle.slang): the graph, and the maps whose
#: textures stand for others in the later decals.
for _shader, (_graph, _maps) in {
    'decalParticle_add': ('VfxDecalParticleAdd', {'shape': 108}),
    'decalParticle_blend_am2x_cGrad_aMorphMask':
        ('VfxDecalParticleMorph<VfxDecalExposureCompensated>', {'noise1': 12, 'shape': 108, 'shapeAlt': 109, 'noise2': 14}),
    'decalParticle_blend_am2x_cGrad_aMorphMask_noLight':
        ('VfxDecalParticleMorph<VfxDecalExposurePlain>', {'noise1': 12, 'shape': 108, 'shapeAlt': 109, 'noise2': 14}),
    'decalParticle_blend_am2x_cGrad_uvDist_aMask':
        ('VfxDecalParticleMasked', {'noise1': 12, 'shape': 108, 'noise2': 14}),
}.items():
    decal_translator(_shader)((lambda g, maps: lambda slot: (
        'vfx_decal_forward_ended_ps_main', [g, alpha_test(slot)],
        ['D4_VFX_PAIR_%s=%d' % (n, slot['retail'][0]['uvs'].index(t)) for n, t in maps.items()]))(_graph, _maps))


@decal_translator('decalParticle_blend_uber')
def _decal_particle_uber(slot: dict):
    textures = slot['retail'][0]['textures']
    return 'vfx_decal_forward_ended_ps_main', ['VfxDecalParticleUber<%s, %s>' % (
        'VfxDecalMapsDriven<true>' if 105 in textures else 'VfxDecalMapsStill',
        'VfxDecalNoiseTwo' if 98 in textures else 'VfxDecalNoiseOne'), alpha_test(slot)]
