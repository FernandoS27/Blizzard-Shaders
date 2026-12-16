// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_hatred_dissolve_world`: the Hatred dissolve whose direction
// runs through a world sphere (TEXCOORD7), whose scripted run each instance
// varies, and whose alpha the vertex colour scales instead of the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The interpolant after the maps' UVs: the instance's variation (x) and the
/// vertex flicker (yz).
interface IHatredWorldSet
{
    static float4 at(Interpolants i);
}

public struct HatredWorldAt11 : IHatredWorldSet
{
    static float4 at(Interpolants i) { return i.texcoord11(); }
}

public struct HatredWorldAt12 : IHatredWorldSet
{
    static float4 at(Interpolants i) { return i.texcoord12(); }
}

public struct EnvHatredDissolveWorld<L : IHatredLayout, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = L.mainUv(i);
        float4 base = sampleMap(albedo, uv);
        float3 n = L.surfaceNormal(i, uv);
        float4 set = W.at(i);

        // The dissolve's direction: where the pixel sits in the sphere (centre
        // xyz, radius w) along EnvDir.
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
        float variation = lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), set.x);
        float run = mat(DissolveAnimationMethod) == DissolveDriver.Value ? saturate(variation + mat(DissolveContribution))
                                                         : saturate(appearance::age() * mat(Speed));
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
        float3 edgeColor = env::dissolveEdgeColor(edge);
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
        s.emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? env::unexposed(glow) : glow;
        s.coverage = 1.0;
        s.alpha = ditherVisible(i, threshold) *
                  saturate(((i.color0().x * 10.0) * base.a) * (value < progress ? 1.0 : 0.0));
        env::propHitFlashOn(s, i);
        return s;
    }
};
