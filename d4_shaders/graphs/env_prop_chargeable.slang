// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The chargeable props (`prop_def_gbuff_basic_chargeable*`): the world-dyed
// surface (env::dyedSurface's, on PropSetsAt8) that a charge fills from the bottom
// of the appearance's bounds, turning it to `Color`, its glow to the second
// multiplier and its alpha away.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// CBActor 59.x [inferred: the prop's charge, 0..1]: how far up the bounds it has
/// risen, the pixel's place there eased across a band of 0.02 around it.
float chargeAt(float height)
{
    float charge = gActor[59].x;
    float low = max(charge - 0.00999999978, 0.0);
    float t = saturate((height - low) / (min(charge + 0.00999999978, 1.0) - low));
    return smoothCurve(t);
}

/// The pixel's height in the appearance's bounds, 0 at the bottom.
float chargeHeight(Interpolants i)
{
    return (i.texcoord7().z - actor::boundsMin().z) / (actor::boundsMax().z - actor::boundsMin().z);
}
} // namespace diablo4::env

public struct EnvPropChargeable : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        typealias S = PropSetsAt8;
        float4 set0 = S.set0(i), set1 = S.set1(i);
        float4 base = sampleMap(albedo, set0.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), set1.zw);
        float charge = env::chargeAt(env::chargeHeight(i));
        float3 color = lerp(mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb, mat(Color).xyz, charge);
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = ditherThreshold(i.position().xy);
        float glow = sampleMap(tex86, S.set2(i).xy).x * lerp(mat(EmissiveMultiplier), mat(EmissiveMultiplier2), charge) *
                     (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, set1.xy, set0.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a - charge * base.a >= threshold ? 1.0 : 0.0;
        return s;
    }
};

/// `_UV1AlphaGradient`: the charge reveals the prop along a gradient map (tex19,
/// in TEXCOORD7) instead of the bounds, ChargeableInvertReveal turning it about,
/// and a dissolve-like edge (its width softened by DissolveEdgeHarshness)
/// colours and lights the band ahead of it.
public struct EnvPropChargeableGradient : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        typealias S = PropSetsAt8;
        float4 set0 = S.set0(i), set1 = S.set1(i);
        float4 base = sampleMap(albedo, set0.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), set1.zw);

        float soft = saturate(mat(DissolveEdgeHarshness) * 0.100000001);
        float charge = gActor[59].x;
        float reveal = lerp(1.0 - charge, charge, mat(ChargeableInvertReveal));
        float gradient = sampleMap(tex19, i.texcoord7().xy).x;
        float width = mat(AlphaDissolveEdgeWidth);
        float span = width * (1.0 - soft);
        float inner = smoothCurve(saturate((-(soft * 0.5 * width) - reveal + gradient) / span));
        float outer = smoothCurve(saturate((width * (soft * 0.5 + (1.0 - soft)) - reveal + gradient) / span));
        float band = outer - inner;
        float low = max(gradient - 0.00999999978, 0.0);
        float filled = smoothCurve(saturate((reveal - low) / (min(gradient + 0.00999999978, 1.0) - low)));

        float3 color = lerp(mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb, mat(Color).xyz, filled);
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == EdgeColor.Gradient)
            edgeColor = sampleMapWith(tex89, gradientSampler, float2(band, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        color = saturate((edgeOn ? lerp(color, edgeColor, band) : color) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float glow = lerp(mat(EmissiveMultiplier), mat(EmissiveMultiplier2), filled) * sampleMap(tex86, S.set2(i).xy).x;
        float edgeGlow = mat(DissolveEmissiveIntensity) * band *
                         lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x);
        glow = (edgeOn ? glow + edgeGlow : glow) * (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, set1.xy, set0.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a - filled * base.a >= threshold ? 1.0 : 0.0;
        return s;
    }
};
