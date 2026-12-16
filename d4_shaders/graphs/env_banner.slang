// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scene's banners and cloth (`scene_def_gbuff_basic_vertanim_banner_alphatest`
// and its two-sided variant): the scene's world-dyed surface, each map on a UV
// set of its own, an alpha map, and light passing through the cloth.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// A map's UV: the main set, or the map's own transformed set where
/// StandardTextureUVType is not 0.
float2 standardUv(float2 main, float2 own) { return mat(StandardTextureUVType) == UvSet.First ? main : own; }

/// The base colour before its tint: the world dye where it is on, then the
/// emissive colour by the glow's mask.
float3 bannerColor<G : IBannerGlow>(float4 base, float glow, Interpolants i)
{
    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), G.dyeMaskUv(i));
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    return lerp(color, mat(EmissiveColor).xyz, pow(saturate(glow), mat(EnvEmisMaskPower)));
}

/// The targets' w for light passing through a surface where @p on: a colour
/// (gamma 1/2.2, x and z in 4 bits over a fixed thickness and strength), and
/// RT1.w a third where it is on.
float4 thinTranslucency(bool on, float3 color)
{
    float4 w = float4(0.0, 0.0, 0.0, 0.0);
    if (on)
        w = gbuffer::translucencyLanes(color);
    w.y = (on ? 1.0 : 0.0) * gbuffer::kShadingIdStep;
    return w;
}

/// thinTranslucency where the translucency map @p map is bright enough.
float4 thinTranslucency(float4 map, float3 color)
{
    return thinTranslucency((saturate(lumaRec709(map.rgb) * 30.0) < 0.100000001 ? 0.0 : 1.0) > 0.5, color);
}

/// The translucency map @p map's tint: its colour where ColorFromTranslucency is
/// on, else TranslucencyColor by three times its luma.
float3 translucencyTint(float4 map)
{
    float luma = lumaRec709(map.rgb);
    return mat(ColorFromTranslucency) > 0.5 ? map.rgb : mat(TranslucencyColor).xyz * (luma * 3.0);
}

/// A banner's light passing through: its translucency map (@p uv, the albedo's)
/// tints the world-dyed colour where the map is bright enough.
float4 bannerTranslucency(Interpolants i, float2 uv, float2 dyeMaskUv)
{
    float4 base = sampleMap(albedo, uv);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ?
        worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), dyeMaskUv) : base.rgb;
    float4 t = sampleMap(tex104, uv);
    return thinTranslucency(t, t.a * color * translucencyTint(t));
}
} // namespace diablo4::env

/// A banner's glow and the UV sets it moves: the emissive permutation adds a
/// flickering emissive map and a UV set, and the dye's mask and roughness move up.
public interface IBannerGlow
{
    static float glow(Interpolants i);
    static float2 dyeMaskUv(Interpolants i);
    static float2 roughnessUv(Interpolants i);
}

public struct BannerGlowNone : IBannerGlow
{
    public static float glow(Interpolants i) { return 0.0; }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord13().xy; }
};

/// The emissive map (sharpened where UseSharpen says), flickering along TEXCOORD14.x.
public struct BannerGlowFlicker : IBannerGlow
{
    public static float glow(Interpolants i)
    {
        float mask = env::sharpenedMask(sampleMap(tex86, i.texcoord12().zw).x);
        return (mat(EnvEmissiveMultiplier) + mask * env::flicker(i.texcoord14().x)) * mask;
    }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord13().zw; }
};

/// The banners: the scene's colour (world dye, HSV shift on the tinted colour,
/// brightness, Helltide), an alpha map, and a translucency colour from its own
/// map (or the map's luma on a flat colour) where that map is bright enough.
public struct EnvBanner<G : IBannerGlow> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord10().zw;
        float4 base = sampleMap(albedo, uv);
        float glow = G.glow(i);
        float3 color = env::bannerColor<G>(base, glow, i);
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = saturate(lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float threshold = ditherThreshold(i.position().xy);
        float a = lerp(base.a, sampleMap(tex19, i.texcoord7().xy).x, mat(AlphaTextureInfluence));
        float4 aoSets = i.texcoord11();

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, G.roughnessUv(i))).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord9().xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord9().zw), aoSets.zw, aoSets.xy)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord12().xy)).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(mat(AlphaScalar) * a) * mat(AlphaScalar);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::bannerTranslucency(i, i.texcoord10().zw, G.dyeMaskUv(i));
    }
};

/// Where a blue-noise banner's maps sit, and what masks its alpha: perm 4 adds
/// an alpha map (tex87) and moves the dye's mask and roughness up.
public interface IBannerNoiseLayout
{
    static float2 dyeMaskUv(Interpolants i);
    static float2 roughnessUv(Interpolants i);
    static float alpha(float alpha, Interpolants i);
}

public struct BannerNoisePlain : IBannerNoiseLayout
{
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord12().xy; }
    public static float alpha(float alpha, Interpolants i) { return alpha; }
};

public struct BannerNoiseMasked : IBannerNoiseLayout
{
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord12().zw; }
    public static float alpha(float alpha, Interpolants i) { return sampleMap(tex87, i.texcoord11().zw).x * alpha; }
};

/// `scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided`: the
/// banner without the HSV shift or alpha map, its alpha eaten by the blue noise.
public struct EnvBannerBlueNoise<L : IBannerNoiseLayout> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().zw;
        float4 base = sampleMap(albedo, uv);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), L.dyeMaskUv(i));
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);
        float alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, L.roughnessUv(i))).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord8().xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord8().zw), i.texcoord10().xy, i.texcoord10().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord11().xy)).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = L.alpha(alpha, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::bannerTranslucency(i, i.texcoord9().zw, L.dyeMaskUv(i));
    }
};
