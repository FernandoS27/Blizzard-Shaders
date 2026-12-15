// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The chargeable props (`prop_def_gbuff_basic_chargeable*`): the world-dyed
// surface (d4DyedSurface's, on PropSetsAt8) that a charge fills from the bottom
// of the appearance's bounds, turning it to `Color`, its glow to the second
// multiplier and its alpha away.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// CBActor 59.x [inferred: the prop's charge, 0..1]: how far up the bounds it has
/// risen, the pixel's place there eased across a band of 0.02 around it.
float d4ChargeAt(float height)
{
    float charge = gActor[59].x;
    float low = max(charge - 0.00999999978, 0.0);
    // smoothstep in the game's order (slangc's nests the products the other way).
    float t = saturate((height - low) / (min(charge + 0.00999999978, 1.0) - low));
    return t * t * (3.0 - t * 2.0);
}

/// The pixel's height in the appearance's bounds, 0 at the bottom.
float d4BoundsHeight(D4Interpolants i)
{
    return (i.texcoord7().z - d4BoundsMin().z) / (d4BoundsMax().z - d4BoundsMin().z);
}

public struct EnvPropChargeable : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        typealias S = PropSetsAt8;
        float4 set0 = S.set0(i), set1 = S.set1(i);
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set1.zw);
        float charge = d4ChargeAt(d4BoundsHeight(i));
        float3 color = lerp(mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb, mat(Color).xyz, charge);
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = d4DitherThreshold(i.position().xy);
        float glow = d4Sample(tex86, S.set2(i).xy).x * lerp(mat(EmissiveMultiplier), mat(EmissiveMultiplier2), charge) *
                     (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, set1.xy, set0.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a - charge * base.a >= threshold ? 1.0 : 0.0;
        return s;
    }
};

/// smoothstep's curve on an already saturated @p t, in the game's order.
float d4SmoothCurve(float t) { return t * t * (3.0 - t * 2.0); }

/// `_UV1AlphaGradient`: the charge reveals the prop along a gradient map (tex19,
/// in TEXCOORD7) instead of the bounds, ChargeableInvertReveal turning it about,
/// and a dissolve-like edge (its width softened by DissolveEdgeHarshness)
/// colours and lights the band ahead of it.
public struct EnvPropChargeableGradient : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        typealias S = PropSetsAt8;
        float4 set0 = S.set0(i), set1 = S.set1(i);
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set1.zw);

        float soft = saturate(mat(DissolveEdgeHarshness) * 0.100000001);
        float charge = gActor[59].x;
        float reveal = lerp(1.0 - charge, charge, mat(ChargeableInvertReveal));
        float gradient = d4Sample(tex19, i.texcoord7().xy).x;
        float width = mat(AlphaDissolveEdgeWidth);
        float span = width * (1.0 - soft);
        float inner = d4SmoothCurve(saturate((-(soft * 0.5 * width) - reveal + gradient) / span));
        float outer = d4SmoothCurve(saturate((width * (soft * 0.5 + (1.0 - soft)) - reveal + gradient) / span));
        float band = outer - inner;
        float low = max(gradient - 0.00999999978, 0.0);
        float filled = d4SmoothCurve(saturate((reveal - low) / (min(gradient + 0.00999999978, 1.0) - low)));

        float3 color = lerp(mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb, mat(Color).xyz, filled);
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == 1.0)
            edgeColor = d4SampleWith(tex89, gradientSampler, float2(band, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        color = saturate((edgeOn ? lerp(color, edgeColor, band) : color) * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        float glow = lerp(mat(EmissiveMultiplier), mat(EmissiveMultiplier2), filled) * d4Sample(tex86, S.set2(i).xy).x;
        float edgeGlow = mat(DissolveEmissiveIntensity) * band *
                         lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x);
        glow = (edgeOn ? glow + edgeGlow : glow) * (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, set1.xy, set0.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a - filled * base.a >= threshold ? 1.0 : 0.0;
        return s;
    }
};
