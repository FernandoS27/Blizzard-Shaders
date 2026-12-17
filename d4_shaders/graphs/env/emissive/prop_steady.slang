// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' basic emissive surface (EnvPropEmissive<GlowStatic>) without the
// day/night scale, the exposure or a specular level (RT2.y keeps the standard flags).

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

namespace diablo4::env
{
float steadyGlow(float2 uv, Interpolants i)
{
    return GlowStatic.glow(sharpenedMask(sampleMap(emissiveMaskMap, uv).x), i);
}

/// The surface on @p at's maps with @p glow; coverage is the dither's
/// visibility and alpha the albedo's, for the caller to finish.
Surface steadyEmissive(Interpolants i, Uvs at, float glow)
{
    float4 base = sampleMap(albedo, at.albedo);

    float3 color = dyedAlbedo(base.rgb, at.dyeMask, i);
    float3 ramp = sampleMapWith(rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
    color = saturate(color * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    float2 uv = at.standard();

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = gbuffer::encodeMetal(boostedMetal(sampleMap(metal, uv).x));
    s.ao = sampleMap(ao, at.occlusion(uv)).x;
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
        env::Uvs at = PropLayoutAt7.uvs(i);
        Surface s = env::steadyEmissive(i, at, env::steadyGlow(at.emissive, i));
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
        env::Uvs at = PropLayoutAt10.uvs(i);
        Surface s = env::steadyEmissive(i, at, env::steadyGlow(at.emissive, i));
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
        env::Uvs at = PropLayoutAt7.uvs(i);
        float glow = sampleMap(emissiveMaskMap, at.emissive).x * mat(EmissiveMultiplier);
        Surface s = env::steadyEmissive(i, at, glow);
        env::propHitFlashOn(s, i);
        s.normal = tangentToView(s.normal, i);
        return s;
    }
};
