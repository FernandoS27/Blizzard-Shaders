// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The tornado props (`prop_def_gbuff_emissive_mult_mask_tornado` and its
// dissolve): a charred glow on a normal blended with a layer's, lit by the vertex
// colour's w alone, fading out at the top and the bottom of the appearance's bounds.

#include "prelude.slangh"

/// Where a tornado program reads its maps: the object position, the layer's normal
/// and the albedo's (which the occlusion and roughness share) before the rest.
public struct TornadoUvs
{
    public float3 objectPos;
    public float2 layerNormal, maps, normal;
    /// The emissive mask's and the burn's.
    public float2 mask, burn;
    /// The dissolve variant's map.
    public float2 dissolve;

    public __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        split(i.texcoord8(), layerNormal, maps);
    }
}

interface ITornadoLayout
{
    static TornadoUvs uvs(Interpolants i);
}

public struct TornadoLayoutPlain : ITornadoLayout
{
    public static TornadoUvs uvs(Interpolants i)
    {
        TornadoUvs u = TornadoUvs(i);
        split(i.texcoord9(), u.normal, u.burn);
        u.mask = i.texcoord10().xy;
        return u;
    }
}

public struct TornadoLayoutDissolve : ITornadoLayout
{
    public static TornadoUvs uvs(Interpolants i)
    {
        TornadoUvs u = TornadoUvs(i);
        split(i.texcoord9(), u.dissolve, u.normal);
        split(i.texcoord10(), u.burn, u.mask);
        return u;
    }
}

namespace diablo4::env
{
/// Keeps the bounds' fades from dividing by zero.
static const float kTornadoFadeFloor = 0.0001;

/// The tornado's surface: its emission the dithered glow before the exposure, its
/// alpha untouched. @p fade is the bounds' fade, top times bottom.
Surface tornado(TornadoUvs uv, Interpolants i, out float fade)
{
    float3 layer = unpackNormal(sampleMap(layerNormalMap, uv.layerNormal).xy);
    float3 n0 = unpackNormal(sampleMap(normal, uv.normal).xy);
    float k = mat(EnvNormalBlendOverwriteStrength);
    float3 n = normalize(float3((n0.xy + layer.xy) - k * n0.xy, k * (layer.z - n0.z) + n0.z));

    float edge = charredEdge(uv.objectPos, kCharPulseRate);
    float occlusion = sampleMap(ao, uv.maps).x;
    float m12 = sampleMap(emissiveMask2Map, uv.mask).x;
    float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
    float burn = saturate(mask1b * 2.0 * sampleMap(burnMap, uv.burn).x);
    float aoTerm = matOn(EnvStaticSimpleAO) ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
    float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
    float spread = charredSpread(edge, burn, aoTerm, occlusion, down);
    float glow = pow(spread, mat(CharredPower)) * i.color0().w;
    float darkening = downDarkening(down) * i.color0().w;

    float3 base = sampleMap(albedo, uv.maps).rgb;
    float3 dark = lerp(mat(EnvAlbedoDarkeningColor).xyz, base, darkening);
    float3 ramp = sampleMapWith(rampMap, gradientSampler, float2(glow, 0.0)).xyz;
    float3 color = saturate(lerp(dark * dark, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

    float low = actor::boundsMin().z, high = actor::boundsMax().z, z = uv.objectPos.z;
    float bottom = saturate((z - low) / (mat(EnvAlpha2) * (high - low) + kTornadoFadeFloor));
    float top = saturate((high - z) / (mat(EnvAlpha1) * (high - low) + kTornadoFadeFloor));
    fade = top * bottom;

    float threshold = ditherThreshold(i.position().xy);
    glow = saturate(glow);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv.maps).x, mat(EnvRoughnessLerp));
    s.metal = 0.0;
    s.ao = occlusion;
    s.normal = n;
    s.emission = ditheredGlow(glow, threshold);
    s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
    s.alpha = 1.0;
    return s;
}
} // namespace diablo4::env

public struct EnvPropTornado : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float fade;
        Surface s = env::tornado(TornadoLayoutPlain.uvs(i), i, fade);
        s.emission = inverseExposure() * s.emission;
        s.alpha = mat(AlphaMultipler) * saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + fade);
        return s;
    }
};

/// `_dissolve`: the props' dissolve (as env::dissolve, its own map, its direction
/// in the bounds alone) cuts it, its edge coloured and glowing; the bounds' fade
/// weighs in by EnvColorTextureAlphaInfluence.
public struct EnvPropTornadoDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        TornadoUvs uv = TornadoLayoutDissolve.uvs(i);
        float fade;
        Surface s = env::tornado(uv, i, fade);

        float value = lerp(1.0, sampleMap(env::tornadoDissolveMap, uv.dissolve).x, mat(AlphaTextureDissolveContribution));
        float3 p = boundsUvw(uv.objectPos);
        float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));
        along = matOn(EnvFlipDirection) ? 1.0 - along : along;
        value = matOn(EnvUseDirectionalDissolve) ? lerp(1.0, along, mat(DirectionalDissolveContribution)) * value
                                                     : value;
        float run = saturate(appearance::age() * mat(Speed));
        if (mat(DissolveAnimationMethod) == DissolveDriver.Value)
            run = mat(AlphaDissolve);
        float progress = matOn(EnvUseFadeIn) ? run : 1.0 - run;
        float keep = value < progress ? 1.0 : 0.0;

        bool edgeOn = matOn(UseDissolveEdge);
        float edge = saturate((progress - value) * mat(DissolveEdgeHarshness));
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == EdgeColor.Gradient)
            edgeColor = sampleMapWith(env::gradientMap, dissolveSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;

        s.albedo = edgeOn ? lerp(edgeColor, s.albedo, edge) : s.albedo;
        s.emission = inverseExposure() *
                     (edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + s.emission : s.emission);
        s.coverage = s.coverage * keep;
        s.alpha = mat(AlphaMultipler) * saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) +
                                                 lerp(1.0, fade, mat(EnvColorTextureAlphaInfluence)) * keep);
        return s;
    }
};
