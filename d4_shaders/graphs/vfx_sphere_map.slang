// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_gbuffer_sphereMap_lit_pbr` (P31): the rogue arrow's tested tail
// (vfx_rogue_arrow.slang) under a colour read from a sphere map (texture 4) by the view
// reflected about the normal map's view normal, and a glow without the fresnel.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_VFX_PAIR_normal
#define D4_VFX_PAIR_normal 0
#endif
#ifndef D4_VFX_PAIR_roughness
#define D4_VFX_PAIR_roughness 0
#endif
#ifndef D4_VFX_PAIR_ao
#define D4_VFX_PAIR_ao 0
#endif
#ifndef D4_VFX_PAIR_metal
#define D4_VFX_PAIR_metal 0
#endif
#ifndef D4_VFX_PAIR_dissolve
#define D4_VFX_PAIR_dissolve 0
#endif

#ifndef D4_T_tex4
#define D4_T_tex4 t0
#endif
/// The sphere map.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex4, 1)]]
#endif
Texture2D<float4> tex4 : register(D4_T_tex4);

public struct VfxSphereMap : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 n = unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        float4 tg = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tg.xyz) * tg.w;
        float3 viewNormal = mul(n, float3x3(tg.xyz, bitangent, i.viewNormal()));
        float3 viewPos = i.viewPosition();
        float3 q = viewPos * rsqrt(dot(-viewPos, -viewPos));
        float3 e = rsqrt(dot(q, q)) * q;
        float3 m = rsqrt(dot(viewNormal, viewNormal)) * viewNormal;
        float3 r = e - (dot(e, m) * 2.0) * m;
        float k = 0.5 / sqrt((r.x * r.x + r.y * r.y) + (r.z + 1.0) * (r.z + 1.0));
        float3 color = sampleMap(tex4, float2(r.x * k + 0.5, 0.5 - r.y * k)).xyz;

        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float d = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        return vfxDissolvedSurface(i, recolored, d, vfxEmissiveMask(i, VfxActorVertex.values(i)),
                                   sampleMap(roughness, vfxPair(i, D4_VFX_PAIR_roughness)).x,
                                   sampleMap(metal, vfxPair(i, D4_VFX_PAIR_metal)).x,
                                   sampleMap(ao, vfxPair(i, D4_VFX_PAIR_ao)).x, n);
    }
};
