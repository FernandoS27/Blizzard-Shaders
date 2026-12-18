// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vtex` and `prop_def_gbuff_basic_vtex`: the world-dyed
// surface with the terrain's virtual texture (nodes/env/virtual_texture's caches, two
// mips blended) laid on where the mapped normal faces EnvDir, above a height.
// COLOR0.x is the vertex occlusion and COLOR1.x the fade.

#include "prelude.slangh"

/// A vtex program's maps: the props' sets at TEXCOORD7, and the scenes' height map.
public struct VtexUvs
{
    public env::Uvs maps;
    public float2 height;

    /// The scenes': the height map on TEXCOORD8.zw, the dye's mask and the glow on 9.
    public static VtexUvs scene(Interpolants i)
    {
        VtexUvs u;
        split(i.texcoord7(), u.maps.albedo, u.maps.aoSecond);
        split(i.texcoord8(), u.maps.aoThird, u.height);
        split(i.texcoord9(), u.maps.dyeMask, u.maps.emissive);
        return u;
    }

    /// The props': PropLayoutAt7's.
    public static VtexUvs prop(Interpolants i)
    {
        VtexUvs u;
        u.maps = PropLayoutAt7.uvs(i);
        return u;
    }
}

/// What sets the vtex programs apart: their maps, and the height the blend must clear.
public interface IVtexVariant
{
    static VtexUvs uvs(Interpolants i);
    static float height(VtexUvs uv, float4 base);
}

/// The scenes': a height map.
public struct VtexScene : IVtexVariant
{
    public static VtexUvs uvs(Interpolants i) { return VtexUvs.scene(i); }
    public static float height(VtexUvs uv, float4 base) { return sampleMap(env::heightMap, uv.height).x; }
}

/// The props': the albedo's alpha is the height.
public struct VtexProp : IVtexVariant
{
    public static VtexUvs uvs(Interpolants i) { return VtexUvs.prop(i); }
    public static float height(VtexUvs uv, float4 base) { return base.a; }
}

public struct EnvBasicVtex<L : IVtexVariant> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VtexUvs at = L.uvs(i);
        float4 base = sampleMap(albedo, at.maps.albedo);
        float2 uv = at.maps.standard();
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float facing = saturate((saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)),
                                              viewToWorld(tangentToView(n, i)))) + mat(EnvBlendBias)) * 2.0);
        float height = saturate(L.height(at, base) * mat(EnvHeightMapIntensity1));
        float blend = saturate(saturate(saturate(facing - height) * mat(EnvBlendPower)));
        float3 c = env::dyedAlbedo(base.rgb, at.maps.dyeMask, i);

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        float2 vtUv = saturate(mul(float2x4(appearance::virtualTextureU(), appearance::virtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * appearance::virtualTexture().xy;
        float2 g = scene::gradientScale();
        float2 dx = g.x * ddxCoarse(scaled), dy = g.y * ddyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        env::VirtualTexel fine = env::virtualTexel(vtUv, trunc(lod)), coarse = env::virtualTexel(vtUv, trunc(lod) + 1.0);

        float3 vtColor = lerp(env::cacheAlbedo(fine.albedo()), env::cacheAlbedo(coarse.albedo()), mipBlend);
        float3 color = saturate(lerp(c, vtColor, blend) * mat(EnvAlbedoBrightness));
        float3 vn = mul((float3x3)scene::view(), env::cacheNormal(lerp(fine.normal(), coarse.normal(), mipBlend)));
        float3 tanView = viewToTangent(vn, i);
        float2 roughMetal = lerp(fine.roughMetal(), coarse.roughMetal(), mipBlend);
        float occlusion = lerp(sampleMap(ao, at.maps.occlusion(uv)).x, lerp(fine.flagsAo().y, coarse.flagsAo().y, mipBlend), blend);
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv).x, roughMetal.x, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv).x, roughMetal.y, blend));
        s.ao = matOn(EnableAppearanceVAO) ? min(occlusion, i.color0().x) : occlusion;
        s.normal = lerp(n, tanView, blend);
        s.emission = env::propGlow(at.maps.emissive, threshold);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = base.a;
        return s;
    }
};
