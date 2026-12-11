// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world-dyed surfaces whose alpha the blue noise eats into
// (`scene_def_gbuff_basic_bluenoise_alphatest_doublesided`, the props'
// `_SecondAlpha`): no HSV shift, no hit flash, the emissive map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where a blue-noise program's dye mask and emissive map sit, and what else masks
/// its alpha and coverage. The albedo and occlusion sets are TEXCOORD7 and 8.
public interface IBlueNoiseLayout
{
    static float2 dyeMaskUv(D4Interpolants i);
    static float2 glowUv(D4Interpolants i);
    static float alpha(float alpha, D4Interpolants i);
    static float coverage(float threshold, D4Interpolants i);
}

public struct BlueNoisePlain : IBlueNoiseLayout
{
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord8().zw; }
    public static float2 glowUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float alpha(float alpha, D4Interpolants i) { return alpha; }
    public static float coverage(float threshold, D4Interpolants i) { return d4DitherVisible(i, threshold); }
};

/// `_SecondAlpha`: a second alpha map (19) multiplies it.
public struct BlueNoiseSecondAlpha : IBlueNoiseLayout
{
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float2 glowUv(D4Interpolants i) { return i.texcoord9().zw; }
    public static float alpha(float alpha, D4Interpolants i) { return d4Sample(tex19, i.texcoord8().zw).x * alpha; }
    public static float coverage(float threshold, D4Interpolants i) { return d4DitherVisible(i, threshold); }
};

/// `_SecondAlpha_doubleside`: the same without the vertex fade (no vertex colour).
public struct BlueNoiseSecondAlphaUnfaded : IBlueNoiseLayout
{
    public static float2 dyeMaskUv(D4Interpolants i) { return BlueNoiseSecondAlpha.dyeMaskUv(i); }
    public static float2 glowUv(D4Interpolants i) { return BlueNoiseSecondAlpha.glowUv(i); }
    public static float alpha(float alpha, D4Interpolants i) { return BlueNoiseSecondAlpha.alpha(alpha, i); }
    public static float coverage(float threshold, D4Interpolants i) { return 1.0; }
};

public struct EnvBlueNoiseDyed<L : IBlueNoiseLayout> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = i.texcoord7();
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), L.dyeMaskUv(i));
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, i.texcoord8().xy, set0.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = d4PropGlow(L.glowUv(i), threshold);
        s.coverage = L.coverage(threshold, i);
        s.alpha = L.alpha(saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) + base.a), i);
        return s;
    }
};
