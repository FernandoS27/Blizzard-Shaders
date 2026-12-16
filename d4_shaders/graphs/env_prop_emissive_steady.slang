// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' basic emissive surface (EnvPropEmissive<GlowStatic>) without the
// day/night scale, the exposure or a specular level (RT2.y keeps the standard flags).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
float steadyGlow(float2 uv, Interpolants i)
{
    return GlowStatic.glow(sharpenedMask(sampleMap(tex86, uv).x), i);
}

/// The surface on UV sets uv01/uv23 with @p glow; coverage is the dither's
/// visibility and alpha the albedo's, for the caller to finish.
Surface steadyEmissive(Interpolants i, float4 uv01, float4 uv23, float glow)
{
    float4 base = sampleMap(albedo, uv01.xy);

    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float2 at = float2(saturate(glow), 0.0);
    float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
    color = saturate(color * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = gbuffer::encodeMetal(boostedMetal(sampleMap(metal, uv).x));
    s.ao = sampleMap(ao, occlusionUv(uv, uv23.xy, uv01.zw)).x;
    s.normal = unpackNormal(sampleMap(normal, uv).xy);
    s.emission = ditheredGlow(glow, threshold);
    s.coverage = ditherVisible(i, threshold);
    s.alpha = base.a;
    return s;
}
} // namespace diablo4::env

/// `prop_def_gbuff_basic_emissive_pulsing_vertanim_breathing`: the alpha
/// scalar and the hit flash.
public struct EnvPropEmissiveSteady : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::steadyEmissive(i, i.texcoord7(), i.texcoord8(), env::steadyGlow(i.texcoord9().xy, i));
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        s.coverage = lerp(s.coverage, s.coverage * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        env::propHitFlashWith(s, tangentToView(s.normal, i), i);
        s.normal = tangentToView(s.normal, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_emissive_vertAnim_vat_rigid_body_dynamic`: the sets
/// three up (the VAT's take 7-9), opaque, no hit flash.
public struct EnvPropEmissiveVat : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::steadyEmissive(i, i.texcoord10(), i.texcoord11(), env::steadyGlow(i.texcoord12().xy, i));
        s.alpha = 1.0;
        s.normal = tangentToView(s.normal, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_daylight_compensated_emiss`: the emissive map scaled
/// plainly, the hit flash, the albedo's alpha as is.
public struct EnvPropDaylightEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float glow = sampleMap(tex86, i.texcoord9().xy).x * mat(EmissiveMultiplier);
        Surface s = env::steadyEmissive(i, i.texcoord7(), i.texcoord8(), glow);
        env::propHitFlashOn(s, i);
        s.normal = tangentToView(s.normal, i);
        return s;
    }
};
