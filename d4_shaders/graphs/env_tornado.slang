// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The tornado props (`prop_def_gbuff_emissive_mult_mask_tornado` and its
// dissolve): the charred glow of env::multMaskBare on a normal blended with a
// layer's, lit by the vertex colour's w alone, fading out at the top and the
// bottom of the appearance's bounds.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// Material slot 42: the tornado dissolve's map.
#ifndef D4_T_tex42
#define D4_T_tex42 t0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex42, 1)]]
#endif
Texture2D<float4> tex42 : register(D4_T_tex42);

/// Where a tornado program reads its maps (the albedo, occlusion and roughness at
/// TEXCOORD8.zw, the layer's normal at TEXCOORD8.xy).
interface ITornadoLayout
{
    static float2 normalUv(Interpolants i);
    /// The emissive mask's (tex12) and the burn's (tex19).
    static float2 maskUv(Interpolants i);
    static float2 burnUv(Interpolants i);
}

public struct TornadoLayoutPlain : ITornadoLayout
{
    static float2 normalUv(Interpolants i) { return i.texcoord9().xy; }
    static float2 maskUv(Interpolants i) { return i.texcoord10().xy; }
    static float2 burnUv(Interpolants i) { return i.texcoord9().zw; }
}

public struct TornadoLayoutDissolve : ITornadoLayout
{
    static float2 normalUv(Interpolants i) { return i.texcoord9().zw; }
    static float2 maskUv(Interpolants i) { return i.texcoord10().zw; }
    static float2 burnUv(Interpolants i) { return i.texcoord10().xy; }
}

namespace diablo4::env
{
/// The tornado's surface: its emission the dithered glow before the exposure, its
/// alpha untouched. @p fade is the bounds' fade, top times bottom.
Surface tornado<L : ITornadoLayout>(Interpolants i, out float fade)
{
    float2 uv = i.texcoord8().zw;
    float3 layer = unpackNormal(sampleMap(tex47, i.texcoord8().xy).xy);
    float3 n0 = unpackNormal(sampleMap(normal, L.normalUv(i)).xy);
    float k = mat(EnvNormalBlendOverwriteStrength);
    float3 n = normalize(float3((n0.xy + layer.xy) - k * n0.xy, k * (layer.z - n0.z) + n0.z));

    float pulse = cos(scene::time() * 2.0) * 0.200000003 + 0.800000012;
    float3 p = pulse * i.texcoord7().xyz * mat(EdgeGlowMultiplier);
    float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - p;
    float edge = 1.0 - saturate(sqrt((d.y * d.y + d.z * d.z) + d.x * d.x));
    float occlusion = sampleMap(ao, uv).x;
    float m12 = sampleMap(tex12, L.maskUv(i)).x;
    float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
    float burn = saturate(mask1b * 2.0 * sampleMap(tex19, L.burnUv(i)).x);
    float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
    float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
    float charred = mad(edge, burn * 2.0 - 1.0, aoTerm + edge) * 0.5 + 0.5;
    float spread = saturate(charred * (mat(EnvEmissiveMask1BInfluence) * (occlusion - 1.0) + 1.0) *
                            powExp2(down, 3.0));
    float glow = pow(spread, mat(CharredPower)) * i.color0().w;
    float darkening = downDarkening(down) * i.color0().w;

    float3 base = sampleMap(albedo, uv).rgb;
    float3 dark = lerp(mat(EnvAlbedoDarkeningColor).xyz, base, darkening);
    float3 ramp = sampleMapWith(tex89, gradientSampler, float2(glow, 0.0)).xyz;
    float3 color = saturate(lerp(dark * dark, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

    float low = actor::boundsMin().z, high = actor::boundsMax().z, z = i.texcoord7().z;
    float bottom = saturate((z - low) / (mat(EnvAlpha2) * (high - low) + 0.0001));
    float top = saturate((high - z) / (mat(EnvAlpha1) * (high - low) + 0.0001));
    fade = top * bottom;

    float threshold = ditherThreshold(i.position().xy);
    glow = saturate(glow);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = 0.0;
    s.ao = occlusion;
    s.normal = n;
    s.emission = ditheredGlow(glow, threshold);
    s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
    s.alpha = 1.0;
    return s;
}

/// The exposure's inverse, as the tornado programs multiply by it.
float tornadoExposure() { return 1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x; }
} // namespace diablo4::env

public struct EnvPropTornado : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float fade;
        Surface s = env::tornado<TornadoLayoutPlain>(i, fade);
        s.emission = env::tornadoExposure() * s.emission;
        s.alpha = mat(AlphaMultipler) * saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + fade);
        return s;
    }
};

/// `_dissolve`: the props' dissolve (as env::dissolve, its map tex42, its direction
/// in the bounds alone) cuts it, its edge coloured and glowing; the bounds' fade
/// weighs in by EnvColorTextureAlphaInfluence.
public struct EnvPropTornadoDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float fade;
        Surface s = env::tornado<TornadoLayoutDissolve>(i, fade);

        float value = lerp(1.0, sampleMap(tex42, i.texcoord9().xy).x, mat(AlphaTextureDissolveContribution));
        float3 p = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
        float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));
        along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
        value = mat(EnvUseDirectionalDissolve) > 0.5 ? lerp(1.0, along, mat(DirectionalDissolveContribution)) * value
                                                     : value;
        float run = saturate(appearance::age() * mat(Speed));
        if (mat(DissolveAnimationMethod) == DissolveDriver.Value)
            run = mat(AlphaDissolve);
        float progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
        float keep = value < progress ? 1.0 : 0.0;

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float edge = saturate((progress - value) * mat(DissolveEdgeHarshness));
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == EdgeColor.Gradient)
            edgeColor = sampleMapWith(tex89, dissolveSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;

        s.albedo = edgeOn ? lerp(edgeColor, s.albedo, edge) : s.albedo;
        s.emission = env::tornadoExposure() *
                     (edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + s.emission : s.emission);
        s.coverage = s.coverage * keep;
        s.alpha = mat(AlphaMultipler) * saturate(ditherNoise(i.position().xy) * -0.899999976 *
                                                 mat(BluenoiseAlphaMult) +
                                                 lerp(1.0, fade, mat(EnvColorTextureAlphaInfluence)) * keep);
        return s;
    }
};
