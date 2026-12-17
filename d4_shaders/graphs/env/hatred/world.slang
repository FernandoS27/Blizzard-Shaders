// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_hatred_dissolve_world`: the Hatred dissolve whose direction
// runs through a world sphere (TEXCOORD7), whose scripted run each instance
// varies, and whose alpha the vertex colour scales instead of the blue noise.

#include "prelude.slangh"
__include "graphs/env/hatred/hatred";

/// The instance's set after the maps': the variation (x) and the vertex flicker (yz).
interface IHatredWorldSet
{
    static float4 at(Interpolants i);
}

public struct HatredWorldAt11 : IHatredWorldSet
{
    static float4 at(Interpolants i) { return HatredUvs.world11(i); }
}

public struct HatredWorldAt12 : IHatredWorldSet
{
    static float4 at(Interpolants i) { return HatredUvs.world12(i); }
}

/// How far a Hatred world dissolve has run, from the instance's @p set, and how its
/// glow is exposed.
interface IHatredRun
{
    static float run(float4 set);
    static float emission(float glow);
}

/// The props': the variation and DissolveContribution, or the appearance's age;
/// the glow unexposed where ENVEmissiveExposureCompensation says.
public struct HatredRunScripted : IHatredRun
{
    static float run(float4 set)
    {
        float variation = lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), set.x);
        return mat(DissolveAnimationMethod) == DissolveDriver.Value ? saturate(variation + mat(DissolveContribution))
                                                       : saturate(appearance::age() * mat(Speed));
    }

    [ForceInline]
    static float emission(float glow)
    {
        return matOn(ENVEmissiveExposureCompensation) ? unexposed(glow) : glow;
    }
}

/// The scene's: the variation and DissolveContribution alone, never exposed.
public struct HatredRunVariation : IHatredRun
{
    static float run(float4 set)
    {
        return saturate(lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), set.x) + mat(DissolveContribution));
    }

    static float emission(float glow) { return glow; }
}

namespace diablo4::env
{
/// The Hatred dissolve through a world sphere, with @p R's run and exposure, no hit flash.
Surface hatredWorld<L : IHatredVariant, W : IHatredWorldSet, R : IHatredRun>(Interpolants i)
{
    HatredUvs uv = L.uvs(i);
    float4 base = sampleMap(albedo, uv.maps);
    float3 n = L.surfaceNormal(uv);
    float4 set = W.at(i);

    // The dissolve's direction: where the pixel sits in the sphere along EnvDir.
    float4 sphere = HatredUvs.worldSphere(i);
    float4x4 m = scene::inverseView();
    float3 translation = float3(m[0].w, m[1].w, m[2].w);
    float3 p = ((sphere.w - sphere.xyz) + translation + mul((float3x3)m, i.viewPosition())) / (sphere.w * 2.0);
    float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));

    float2 dissolveUv = uv.dissolve();
    bool flip = matOn(EnvFlipDirection);
    float directional = 1.0;
    if (mat(DissolveDirectionalMethods) == DissolveDirection.Axis)
        directional = flip ? 1.0 - along : along;
    else if (mat(DissolveDirectionalMethods) == DissolveDirection.UvDown)
        directional = flip ? dissolveUv.y : 1.0 - dissolveUv.y;
    float value = directional * lerp(1.0, sampleMap(hatredDissolveMap, dissolveUv).x, mat(AlphaTextureDissolveContribution));
    float run = R.run(set);
    float progress = matOn(EnvUseFadeIn) ? run : 1.0 - run;
    float edge = saturate(mat(DissolveEdgeHarshness) * (progress - value));

    float rim = hatredRim(i);
    float mask = hatredMask(uv.maps, set.yz, rim);

    float3 color = hatredColor(base.rgb, mask, rim);
    float3 edgeColor = dissolveEdgeColor(edge);
    bool edgeOn = matOn(UseDissolveEdge);
    color = edgeOn ? lerp(edgeColor, color, edge) : color;
    color = saturate(color * mat(EnvAlbedoBrightness));
    color = helltideDesaturate(color);

    float glow = mat(EnvEmissiveMultiplier) * mask;
    glow = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
    glow = dayNightEmissive() * glow;
    float threshold = ditherThreshold(i.position().xy);
    glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

    float metalness = matOn(EnvUseMetalnessTexture) ? mat(Metalness) * sampleMap(metal, uv.maps).x : mat(Metalness);

    Surface s;
    s.albedo = color;
    s.roughness = roughnessLerp(sampleMap(roughness, uv.maps).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(metalness);
    s.ao = sampleMap(ao, uv.maps).x;
    s.normal = n;
    s.emission = R.emission(glow);
    s.coverage = 1.0;
    s.alpha = ditherVisible(i, threshold) *
              saturate(((i.color0().x * kHatredAlphaGain) * base.a) * (value < progress ? 1.0 : 0.0));
    return s;
}
} // namespace diablo4::env

public struct EnvHatredDissolveWorld<L : IHatredVariant, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::hatredWorld<L, W, HatredRunScripted>(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_hatred_dissolve_world`: its run only the instance's variation,
/// never exposed, no hit flash.
public struct EnvSceneHatredDissolveWorld<L : IHatredVariant, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::hatredWorld<L, W, HatredRunVariation>(i); }
};
