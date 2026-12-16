// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vtex` and `prop_def_gbuff_basic_vtex`: the world-dyed
// surface with the terrain's virtual texture (env_layered_vtex's caches, two
// mips blended) laid on where the mapped normal faces EnvDir, above a height.
// COLOR0.x is the vertex occlusion and COLOR1.x the fade.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// What a vtex program reads where: the height the blend must clear, the dye's
/// mask and the glow.
public interface IVtexLayout
{
    static float height(Interpolants i, float4 base);
    static float2 dyeMaskUv(Interpolants i);
    static float2 glowUv(Interpolants i);
}

/// The scenes': a height map (tex19).
public struct VtexSceneLayout : IVtexLayout
{
    static float height(Interpolants i, float4 base) { return sampleMap(tex19, i.texcoord8().zw).x; }
    static float2 dyeMaskUv(Interpolants i) { return i.texcoord9().xy; }
    static float2 glowUv(Interpolants i) { return i.texcoord9().zw; }
}

/// The props': the albedo's alpha is the height.
public struct VtexPropLayout : IVtexLayout
{
    static float height(Interpolants i, float4 base) { return base.a; }
    static float2 dyeMaskUv(Interpolants i) { return i.texcoord8().zw; }
    static float2 glowUv(Interpolants i) { return i.texcoord9().xy; }
}

public struct EnvBasicVtex<L : IVtexLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float facing = saturate((saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)),
                                              viewToWorld(tangentToView(n, i)))) + mat(EnvBlendBias)) * 2.0);
        float height = saturate(L.height(i, base) * mat(EnvHeightMapIntensity1));
        float blend = saturate(saturate(saturate(facing - height) * mat(EnvBlendPower)));
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), L.dyeMaskUv(i));
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        float2 vtUv = saturate(mul(float2x4(appearance::virtualTextureU(), appearance::virtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * appearance::virtualTexture().xy;
        float2 g = scene::gradientScale();
        float2 dx = g.x * ddxCoarse(scaled), dy = g.y * ddyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        env::VirtualTexel fine = env::virtualTexel(vtUv, trunc(lod)), coarse = env::virtualTexel(vtUv, trunc(lod) + 1.0);

        float3 vtColor = lerp(env::cacheAlbedo(fine.albedo), env::cacheAlbedo(coarse.albedo), mipBlend);
        float3 color = saturate(lerp(c, vtColor, blend) * mat(EnvAlbedoBrightness));
        float3 vn = mul((float3x3)scene::view(), env::cacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float3 tanView = viewToTangent(vn, i);
        float2 roughMetal = lerp(fine.roughMetal, coarse.roughMetal, mipBlend);
        float ao = lerp(sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x, lerp(fine.flagsAo.y, coarse.flagsAo.y, mipBlend),
                        blend);
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv).x, roughMetal.x, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv).x, roughMetal.y, blend));
        s.ao = mat(EnableAppearanceVAO) > 0.5 ? min(ao, i.color0().x) : ao;
        s.normal = lerp(n, tanView, blend);
        s.emission = env::propGlow(L.glowUv(i), threshold);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = base.a;
        return s;
    }
};
