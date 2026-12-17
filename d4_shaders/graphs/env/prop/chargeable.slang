// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The chargeable props (`prop_def_gbuff_basic_chargeable*`): the world-dyed
// surface on PropLayoutAt8 that a charge fills from the bottom of the appearance's
// bounds, turning it to `Color`, its glow to the second multiplier and its alpha
// away.

#include "prelude.slangh"

namespace diablo4::env
{
/// Half the band a charge's front is eased across.
static const float kChargeHalfBand = 0.01;

/// CBActor 59.x [inferred: the prop's charge, 0..1]: how far up the bounds it has
/// risen, the pixel's place there eased across the band around it.
float chargeAt(float height)
{
    float charge = actor::propCharge();
    float low = max(charge - kChargeHalfBand, 0.0);
    float t = saturate((height - low) / (min(charge + kChargeHalfBand, 1.0) - low));
    return smoothCurve(t);
}
} // namespace diablo4::env

/// The chargeable props' maps after TEXCOORD7: the plain one's object position, the
/// gradient one's reveal UV.
struct ChargeableUvs
{
    env::Uvs maps;
    float3 objectPos;
    float2 reveal;

    __init(Interpolants i)
    {
        maps = PropLayoutAt8.uvs(i);
        objectPos = i.texcoord7().xyz;
        reveal = i.texcoord7().xy;
    }
}

public struct EnvPropChargeable : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ChargeableUvs uv = ChargeableUvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 dyed = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float charge = env::chargeAt(boundsUvw(uv.objectPos).z);
        float3 color = lerp(dyed, mat(Color).xyz, charge);
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = ditherThreshold(i.position().xy);
        float glow = sampleMap(emissiveMaskMap, uv.maps.emissive).x *
                     lerp(mat(EmissiveMultiplier), mat(EmissiveMultiplier2), charge) * inverseExposure();

        Surface s = env::standardMaps(uv.maps, uv.maps.standard());
        s.albedo = helltideDesaturate(color);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a - charge * base.a >= threshold ? 1.0 : 0.0;
        return s;
    }
};

/// `_UV1AlphaGradient`: the charge reveals the prop along a gradient map (in
/// TEXCOORD7) instead of the bounds, ChargeableInvertReveal turning it about, and a
/// dissolve-like edge (its width softened by DissolveEdgeHarshness) colours and
/// lights the band ahead of it.
public struct EnvPropChargeableGradient : IGraph
{
    /// What DissolveEdgeHarshness is scaled by before it softens the edge.
    static const float kHarshnessScale = 0.1;

    public static Surface evaluate(Interpolants i)
    {
        ChargeableUvs uv = ChargeableUvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 dyed = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);

        float soft = saturate(mat(DissolveEdgeHarshness) * kHarshnessScale);
        float charge = actor::propCharge();
        float reveal = lerp(1.0 - charge, charge, mat(ChargeableInvertReveal));
        float gradient = sampleMap(env::revealMap, uv.reveal).x;
        float width = mat(AlphaDissolveEdgeWidth);
        float span = width * (1.0 - soft);
        float inner = smoothCurve(saturate((-(soft * 0.5 * width) - reveal + gradient) / span));
        float outer = smoothCurve(saturate((width * (soft * 0.5 + (1.0 - soft)) - reveal + gradient) / span));
        float band = outer - inner;
        float low = max(gradient - env::kChargeHalfBand, 0.0);
        float filled = smoothCurve(saturate((reveal - low) / (min(gradient + env::kChargeHalfBand, 1.0) - low)));

        float3 color = lerp(dyed, mat(Color).xyz, filled);
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == EdgeColor.Gradient)
            edgeColor = sampleMapWith(env::gradientMap, gradientSampler, float2(band, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        bool edgeOn = matOn(UseDissolveEdge);
        color = saturate((edgeOn ? lerp(color, edgeColor, band) : color) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float glow = lerp(mat(EmissiveMultiplier), mat(EmissiveMultiplier2), filled) *
                     sampleMap(emissiveMaskMap, uv.maps.emissive).x;
        float edgeGlow = mat(DissolveEmissiveIntensity) * band * dayNightEmissive();
        glow = (edgeOn ? glow + edgeGlow : glow) * inverseExposure();

        Surface s = env::standardMaps(uv.maps, uv.maps.standard());
        s.albedo = helltideDesaturate(color);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a - filled * base.a >= threshold ? 1.0 : 0.0;
        return s;
    }
};
