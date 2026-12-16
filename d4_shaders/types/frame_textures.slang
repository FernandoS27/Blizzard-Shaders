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

implementing d4_shaders;
using namespace diablo4;
// slangc loses scene's members from other files where a file opens it twice, as
// this one does under #if.
using namespace diablo4::scene;

#ifdef D4_VK_BINDINGS
#define D4_PASS_TEXTURE(type, id) \
    [[vk::binding(D4_VK_T_pass##id, 1)]] type<float4> pass##id : register(D4_T_pass##id);
#define D4_PASS_SAMPLER(type, n) \
    [[vk::binding(D4_VK_S_pass##n, 2)]] type passSampler##n : register(D4_S_pass##n);
#else
#define D4_PASS_TEXTURE(type, id) \
    type<float4> pass##id : register(D4_T_pass##id);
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
#ifndef D4_T_pass22
#define D4_T_pass22 t0
#endif
#ifndef D4_T_pass39
#define D4_T_pass39 t0
#endif
#ifndef D4_T_pass40
#define D4_T_pass40 t0
#endif
#ifndef D4_T_pass142
#define D4_T_pass142 t0
#endif
#ifndef D4_T_pass143
#define D4_T_pass143 t0
#endif
#ifndef D4_T_pass238
#define D4_T_pass238 t0
#endif
#ifndef D4_T_pass239
#define D4_T_pass239 t0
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
D4_PASS_TEXTURE(Texture2D, 15)
/// DisplayMap's colour table, a 3D lookup.
D4_PASS_TEXTURE(Texture3D, 16)
D4_PASS_TEXTURE(Texture2D, 17)
D4_PASS_TEXTURE(Texture2D, 19)
D4_PASS_TEXTURE(Texture2D, 22)
D4_PASS_TEXTURE(Texture2D, 39)
D4_PASS_TEXTURE(Texture2D, 40)
D4_PASS_TEXTURE(Texture2D, 142)
D4_PASS_TEXTURE(Texture2D, 143)
D4_PASS_TEXTURE(Texture2D, 238)
D4_PASS_TEXTURE(Texture2D, 239)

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
