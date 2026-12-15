// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' basic emissive surface (EnvPropEmissive<GlowStatic>) without the
// day/night scale, the exposure or a specular level (RT2.y keeps the standard flags).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

float d4SteadyGlow(float2 uv, D4Interpolants i)
{
    return GlowStatic.glow(d4SharpenedMask(d4Sample(tex86, uv).x), i);
}

/// The surface on UV sets uv01/uv23 with @p glow; coverage is the dither's
/// visibility and alpha the albedo's, for the caller to finish.
D4Surface d4SteadyEmissive(D4Interpolants i, float4 uv01, float4 uv23, float glow)
{
    float4 base = d4Sample(albedo, uv01.xy);

    float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float2 at = float2(saturate(glow), 0.0);
    float2 g = d4GradientScale();
    float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
    color = saturate(color * mat(EnvAlbedoBrightness));

    float threshold = d4DitherThreshold(i.position().xy);
    float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);

    D4Surface s;
    s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
    s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = d4EncodeMetal(saturate(d4Sample(metal, uv).x * 1.20000005));
    s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
    s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
    s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
    s.coverage = d4DitherVisible(i, threshold);
    s.alpha = base.a;
    return s;
}

/// `prop_def_gbuff_basic_emissive_pulsing_vertanim_breathing`: the alpha
/// scalar and the hit flash.
public struct EnvPropEmissiveSteady : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4SteadyEmissive(i, i.texcoord7(), i.texcoord8(), d4SteadyGlow(i.texcoord9().xy, i));
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        s.coverage = lerp(s.coverage, s.coverage * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        d4PropHitFlashWith(s, d4TangentToView(s.normal, i), i);
        s.normal = d4TangentToView(s.normal, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_emissive_vertAnim_vat_rigid_body_dynamic`: the sets
/// three up (the VAT's take 7-9), opaque, no hit flash.
public struct EnvPropEmissiveVat : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4SteadyEmissive(i, i.texcoord10(), i.texcoord11(), d4SteadyGlow(i.texcoord12().xy, i));
        s.alpha = 1.0;
        s.normal = d4TangentToView(s.normal, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_daylight_compensated_emiss`: the emissive map scaled
/// plainly, the hit flash, the albedo's alpha as is.
public struct EnvPropDaylightEmissive : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float glow = d4Sample(tex86, i.texcoord9().xy).x * mat(EmissiveMultiplier);
        D4Surface s = d4SteadyEmissive(i, i.texcoord7(), i.texcoord8(), glow);
        d4PropHitFlashOn(s, i);
        s.normal = d4TangentToView(s.normal, i);
        return s;
    }
};
