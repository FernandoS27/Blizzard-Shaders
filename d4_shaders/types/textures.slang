// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The textures a program reads, by role. A program's t-registers are its pass's
// texture slots in order, and a slot's register differs from program to program,
// so for a slot the mapper defines each role's register from the slot's texture
// list (`retail[].textures` in d4_perms/) and the role of each material slot id
// (tools/d4_shaders_cfg.py `TEXTURE_ROLES`):
//     D4_T_albedo=t2  D4_T_normal=t5 ...
// A role the slot does not bind reads t0, so a root that samples the wrong role
// differs in behaviour, not in declarations.
//
// Samplers are the engine's table, bound by register: s0 is the material
// sampler and s1 the point sampler the blue noise is read with.
//
// The engine build for Vulkan and WebGPU (D4_VK_BINDINGS) gives every role its
// binding in set 1 (textures) / set 2 (samplers) as D4_VK_T_<role> /
// D4_VK_S_<role> (tools/d4_flakes.py): slangc's WGSL ignores register spaces.

#include "prelude.slangh"

#ifdef D4_VK_BINDINGS
#define D4_ROLE(role) \
    [[vk::binding(D4_VK_T_##role, 1)]] Texture2D<float4> role : register(D4_T_##role);
#else
#define D4_ROLE(role) \
    Texture2D<float4> role : register(D4_T_##role);
#endif

#ifndef D4_T_blueNoise
#define D4_T_blueNoise t0
#endif
#ifndef D4_T_albedo
#define D4_T_albedo t0
#endif
#ifndef D4_T_normal
#define D4_T_normal t0
#endif
#ifndef D4_T_roughness
#define D4_T_roughness t0
#endif
#ifndef D4_T_metal
#define D4_T_metal t0
#endif
#ifndef D4_T_ao
#define D4_T_ao t0
#endif
#ifndef D4_T_worldDye
#define D4_T_worldDye t0
#endif
#ifndef D4_T_worldDyeMask
#define D4_T_worldDyeMask t0
#endif

/// The engine's 64² blue noise, tiled over the screen.
D4_ROLE(blueNoise)
D4_ROLE(albedo)
/// Tangent-space xy, 0..1; z is rebuilt.
D4_ROLE(normal)
D4_ROLE(roughness)
D4_ROLE(metal)
D4_ROLE(ao)
/// The world dye: a colour map laid over the world's xy.
D4_ROLE(worldDye)
/// Where the world dye may show, in the material's second UV set.
D4_ROLE(worldDyeMask)

// Slot ids with one meaning in every program, named for it.
#ifndef D4_T_emissiveMaskMap
#define D4_T_emissiveMaskMap t0
#endif
#ifndef D4_T_exposureMap
#define D4_T_exposureMap t0
#endif
#ifndef D4_T_dyeMaskMap
#define D4_T_dyeMaskMap t0
#endif
#ifndef D4_T_dyeRampMap
#define D4_T_dyeRampMap t0
#endif
#ifndef D4_T_subsurfaceMaskMap
#define D4_T_subsurfaceMaskMap t0
#endif
#ifndef D4_T_detailNormalMap1
#define D4_T_detailNormalMap1 t0
#endif
#ifndef D4_T_detailNormalMap2
#define D4_T_detailNormalMap2 t0
#endif
#ifndef D4_T_detailNormalMap3
#define D4_T_detailNormalMap3 t0
#endif
#ifndef D4_T_detailRoughnessMap1
#define D4_T_detailRoughnessMap1 t0
#endif
#ifndef D4_T_detailRoughnessMap2
#define D4_T_detailRoughnessMap2 t0
#endif
#ifndef D4_T_detailRoughnessMap3
#define D4_T_detailRoughnessMap3 t0
#endif
#ifndef D4_T_flowMap
#define D4_T_flowMap t0
#endif
#ifndef D4_T_forceSimMap
#define D4_T_forceSimMap t0
#endif
/// Where the emission shows (86). A few graphs read another mask from this slot
/// (the celestial manes' nebula); their locals say which.
D4_ROLE(emissiveMaskMap)
/// The exposure: a 1x1 map, read at (0, 0) with `exposureSampler` (151).
D4_ROLE(exposureMap)
/// Where the dyes show (54).
D4_ROLE(dyeMaskMap)
/// The dye's ramp: x the ramp's value, y the dye's opacity (56).
D4_ROLE(dyeRampMap)
/// Where the skin is subsurface rather than plain (145).
D4_ROLE(subsurfaceMaskMap)
/// The three detail sets' normal maps (212, 213, 214) and roughness maps (218,
/// 219, 220), tangent-space xy and a signed roughness offset.
D4_ROLE(detailNormalMap1)
D4_ROLE(detailNormalMap2)
D4_ROLE(detailNormalMap3)
D4_ROLE(detailRoughnessMap1)
D4_ROLE(detailRoughnessMap2)
D4_ROLE(detailRoughnessMap3)
/// A flow direction in xy, 0..1 for -1..1 (88): the cloth's, hair's and anisotropic
/// props' grain, and the blood's run.
D4_ROLE(flowMap)
/// The force sim projected over the world: its push in xy, as CBOther 46-49 project
/// it (191).
D4_ROLE(forceSimMap)

// Slot ids whose meaning is the graph's own (the mapper's neutral roles).
#ifdef D4_VK_BINDINGS
#define D4_NEUTRAL_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_NEUTRAL_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex11
#define D4_T_tex11 t0
#endif
#ifndef D4_T_tex19
#define D4_T_tex19 t0
#endif
#ifndef D4_T_tex47
#define D4_T_tex47 t0
#endif
#ifndef D4_T_tex89
#define D4_T_tex89 t0
#endif
#ifndef D4_T_tex104
#define D4_T_tex104 t0
#endif
#ifndef D4_T_tex108
#define D4_T_tex108 t0
#endif
#ifndef D4_T_tex112
#define D4_T_tex112 t0
#endif
#ifndef D4_T_tex116
#define D4_T_tex116 t0
#endif
#ifndef D4_T_tex120
#define D4_T_tex120 t0
#endif
#ifndef D4_T_tex144
#define D4_T_tex144 t0
#endif
#ifndef D4_T_tex154
#define D4_T_tex154 t0
#endif
#ifndef D4_T_tex155
#define D4_T_tex155 t0
#endif
#ifndef D4_T_tex156
#define D4_T_tex156 t0
#endif
#ifndef D4_T_tex157
#define D4_T_tex157 t0
#endif
#ifndef D4_T_tex159
#define D4_T_tex159 t0
#endif
#ifndef D4_T_tex231
#define D4_T_tex231 t0
#endif
#ifndef D4_T_tex12
#define D4_T_tex12 t0
#endif
#ifndef D4_T_tex13
#define D4_T_tex13 t0
#endif
#ifndef D4_T_tex48
#define D4_T_tex48 t0
#endif
#ifndef D4_T_tex97
#define D4_T_tex97 t0
#endif
#ifndef D4_T_tex113
#define D4_T_tex113 t0
#endif
D4_NEUTRAL_ROLE(12)
D4_NEUTRAL_ROLE(13)
D4_NEUTRAL_ROLE(48)
D4_NEUTRAL_ROLE(97)
D4_NEUTRAL_ROLE(113)
D4_NEUTRAL_ROLE(11)
D4_NEUTRAL_ROLE(19)
D4_NEUTRAL_ROLE(47)
D4_NEUTRAL_ROLE(89)
D4_NEUTRAL_ROLE(104)
D4_NEUTRAL_ROLE(108)
D4_NEUTRAL_ROLE(112)
D4_NEUTRAL_ROLE(116)
D4_NEUTRAL_ROLE(120)
D4_NEUTRAL_ROLE(144)
D4_NEUTRAL_ROLE(154)
D4_NEUTRAL_ROLE(155)
D4_NEUTRAL_ROLE(156)
D4_NEUTRAL_ROLE(157)
D4_NEUTRAL_ROLE(159)
D4_NEUTRAL_ROLE(231)

// The character programs' neutral roles.
#ifndef D4_T_tex46
#define D4_T_tex46 t0
#endif
#ifndef D4_T_tex49
#define D4_T_tex49 t0
#endif
#ifndef D4_T_tex87
#define D4_T_tex87 t0
#endif
#ifndef D4_T_tex94
#define D4_T_tex94 t0
#endif
#ifndef D4_T_tex106
#define D4_T_tex106 t0
#endif
#ifndef D4_T_tex160
#define D4_T_tex160 t0
#endif
#ifndef D4_T_tex161
#define D4_T_tex161 t0
#endif
#ifndef D4_T_tex201
#define D4_T_tex201 t0
#endif
D4_NEUTRAL_ROLE(46)
D4_NEUTRAL_ROLE(49)
D4_NEUTRAL_ROLE(87)
D4_NEUTRAL_ROLE(94)
D4_NEUTRAL_ROLE(106)
D4_NEUTRAL_ROLE(160)
D4_NEUTRAL_ROLE(161)
D4_NEUTRAL_ROLE(201)

// A program's samplers sit in an order of its own (the material sampler is s1
// in some), so a translator whose graph's differ from s0 and s1 defines them:
//     D4_S_material=s1  D4_S_point=s3  D4_S_<role>=s2
// (a graph's own sampler is declared in its file, `register(D4_S_<role>)` with a
// default: an __include'd file sees none of another's macros).
#ifndef D4_S_material
#define D4_S_material s0
#endif
#ifndef D4_S_point
#define D4_S_point s1
#endif

#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_material, 2)]]
#endif
SamplerState d4Sampler0 : register(D4_S_material);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_point, 2)]]
#endif
SamplerState d4Sampler1 : register(D4_S_point);

// ---- The textures a family's graphs read, under the graph file that reads them ----

// graphs/actor/hair/strands
#ifndef D4_T_tex93
#define D4_T_tex93 t0
#endif
#ifndef D4_T_tex96
#define D4_T_tex96 t0
#endif
// The strands' gradient, root to tip (96), and `_2uv`'s mask between its two colour
// sets (93).
D4_NEUTRAL_ROLE(93)
D4_NEUTRAL_ROLE(96)

// graphs/actor/hero/blood
#ifndef D4_T_tex15
#define D4_T_tex15 t0
#endif
#ifndef D4_T_tex51
#define D4_T_tex51 t0
#endif
// The blood layer's colour (15) and normal (51).
D4_NEUTRAL_ROLE(15)
D4_NEUTRAL_ROLE(51)

// graphs/actor/hero/crystal
#ifndef D4_T_tex203
#define D4_T_tex203 t0
#endif
// The sparkles' parallax layer (203); the sparkles themselves are 202's.
D4_NEUTRAL_ROLE(203)

// graphs/actor/hero/surface
#ifndef D4_T_tex105
#define D4_T_tex105 t0
#endif
#ifndef D4_T_tex107
#define D4_T_tex107 t0
#endif
#ifndef D4_T_tex202
#define D4_T_tex202 t0
#endif
// The parallax layer's maps: its distortion (105), its gradient (107) and its bump (202).
D4_NEUTRAL_ROLE(105)
D4_NEUTRAL_ROLE(107)
D4_NEUTRAL_ROLE(202)

// graphs/actor/hero/hollow
#ifndef D4_T_tex117
#define D4_T_tex117 t0
#endif
#ifndef D4_T_tex221
#define D4_T_tex221 t0
#endif
// The swipe's mask (221) and the layer's metal (117); its albedo, normal and roughness
// are 13, 48 and 113, its emissive mask 202, the distortion 105.
D4_NEUTRAL_ROLE(117)
D4_NEUTRAL_ROLE(221)

// graphs/actor/hero/skin
#ifndef D4_T_tex228
#define D4_T_tex228 t0
#endif
#ifndef D4_T_tex230
#define D4_T_tex230 t0
#endif
// The skin's mask (228: x where the tone covers, y the tone's place on its ramp, z the
// glow and metal's) and the body art (230, its alpha the coverage).
D4_NEUTRAL_ROLE(228)
D4_NEUTRAL_ROLE(230)

// graphs/actor/hero/vfx
#ifndef D4_T_tex197
#define D4_T_tex197 t0
#endif
#ifndef D4_T_tex198
#define D4_T_tex198 t0
#endif
// The layer's two noises (197, 198).
D4_NEUTRAL_ROLE(197)
D4_NEUTRAL_ROLE(198)

// graphs/actor/hero/water
#ifndef D4_T_tex50
#define D4_T_tex50 t0
#endif
// The water normal map (50).
D4_NEUTRAL_ROLE(50)

// graphs/actor/igc/pbr
#ifndef D4_T_tex52
#define D4_T_tex52 t0
#endif
// The procedural blood's normal map (its flow map is 12; 45 masks the normal map 49).
D4_NEUTRAL_ROLE(52)

// graphs/actor/igc/fx_rnd
#ifndef D4_T_tex121
#define D4_T_tex121 t0
#endif
// The AO the scalar map swaps in.
D4_NEUTRAL_ROLE(121)

// graphs/actor/igc/subsurface
#ifndef D4_T_tex216
#define D4_T_tex216 t0
#endif
#ifndef D4_T_tex217
#define D4_T_tex217 t0
#endif
// The second and third scalar maps (the first is 45).
D4_NEUTRAL_ROLE(216)
D4_NEUTRAL_ROLE(217)

// graphs/actor/monster/overlay
#ifndef D4_T_tex115
#define D4_T_tex115 t0
#endif
// The overlay's roughness (115).
D4_NEUTRAL_ROLE(115)

// graphs/actor/mount/color_noise
#ifndef D4_T_tex10
#define D4_T_tex10 t0
#endif
// The noise's distortion map (10).
D4_NEUTRAL_ROLE(10)

// graphs/actor/mount/iridescent
#ifndef D4_T_tex103
#define D4_T_tex103 t0
#endif
// The iridescence's mask (103).
D4_NEUTRAL_ROLE(103)

// graphs/actor/companion/pet_ruler
#ifndef D4_T_tex204
#define D4_T_tex204 t0
#endif
// The veil's mask and distortion (204).
D4_NEUTRAL_ROLE(204)

// graphs/actor/boss/world_boss_rock
#ifndef D4_T_tex118
#define D4_T_tex118 t0
#endif
#ifndef D4_T_tex119
#define D4_T_tex119 t0
#endif
#ifndef D4_T_tex122
#define D4_T_tex122 t0
#endif
#ifndef D4_T_tex123
#define D4_T_tex123 t0
#endif
// The rock layers' metal (118, 119) and AO (122, 123) maps; their albedo, normal and
// roughness are 15, 49 and 114 for the first layer, 17, 50 and 115 for the second.
D4_NEUTRAL_ROLE(118)
D4_NEUTRAL_ROLE(119)
D4_NEUTRAL_ROLE(122)
D4_NEUTRAL_ROLE(123)

// graphs/env/emissive/emissive
#ifndef D4_T_tex14
#define D4_T_tex14 t0
#endif
// Material slot 14: where the mult-mask darkening is squared.
D4_NEUTRAL_ROLE(14)

// graphs/env/character/eye
#ifndef D4_T_tex44
#define D4_T_tex44 t0
#endif
// The iris's colour ramp (44); its emission mask is 109, the world dye's mask's slot.
D4_NEUTRAL_ROLE(44)

// graphs/env/prop/fish
#ifndef D4_T_tex90
#define D4_T_tex90 t0
#endif
#ifndef D4_T_tex92
#define D4_T_tex92 t0
#endif
/// The fish types' colour ramps (type 2 and type 0; type 1's is tex91).
D4_NEUTRAL_ROLE(90)
D4_NEUTRAL_ROLE(92)

// graphs/env/character/hero_eye
#ifndef D4_T_tex233
#define D4_T_tex233 t0
#endif
// The iris's emission mask (233).
D4_NEUTRAL_ROLE(233)

// graphs/env/layered/three
#ifndef D4_T_tex114
#define D4_T_tex114 t0
#endif
/// The third layer's roughness.
D4_NEUTRAL_ROLE(114)

// graphs/env/layered/world_blend
#ifndef D4_T_tex16
#define D4_T_tex16 t0
#endif
/// The skittering element's mask.
D4_NEUTRAL_ROLE(16)

// graphs/env/scene/procgen_firechain
#ifndef D4_T_tex193
#define D4_T_tex193 t0
#endif
#ifndef D4_T_tex199
#define D4_T_tex199 t0
#endif
// Material slots 193 and 199: the fire's colour ramp and its warp.
D4_NEUTRAL_ROLE(193)
D4_NEUTRAL_ROLE(199)

// graphs/env/prop/tornado
#ifndef D4_T_tex42
#define D4_T_tex42 t0
#endif
// Material slot 42: the tornado dissolve's map.
D4_NEUTRAL_ROLE(42)

// graphs/vertex/actor/motion
#ifndef D4_T_tex45
#define D4_T_tex45 t0
#endif
#ifndef D4_T_tex98
#define D4_T_tex98 t0
#endif
#ifndef D4_T_tex99
#define D4_T_tex99 t0
#endif
#ifndef D4_T_tex100
#define D4_T_tex100 t0
#endif
#ifndef D4_T_tex149
#define D4_T_tex149 t0
#endif
// The vertex rig's textures [inferred from their reads]: 149 holds a pivot a
// level (xyz) and its phase (w), one row a level read across by uv1.x; 45's
// height sizes those rows; 98 is the erratic rig's second noise. 100 is the
// pivot movement's noise, and with 99 the directional noise's.
D4_NEUTRAL_ROLE(45)
D4_NEUTRAL_ROLE(149)
D4_NEUTRAL_ROLE(98)
D4_NEUTRAL_ROLE(100)
D4_NEUTRAL_ROLE(99)

// graphs/vertex/wind_noise
#ifndef D4_T_tex43
#define D4_T_tex43 t0
#endif
// Texture 43 [inferred from its reads]: the sub-objects' moves.
D4_NEUTRAL_ROLE(43)

// graphs/vertex/vat
#ifndef D4_T_tex150
#define D4_T_tex150 t0
#endif
// Texture 150, the rotation [inferred from its reads]; 149 is the vertex rig's
// role (graphs/vertex/actor/motion.slang), here the position.
D4_NEUTRAL_ROLE(150)

// graphs/vertex/vfx/tendrils
#ifndef D4_T_tex240
#define D4_T_tex240 t0
#endif
// Texture 240, the tendrils' seeds [inferred: four random numbers per texel].
D4_NEUTRAL_ROLE(240)

// graphs/vfx/actor
#ifndef D4_T_tex91
#define D4_T_tex91 t0
#endif
/// The damage remap's ramp, read by saturation and value.
D4_NEUTRAL_ROLE(91)

// graphs/vfx/sphere_map
#ifndef D4_T_tex4
#define D4_T_tex4 t0
#endif
/// The sphere map.
D4_NEUTRAL_ROLE(4)

// graphs/vfx/particle_ui
#ifndef D4_T_uiColorTable
#define D4_T_uiColorTable t0
#endif
/// Texture 232, the colour table the UI particles grade themselves through [inferred: the
/// frame's CLUT, which DisplayMap reads as pass texture 16]: a 3D lookup over
/// grading::clutCoordinate of a BT.2020 colour.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_uiColorTable, 1)]]
#endif
Texture3D<float4> uiColorTable : register(D4_T_uiColorTable);

// graphs/vfx/trail_world
#ifndef D4_T_navmeshMap
#define D4_T_navmeshMap t0
#endif
/// Texture 211, the navmesh seen from above [inferred: read at a point's world xy through
/// CBStatic 102..103, where Only Display On Navmesh Surfaces is on; bound with the pass's
/// textures, so the level's rather than the material's]: x where the ground is walkable.
D4_ROLE(navmeshMap)

// nodes/vertex/height_field
#ifndef D4_T_heightFieldMap
#define D4_T_heightFieldMap t0
#endif
/// Texture 140, a height field's heights [inferred: `vs_graph_terrain` raises its grid by it and
/// reads its patch's tile through CBOther 27; bound with the draw, so the level's rather than the
/// material's]: 16 bits over x (the high byte) and y, less 32768, and an opacity in w's high four.
D4_ROLE(heightFieldMap)
// graphs/vfx/actor_transparent
#ifndef D4_T_tex101
#define D4_T_tex101 t0
#endif
/// `actor_transparent_pbr`'s clip mask.
D4_NEUTRAL_ROLE(101)

// graphs/vfx/actor_mephisto_bubble
#ifndef D4_T_tex209
#define D4_T_tex209 t0
#endif
/// Texture 209, Mephisto's UDIM veins' height [inferred from its reads: it offsets their tiles'
/// UVs along the view and lights their tertiary veins].
D4_NEUTRAL_ROLE(209)
