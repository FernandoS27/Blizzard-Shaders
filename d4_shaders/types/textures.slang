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

implementing d4_shaders;
using namespace diablo4;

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
#ifndef D4_T_tex86
#define D4_T_tex86 t0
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
#ifndef D4_T_tex151
#define D4_T_tex151 t0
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
D4_NEUTRAL_ROLE(86)
D4_NEUTRAL_ROLE(89)
D4_NEUTRAL_ROLE(104)
D4_NEUTRAL_ROLE(108)
D4_NEUTRAL_ROLE(112)
D4_NEUTRAL_ROLE(116)
D4_NEUTRAL_ROLE(120)
D4_NEUTRAL_ROLE(144)
D4_NEUTRAL_ROLE(151)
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
#ifndef D4_T_tex54
#define D4_T_tex54 t0
#endif
#ifndef D4_T_tex56
#define D4_T_tex56 t0
#endif
#ifndef D4_T_tex87
#define D4_T_tex87 t0
#endif
#ifndef D4_T_tex88
#define D4_T_tex88 t0
#endif
#ifndef D4_T_tex94
#define D4_T_tex94 t0
#endif
#ifndef D4_T_tex106
#define D4_T_tex106 t0
#endif
#ifndef D4_T_tex145
#define D4_T_tex145 t0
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
#ifndef D4_T_tex212
#define D4_T_tex212 t0
#endif
#ifndef D4_T_tex213
#define D4_T_tex213 t0
#endif
#ifndef D4_T_tex214
#define D4_T_tex214 t0
#endif
#ifndef D4_T_tex218
#define D4_T_tex218 t0
#endif
#ifndef D4_T_tex219
#define D4_T_tex219 t0
#endif
#ifndef D4_T_tex220
#define D4_T_tex220 t0
#endif
D4_NEUTRAL_ROLE(46)
D4_NEUTRAL_ROLE(49)
D4_NEUTRAL_ROLE(54)
D4_NEUTRAL_ROLE(56)
D4_NEUTRAL_ROLE(87)
D4_NEUTRAL_ROLE(88)
D4_NEUTRAL_ROLE(94)
D4_NEUTRAL_ROLE(106)
D4_NEUTRAL_ROLE(145)
D4_NEUTRAL_ROLE(160)
D4_NEUTRAL_ROLE(161)
D4_NEUTRAL_ROLE(201)
D4_NEUTRAL_ROLE(212)
D4_NEUTRAL_ROLE(213)
D4_NEUTRAL_ROLE(214)
D4_NEUTRAL_ROLE(218)
D4_NEUTRAL_ROLE(219)
D4_NEUTRAL_ROLE(220)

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
