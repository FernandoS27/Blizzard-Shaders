// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vtex` and `prop_def_gbuff_basic_vtex`: the world-dyed
// surface with the terrain's virtual texture (env_layered_vtex's caches, two
// mips blended) laid on where the mapped normal faces EnvDir, above a height.
// COLOR0.x is the vertex occlusion and COLOR1.x the fade.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// What a vtex program reads where: the height the blend must clear, the dye's
/// mask and the glow.
public interface IVtexLayout
{
    static float height(D4Interpolants i, float4 base);
    static float2 dyeMaskUv(D4Interpolants i);
    static float2 glowUv(D4Interpolants i);
}

/// The scenes': a height map (tex19).
public struct VtexSceneLayout : IVtexLayout
{
    static float height(D4Interpolants i, float4 base) { return d4Sample(tex19, i.texcoord8().zw).x; }
    static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord9().xy; }
    static float2 glowUv(D4Interpolants i) { return i.texcoord9().zw; }
}

/// The props': the albedo's alpha is the height.
public struct VtexPropLayout : IVtexLayout
{
    static float height(D4Interpolants i, float4 base) { return base.a; }
    static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord8().zw; }
    static float2 glowUv(D4Interpolants i) { return i.texcoord9().xy; }
}

public struct EnvBasicVtex<L : IVtexLayout> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float facing = saturate((saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)),
                                              d4ViewToWorld(d4TangentToView(n, i)))) + mat(EnvBlendBias)) * 2.0);
        float height = saturate(L.height(i, base) * mat(EnvHeightMapIntensity1));
        float blend = saturate(saturate(saturate(facing - height) * mat(EnvBlendPower)));
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), L.dyeMaskUv(i));
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        float2 vtUv = saturate(mul(float2x4(d4VirtualTextureU(), d4VirtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * d4VirtualTexture().xy;
        float2 g = d4GradientScale();
        float2 dx = g.x * d4DdxCoarse(scaled), dy = g.y * d4DdyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        D4VirtualTexel fine = d4VirtualTexel(vtUv, trunc(lod)), coarse = d4VirtualTexel(vtUv, trunc(lod) + 1.0);

        float3 vtColor = lerp(d4CacheAlbedo(fine.albedo), d4CacheAlbedo(coarse.albedo), mipBlend);
        float3 color = saturate(lerp(c, vtColor, blend) * mat(EnvAlbedoBrightness));
        float3 vn = mul((float3x3)d4View(), d4CacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float4 t = i.viewTangent();
        float3 vt = mul(float3x3(t.xyz, cross(i.viewNormal(), t.xyz) * t.w, i.viewNormal()), vn);
        float2 roughMetal = lerp(fine.roughMetal, coarse.roughMetal, mipBlend);
        float ao = lerp(d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x, lerp(fine.flagsAo.y, coarse.flagsAo.y, mipBlend),
                        blend);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(lerp(d4Sample(roughness, uv).x, roughMetal.x, blend), mat(EnvRoughnessLerp));
        s.metal = saturate(lerp(d4Sample(metal, uv).x, roughMetal.y, blend) * 1.20000005);
        s.ao = mat(EnableAppearanceVAO) > 0.5 ? min(ao, i.color0().x) : ao;
        s.normal = lerp(n, vt, blend);
        s.emission = d4PropGlow(L.glowUv(i), threshold);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = base.a;
        return s;
    }
};
