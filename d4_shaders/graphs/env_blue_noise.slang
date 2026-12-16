// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world-dyed surfaces whose alpha the blue noise eats into
// (`scene_def_gbuff_basic_bluenoise_alphatest_doublesided`, the props'
// `_SecondAlpha`): no HSV shift, no hit flash, the emissive map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Where a blue-noise program's dye mask and emissive map sit, and what else masks
/// its alpha and coverage. The albedo and occlusion sets are TEXCOORD7 and 8.
public interface IBlueNoiseLayout
{
    static float2 dyeMaskUv(Interpolants i);
    static float2 glowUv(Interpolants i);
    static float alpha(float alpha, Interpolants i);
    static float coverage(float threshold, Interpolants i);
}

public struct BlueNoisePlain : IBlueNoiseLayout
{
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord8().zw; }
    public static float2 glowUv(Interpolants i) { return i.texcoord9().xy; }
    public static float alpha(float alpha, Interpolants i) { return alpha; }
    public static float coverage(float threshold, Interpolants i) { return ditherVisible(i, threshold); }
};

/// `_SecondAlpha`: a second alpha map (19) multiplies it.
public struct BlueNoiseSecondAlpha : IBlueNoiseLayout
{
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord9().xy; }
    public static float2 glowUv(Interpolants i) { return i.texcoord9().zw; }
    public static float alpha(float alpha, Interpolants i) { return sampleMap(tex19, i.texcoord8().zw).x * alpha; }
    public static float coverage(float threshold, Interpolants i) { return ditherVisible(i, threshold); }
};

/// `_SecondAlpha_doubleside`: the same without the vertex fade (no vertex colour).
public struct BlueNoiseSecondAlphaUnfaded : IBlueNoiseLayout
{
    public static float2 dyeMaskUv(Interpolants i) { return BlueNoiseSecondAlpha.dyeMaskUv(i); }
    public static float2 glowUv(Interpolants i) { return BlueNoiseSecondAlpha.glowUv(i); }
    public static float alpha(float alpha, Interpolants i) { return BlueNoiseSecondAlpha.alpha(alpha, i); }
    public static float coverage(float threshold, Interpolants i) { return 1.0; }
};

public struct EnvBlueNoiseDyed<L : IBlueNoiseLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = i.texcoord7();
        float4 base = sampleMap(albedo, set0.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), L.dyeMaskUv(i));
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord8().xy, set0.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = env::propGlow(L.glowUv(i), threshold);
        s.coverage = L.coverage(threshold, i);
        s.alpha = L.alpha(saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + base.a), i);
        return s;
    }
};
