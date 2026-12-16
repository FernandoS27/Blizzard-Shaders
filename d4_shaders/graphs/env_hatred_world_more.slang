// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// EnvHatredDissolveWorld's kin, unexposed: the scene's
// (`scene_def_gbuff_hatred_dissolve_world`), whose run is only the instance's
// variation and that takes no hit flash, and `_sine`'s, whose run swings
// between the variation's bounds on a sine at the instance's own speed.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// How far a Hatred world dissolve has run, from the instance's @p set.
interface IHatredRun
{
    static float run(float4 set);
}

/// The variation and DissolveContribution alone.
public struct HatredRunVariation : IHatredRun
{
    static float run(float4 set)
    {
        return saturate(lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), set.x) + mat(DissolveContribution));
    }
}

/// A sine at a speed between SineWithVarianceSpeedMin and Max, its first half
/// scaled by SineWithVarianceModifier, across the variation's bounds; or the
/// appearance's age.
public struct HatredRunSine : IHatredRun
{
    static float run(float4 set)
    {
        float a = lerp(mat(SineWithVarianceSpeedMin), mat(SineWithVarianceSpeedMax), set.x) *
                  (scene::time() + mat(EnvWorldSpaceVariationMultiplier) * set.x);
        float wave = sin(a);
        wave = lerp(wave, wave * mat(SineWithVarianceModifier), sin(a * 0.5) < 0.0 ? 0.0 : 1.0);
        return mat(DissolveAnimationMethod) == DissolveDriver.Value
                   ? lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), wave * 0.5 + 0.5)
                   : saturate(appearance::age() * mat(Speed));
    }
}

namespace diablo4::env
{
/// EnvHatredDissolveWorld's surface with @p R's run, never exposed, no hit flash.
Surface hatredWorld<L : IHatredLayout, W : IHatredWorldSet, R : IHatredRun>(Interpolants i)
{
    float2 uv = L.mainUv(i);
    float4 base = sampleMap(albedo, uv);
    float3 n = L.surfaceNormal(i, uv);
    float4 set = W.at(i);

    float4 sphere = i.texcoord7();
    float4x4 m = scene::inverseView();
    float3 translation = float3(m[0].w, m[1].w, m[2].w);
    float3 p = ((sphere.w - sphere.xyz) + translation + mul((float3x3)m, i.viewPosition())) / (sphere.w * 2.0);
    float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));

    float2 dissolveUv = L.dissolveUv(i);
    bool flip = mat(EnvFlipDirection) > 0.5;
    float directional = 1.0;
    if (mat(DissolveDirectionalMethods) == DissolveDirection.Axis)
        directional = flip ? 1.0 - along : along;
    else if (mat(DissolveDirectionalMethods) == DissolveDirection.UvDown)
        directional = flip ? dissolveUv.y : 1.0 - dissolveUv.y;
    float value = directional * lerp(1.0, sampleMap(tex94, dissolveUv).x, mat(AlphaTextureDissolveContribution));
    float run = R.run(set);
    float progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
    float edge = saturate(mat(DissolveEdgeHarshness) * (progress - value));

    float gDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    float fresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
    float rim = 1.0;
    if (mat(FresnelContributionMethods) == FresnelContribution.Fresnel)
        rim = fresnel;
    else if (mat(FresnelContributionMethods) == FresnelContribution.Inverse)
        rim = 1.0 - fresnel;
    float mask = sampleMap(tex86, uv).x * set.y * rim;
    mask = lerp(mask, mask * set.z, mat(EnvFlickerContribution));

    float3 c36 = mat(EmissiveColor).xyz, c38 = mat(EmissiveColor2).xyz;
    float3 color = base.rgb + saturate(mat(EmissiveColorContribution) * mask) *
                                  ((c38 - base.rgb) + (c36 - c38) * pow(rim, mat(FresnelColorGradientFactor)));
    float3 edgeColor = dissolveEdgeColor(edge);
    bool edgeOn = mat(UseDissolveEdge) > 0.5;
    color = edgeOn ? lerp(edgeColor, color, edge) : color;
    color = saturate(color * mat(EnvAlbedoBrightness));
    color = helltideDesaturate(color);

    float glow = mat(EnvEmissiveMultiplier) * mask;
    glow = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
    glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow;
    float threshold = ditherThreshold(i.position().xy);
    glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

    float metal = mat(EnvUseMetalnessTexture) > 0.5 ? mat(Metalness) * sampleMap(metal, uv).x : mat(Metalness);

    Surface s;
    s.albedo = color;
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(metal);
    s.ao = sampleMap(ao, uv).x;
    s.normal = n;
    s.emission = glow;
    s.coverage = 1.0;
    s.alpha = ditherVisible(i, threshold) *
              saturate(((i.color0().x * 10.0) * base.a) * (value < progress ? 1.0 : 0.0));
    return s;
}
} // namespace diablo4::env

public struct EnvSceneHatredDissolveWorld<L : IHatredLayout, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::hatredWorld<L, W, HatredRunVariation>(i); }
};

public struct EnvHatredDissolveWorldSine<L : IHatredLayout, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::hatredWorld<L, W, HatredRunSine>(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
