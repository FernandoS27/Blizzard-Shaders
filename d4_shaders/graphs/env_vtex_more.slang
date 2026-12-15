// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The terrain's virtual texture (env_layered_vtex's caches) beyond
// EnvBasicVtex: alone (`scene_def_gbuff_vtex`), and laid on by direction with
// its normal blended in tangent space (`*_def_gbuff_blenddir_vtex`).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The virtual texture at this pixel: the two mips around its UV's footprint
/// and how far between them it is.
struct D4VirtualMips
{
    D4VirtualTexel fine, coarse;
    float blend;
}

D4VirtualMips d4VirtualMips(D4Interpolants i)
{
    float2 vtUv = saturate(mul(float2x4(d4VirtualTextureU(), d4VirtualTextureV()), float4(i.viewPosition(), 1.0)));
    float2 scaled = vtUv * d4VirtualTexture().xy;
    float2 g = d4GradientScale();
    float2 dx = g.x * d4DdxCoarse(scaled), dy = g.y * d4DdyCoarse(scaled);
    float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
    D4VirtualMips m;
    m.fine = d4VirtualTexel(vtUv, trunc(lod));
    m.coarse = d4VirtualTexel(vtUv, trunc(lod) + 1.0);
    m.blend = frac(lod);
    return m;
}

/// The virtual texture alone, its occlusion times an occlusion map's; its flag
/// bits ride in RT2.y below the metalness.
public struct EnvSceneVtex : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4VirtualMips m = d4VirtualMips(i);
        float3 color = saturate(mat(EnvAlbedoBrightness) *
                                lerp(d4CacheAlbedo(m.fine.albedo), d4CacheAlbedo(m.coarse.albedo), m.blend));
        float3 vn = mul((float3x3)d4View(), d4CacheNormal(lerp(m.fine.normal, m.coarse.normal, m.blend)));
        float4 t = i.viewTangent();
        float3 vt = mul(float3x3(t.xyz, cross(i.viewNormal(), t.xyz) * t.w, i.viewNormal()), vn);
        float2 roughMetal = lerp(m.fine.roughMetal, m.coarse.roughMetal, m.blend);
        float2 flagsAo = lerp(m.fine.flagsAo, m.coarse.flagsAo, m.blend);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(roughMetal.x, mat(EnvRoughnessLerp));
        s.metal = round(saturate(roughMetal.y * 1.20000005) * 7.0) * 0.125490203 + round(flagsAo.x * 31.0) * 0.00392156886;
        s.ao = d4Sample(ao, i.texcoord7().xy).x * flagsAo.y;
        s.normal = d4TangentToView(vt, i);
        s.emission = 0.0;
        s.coverage = i.color0().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// EnvBasicVtex's blend, with the cache's normal (its projection's xy, z
/// 1 - r/2) blended into the map's in tangent space; where the draw has no
/// virtual texture (d4VirtualTexture().w), the world-dyed surface alone.
public struct EnvBlendDirVtex : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float3 n = d4UnpackNormal(d4Sample(normal, uv01.xy).xy);
        float facing = saturate((saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)),
                                              d4ViewToWorld(d4TangentToView(n, i)))) + mat(EnvBlendBias)) * 2.0);
        float height = saturate(base.a * mat(EnvHeightMapIntensity1));
        float blend = saturate(saturate(saturate(facing - height) * mat(EnvBlendPower)));
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;

        bool vtexOn = d4VirtualTexture().w > 0.0;
        D4VirtualMips m = d4VirtualMips(i);
        float3 vtColor = lerp(d4CacheAlbedo(m.fine.albedo), d4CacheAlbedo(m.coarse.albedo), m.blend);
        float2 e = lerp(m.fine.normal, m.coarse.normal, m.blend) * 4.0 - 2.0;
        float r = dot(e, e);
        float2 vxy = e * sqrt(max(1.0 - r * 0.25, 0.0));
        float3 blended = float3(lerp(n.xy, vxy, blend), blend * ((1.0 - n.z) - r * 0.5) + n.z);
        float2 roughMetal = lerp(m.fine.roughMetal, m.coarse.roughMetal, m.blend);
        float vtAo = lerp(m.fine.flagsAo.y, m.coarse.flagsAo.y, m.blend);
        float rough = d4Sample(roughness, uv01.xy).x, metalMap = d4Sample(metal, uv01.xy).x;
        float ao = d4Sample(ao, d4AoUv(uv01.xy, uv23.xy, uv01.zw)).x;
        float3 color = saturate((vtexOn ? lerp(c, vtColor, blend) : c) * mat(EnvAlbedoBrightness));
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(vtexOn ? lerp(rough, roughMetal.x, blend) : rough, mat(EnvRoughnessLerp));
        s.metal = saturate((vtexOn ? lerp(metalMap, roughMetal.y, blend) : metalMap) * 1.20000005);
        s.ao = vtexOn ? lerp(ao, vtAo, blend) : ao;
        s.normal = vtexOn ? blended : n;
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};
