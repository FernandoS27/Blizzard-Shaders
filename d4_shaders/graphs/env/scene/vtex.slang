// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The terrain's virtual texture (nodes/env/virtual_texture's caches) beyond
// EnvBasicVtex: alone (`scene_def_gbuff_vtex`), and laid on by direction with
// its normal blended in tangent space (`*_def_gbuff_blenddir_vtex`).

#include "prelude.slangh"

namespace diablo4::env
{
/// The virtual texture at this pixel: the two mips around its UV's footprint
/// and how far between them it is.
struct VirtualMips
{
    VirtualTexel fine, coarse;
    float blend;
}

VirtualMips virtualMips(Interpolants i)
{
    float2 vtUv = saturate(mul(float2x4(appearance::virtualTextureU(), appearance::virtualTextureV()), float4(i.viewPosition(), 1.0)));
    float2 scaled = vtUv * appearance::virtualTexture().xy;
    float2 g = scene::gradientScale();
    float2 dx = g.x * ddxCoarse(scaled), dy = g.y * ddyCoarse(scaled);
    float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
    VirtualMips m;
    m.fine = virtualTexel(vtUv, trunc(lod));
    m.coarse = virtualTexel(vtUv, trunc(lod) + 1.0);
    m.blend = frac(lod);
    return m;
}
} // namespace diablo4::env

/// The occlusion map's set, under the virtual texture's.
struct VtexLayout
{
    static float2 ao(Interpolants i) { return i.texcoord7().xy; }
};

/// The virtual texture alone, its occlusion times an occlusion map's; its flag
/// bits ride in RT2.y below the metalness.
public struct EnvSceneVtex : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::VirtualMips m = env::virtualMips(i);
        float3 color = saturate(mat(EnvAlbedoBrightness) *
                                lerp(env::cacheAlbedo(m.fine.albedo()), env::cacheAlbedo(m.coarse.albedo()), m.blend));
        float3 vn = mul((float3x3)scene::view(), env::cacheNormal(lerp(m.fine.normal(), m.coarse.normal(), m.blend)));
        float3 tanView = viewToTangent(vn, i);
        float2 roughMetal = lerp(m.fine.roughMetal(), m.coarse.roughMetal(), m.blend);
        float2 flagsAo = lerp(m.fine.flagsAo(), m.coarse.flagsAo(), m.blend);
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(roughMetal.x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetalOver(boostedMetal(roughMetal.y), flagsAo.x);
        s.ao = sampleMap(ao, VtexLayout.ao(i)).x * flagsAo.y;
        s.normal = tangentToView(tanView, i);
        s.emission = 0.0;
        s.coverage = i.color0().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// EnvBasicVtex's blend, with the cache's normal (its projection's xy, z
/// 1 - r/2) blended into the map's in tangent space; where the draw has no
/// virtual texture (appearance::virtualTexture().w), the world-dyed surface alone.
public struct EnvBlendDirVtex : IGraph
{
    /// The cache's normal is stored 0..1 over -2..2.
    static const float kCacheNormalRange = 4.0;
    static const float kCacheNormalQuarter = 0.25;

    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        float3 n = unpackNormal(sampleMap(normal, at.albedo).xy);
        float facing = saturate((saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)),
                                              viewToWorld(tangentToView(n, i)))) + mat(EnvBlendBias)) * 2.0);
        float height = saturate(base.a * mat(EnvHeightMapIntensity1));
        float blend = saturate(saturate(saturate(facing - height) * mat(EnvBlendPower)));
        float3 c = env::dyedAlbedo(base.rgb, at.dyeMask, i);

        bool vtexOn = appearance::virtualTexture().w > 0.0;
        env::VirtualMips m = env::virtualMips(i);
        float3 vtColor = lerp(env::cacheAlbedo(m.fine.albedo()), env::cacheAlbedo(m.coarse.albedo()), m.blend);
        float2 e = lerp(m.fine.normal(), m.coarse.normal(), m.blend) * kCacheNormalRange - 2.0;
        float r = dot(e, e);
        float2 vxy = e * sqrt(max(1.0 - r * kCacheNormalQuarter, 0.0));
        float3 blended = float3(lerp(n.xy, vxy, blend), blend * ((1.0 - n.z) - r * 0.5) + n.z);
        float2 roughMetal = lerp(m.fine.roughMetal(), m.coarse.roughMetal(), m.blend);
        float vtAo = lerp(m.fine.flagsAo().y, m.coarse.flagsAo().y, m.blend);
        float rough = sampleMap(roughness, at.albedo).x, metalMap = sampleMap(metal, at.albedo).x;
        float occlusion = sampleMap(ao, at.occlusion(at.albedo)).x;
        float3 color = saturate((vtexOn ? lerp(c, vtColor, blend) : c) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(vtexOn ? lerp(rough, roughMetal.x, blend) : rough, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(vtexOn ? lerp(metalMap, roughMetal.y, blend) : metalMap);
        s.ao = vtexOn ? lerp(occlusion, vtAo, blend) : occlusion;
        s.normal = vtexOn ? blended : n;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};
