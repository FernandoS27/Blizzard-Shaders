// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The textures a frame program reads, by the engine slot its pass binds there.
// As a material's, a frame program's t-registers are its pass's slots in order,
// so the mapper defines each slot's register from the slot's list
// (`retail[].textures` in d4_perms/):
//     D4_T_pass39=t4  D4_T_pass9=t5 ...
// What a slot holds is the pass's (slot 1 is the G-buffer's first target to a
// light and the scene to DisplayMap): a root names it where it reads it.
//
// The frame's samplers are the pass's, s0 up, bound by register.

#include "prelude.slangh"
// slangc loses scene's members from other files where a file opens it twice, as
// this one does under #if.
using namespace diablo4::scene;

#ifdef D4_VK_BINDINGS
#define D4_PASS_TEXTURE(type, id) \
    [[vk::binding(D4_VK_T_pass##id, 1)]] type<float4> pass##id : register(D4_T_pass##id);
#define D4_PASS_TEXTURE_AS(type, id, name) \
    [[vk::binding(D4_VK_T_pass##id, 1)]] type<float4> name : register(D4_T_pass##id);
#define D4_PASS_SAMPLER(type, n) \
    [[vk::binding(D4_VK_S_pass##n, 2)]] type passSampler##n : register(D4_S_pass##n);
#else
#define D4_PASS_TEXTURE(type, id) \
    type<float4> pass##id : register(D4_T_pass##id);
#define D4_PASS_TEXTURE_AS(type, id, name) \
    type<float4> name : register(D4_T_pass##id);
#define D4_PASS_SAMPLER(type, n) \
    type passSampler##n : register(D4_S_pass##n);
#endif

#ifndef D4_T_pass1
#define D4_T_pass1 t0
#endif
#ifndef D4_T_pass4
#define D4_T_pass4 t0
#endif
#ifndef D4_T_pass5
#define D4_T_pass5 t0
#endif
#ifndef D4_T_pass6
#define D4_T_pass6 t0
#endif
#ifndef D4_T_pass9
#define D4_T_pass9 t0
#endif
#ifndef D4_T_pass15
#define D4_T_pass15 t0
#endif
#ifndef D4_T_pass16
#define D4_T_pass16 t0
#endif
#ifndef D4_T_pass17
#define D4_T_pass17 t0
#endif
#ifndef D4_T_pass19
#define D4_T_pass19 t0
#endif
#ifndef D4_T_pass20
#define D4_T_pass20 t0
#endif
#ifndef D4_T_pass22
#define D4_T_pass22 t0
#endif
#ifndef D4_T_pass39
#define D4_T_pass39 t0
#endif
#ifndef D4_T_pass40
#define D4_T_pass40 t0
#endif
#ifndef D4_T_pass66
#define D4_T_pass66 t0
#endif
#ifndef D4_T_pass67
#define D4_T_pass67 t0
#endif
#ifndef D4_T_pass69
#define D4_T_pass69 t0
#endif
#ifndef D4_T_pass70
#define D4_T_pass70 t0
#endif
#ifndef D4_T_pass71
#define D4_T_pass71 t0
#endif
#ifndef D4_T_pass72
#define D4_T_pass72 t0
#endif
#ifndef D4_T_pass73
#define D4_T_pass73 t0
#endif
#ifndef D4_T_pass74
#define D4_T_pass74 t0
#endif
#ifndef D4_T_pass75
#define D4_T_pass75 t0
#endif
#ifndef D4_T_pass76
#define D4_T_pass76 t0
#endif
#ifndef D4_T_pass83
#define D4_T_pass83 t0
#endif
#ifndef D4_T_pass85
#define D4_T_pass85 t0
#endif
#ifndef D4_T_pass131
#define D4_T_pass131 t0
#endif
#ifndef D4_T_pass134
#define D4_T_pass134 t0
#endif
#ifndef D4_T_pass136
#define D4_T_pass136 t0
#endif
#ifndef D4_T_pass137
#define D4_T_pass137 t0
#endif
#ifndef D4_T_pass138
#define D4_T_pass138 t0
#endif
#ifndef D4_T_pass139
#define D4_T_pass139 t0
#endif
#ifndef D4_T_pass142
#define D4_T_pass142 t0
#endif
#ifndef D4_T_pass143
#define D4_T_pass143 t0
#endif
#ifndef D4_T_pass146
#define D4_T_pass146 t0
#endif
#ifndef D4_T_pass147
#define D4_T_pass147 t0
#endif
#ifndef D4_T_pass153
#define D4_T_pass153 t0
#endif
#ifndef D4_T_pass225
#define D4_T_pass225 t0
#endif
#ifndef D4_T_pass226
#define D4_T_pass226 t0
#endif
#ifndef D4_T_pass227
#define D4_T_pass227 t0
#endif
#ifndef D4_T_pass238
#define D4_T_pass238 t0
#endif
#ifndef D4_T_pass239
#define D4_T_pass239 t0
#endif
#ifndef D4_T_pass249
#define D4_T_pass249 t0
#endif
D4_PASS_TEXTURE(Texture2D, 1)
D4_PASS_TEXTURE(Texture2D, 4)
D4_PASS_TEXTURE(Texture2D, 5)
D4_PASS_TEXTURE(Texture2D, 6)
/// The probe's environment cube. Sample it at `scene::probeCoord(dir)`: the engine's
/// lone cubes are one-cube arrays on every backend, read at layer 0.
#ifdef D4_TARGET_FLAKES
D4_PASS_TEXTURE(TextureCubeArray, 9)
namespace diablo4::scene
{
public float4 probeCoord(float3 dir) { return float4(dir, 0.0); }
} // namespace diablo4::scene
#else
D4_PASS_TEXTURE(TextureCube, 9)
namespace diablo4::scene
{
public float3 probeCoord(float3 dir) { return dir; }
} // namespace diablo4::scene
#endif
/// Slot 9 to layer 18 (the water): the G-buffer's albedo after layer 22, and 131 its
/// normal decoded to view space, both copied at half size by "PostFX Refraction Copy"
/// (EffectRT 3 Refraction, 4 Floor Normal) [inferred: their binding to 9 and 131].
D4_PASS_TEXTURE_AS(Texture2D, 9, refraction)
D4_PASS_TEXTURE(Texture2D, 131)
D4_PASS_TEXTURE(Texture2D, 15)
/// DisplayMap's colour table, a 3D lookup.
D4_PASS_TEXTURE(Texture3D, 16)
D4_PASS_TEXTURE(Texture2D, 17)
D4_PASS_TEXTURE(Texture2D, 19)
/// The water's ripples: the heights of layer 5's particles (roots/vfx/ripple_ps.slang), drawn
/// from above around the view's focus point at the frame's start (scene::rippleField, one
/// 8-bit channel), which the water differences into a normal.
D4_PASS_TEXTURE(Texture2D, 20)
D4_PASS_TEXTURE(Texture2D, 22)
D4_PASS_TEXTURE(Texture2D, 39)
D4_PASS_TEXTURE(Texture2D, 40)
/// The lit particles' shadow maps: the sun's two cascades (66, 67), the spots'
/// (69..72) and the points' cubes (73..76).
D4_PASS_TEXTURE(Texture2D, 66)
D4_PASS_TEXTURE(Texture2D, 67)
D4_PASS_TEXTURE(Texture2D, 69)
D4_PASS_TEXTURE(Texture2D, 70)
D4_PASS_TEXTURE(Texture2D, 71)
D4_PASS_TEXTURE(Texture2D, 72)
D4_PASS_TEXTURE(TextureCube, 73)
D4_PASS_TEXTURE(TextureCube, 74)
D4_PASS_TEXTURE(TextureCube, 75)
D4_PASS_TEXTURE(TextureCube, 76)
/// The froxel fog volume.
D4_PASS_TEXTURE(Texture3D, 134)
/// What the lit particles also read: the clouds (142, 143, 238, 239) and the
/// shadowed directional lights' maps (153, 249).
D4_PASS_TEXTURE(Texture2D, 142)
D4_PASS_TEXTURE(Texture2D, 143)
D4_PASS_TEXTURE(Texture2D, 153)
/// Read beside the fog volume [inferred: fog].
D4_PASS_TEXTURE(Texture2D, 225)
D4_PASS_TEXTURE(Texture2D, 226)
D4_PASS_TEXTURE(Texture2D, 227)
D4_PASS_TEXTURE(Texture2D, 238)
D4_PASS_TEXTURE(Texture2D, 239)
D4_PASS_TEXTURE(Texture2D, 249)
/// What the lit trails' per-pixel lighting reads besides [inferred roles]: 83 the split
/// sum's table (as 19), 136..139 the shadowed spots' cookies; 85 the global reflection
/// cube, 146 and 147 the two local probes' (CBLights 718 + 10j, j < 742.x).
D4_PASS_TEXTURE(Texture2D, 83)
D4_PASS_TEXTURE(Texture2D, 136)
D4_PASS_TEXTURE(Texture2D, 137)
D4_PASS_TEXTURE(Texture2D, 138)
D4_PASS_TEXTURE(Texture2D, 139)
/// The probes' cubes, read at `scene::probeCoord` as 9 (pixellight::ProbeCube).
#ifdef D4_TARGET_FLAKES
D4_PASS_TEXTURE(TextureCubeArray, 85)
D4_PASS_TEXTURE(TextureCubeArray, 146)
D4_PASS_TEXTURE(TextureCubeArray, 147)
#else
D4_PASS_TEXTURE(TextureCube, 85)
D4_PASS_TEXTURE(TextureCube, 146)
D4_PASS_TEXTURE(TextureCube, 147)
#endif

#ifndef D4_S_pass0
#define D4_S_pass0 s0
#endif
#ifndef D4_S_pass1
#define D4_S_pass1 s1
#endif
#ifndef D4_S_pass2
#define D4_S_pass2 s2
#endif
#ifndef D4_S_pass3
#define D4_S_pass3 s3
#endif
#ifndef D4_S_pass4
#define D4_S_pass4 s4
#endif
D4_PASS_SAMPLER(SamplerState, 0)
D4_PASS_SAMPLER(SamplerState, 1)
D4_PASS_SAMPLER(SamplerState, 2)
D4_PASS_SAMPLER(SamplerState, 3)
D4_PASS_SAMPLER(SamplerState, 4)
