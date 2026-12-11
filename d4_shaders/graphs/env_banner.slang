// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scene's banners and cloth (`scene_def_gbuff_basic_vertanim_banner_alphatest`
// and its two-sided variant): the scene's world-dyed surface, each map on a UV
// set of its own, an alpha map, and light passing through the cloth.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// A map's UV: the main set, or the map's own transformed set where
/// StandardTextureUVType is not 0.
float2 d4StandardUv(float2 main, float2 own) { return mat(StandardTextureUVType) == 0.0 ? main : own; }

/// A banner's glow and the UV sets it moves: the emissive permutation adds a
/// flickering emissive map and a UV set, and the dye's mask and roughness move up.
public interface IBannerGlow
{
    static float glow(D4Interpolants i);
    static float2 dyeMaskUv(D4Interpolants i);
    static float2 roughnessUv(D4Interpolants i);
}

public struct BannerGlowNone : IBannerGlow
{
    public static float glow(D4Interpolants i) { return 0.0; }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord13().xy; }
};

/// The emissive map (sharpened where UseSharpen says), flickering along TEXCOORD14.x.
public struct BannerGlowFlicker : IBannerGlow
{
    public static float glow(D4Interpolants i)
    {
        float mask = d4SharpenedMask(d4Sample(tex86, i.texcoord12().zw).x);
        return (mat(EnvEmissiveMultiplier) + mask * d4EnvFlicker(i.texcoord14().x)) * mask;
    }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord13().zw; }
};

/// The base colour before its tint: the world dye where it is on, then the
/// emissive colour by the glow's mask.
float3 d4BannerColor<G : IBannerGlow>(float4 base, float glow, D4Interpolants i)
{
    float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), G.dyeMaskUv(i));
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    return lerp(color, mat(EmissiveColor).xyz, pow(saturate(glow), mat(EnvEmisMaskPower)));
}

/// The targets' w for light passing through a surface where @p on: a colour
/// (gamma 1/2.2, x and z in 4 bits over a fixed thickness and strength), and
/// RT1.w a third where it is on.
float4 d4ThinTranslucency(bool on, float3 color)
{
    float4 w = float4(0.0, 0.0, 0.0, 0.0);
    if (on)
    {
        float3 c = pow(color, 0.454545438);
        w = float4(round(c.x * 15.0) * 0.0627451017 + 0.0470588244, 0.0, c.y,
                   round(c.z * 15.0) * 0.0627451017 + 0.0156862754);
    }
    w.y = (on ? 1.0 : 0.0) * 0.333333343;
    return w;
}

/// The banners: the scene's colour (world dye, HSV shift on the tinted colour,
/// brightness, Helltide), an alpha map, and a translucency colour from its own
/// map (or the map's luma on a flat colour) where that map is bright enough.
public struct EnvBanner<G : IBannerGlow> : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord10().zw;
        float4 base = d4Sample(albedo, uv);
        float glow = G.glow(i);
        float3 color = d4BannerColor<G>(base, glow, i);
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = saturate(lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float threshold = d4DitherThreshold(i.position().xy);
        float a = lerp(base.a, d4Sample(tex19, i.texcoord7().xy).x, mat(AlphaTextureInfluence));
        float4 aoSets = i.texcoord11();

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, G.roughnessUv(i))).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, d4StandardUv(uv, i.texcoord9().xy)).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord9().zw), aoSets.zw, aoSets.xy)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord12().xy)).xy);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = saturate(mat(AlphaScalar) * a) * mat(AlphaScalar);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4BannerTranslucency(i, i.texcoord10().zw, G.dyeMaskUv(i));
    }
};

/// A banner's light passing through: its translucency map (@p uv, the albedo's)
/// tints the world-dyed colour where the map is bright enough.
float4 d4BannerTranslucency(D4Interpolants i, float2 uv, float2 dyeMaskUv)
{
    float4 base = d4Sample(albedo, uv);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ?
        d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), dyeMaskUv) : base.rgb;
    float4 t = d4Sample(tex104, uv);
    float luma = d4LumaRec709(t.rgb);
    float3 tint = mat(ColorFromTranslucency) > 0.5 ? t.rgb : mat(TranslucencyColor).xyz * (luma * 3.0);
    bool on = (saturate(luma * 30.0) < 0.100000001 ? 0.0 : 1.0) > 0.5;
    return d4ThinTranslucency(on, t.a * color * tint);
}

/// Where a blue-noise banner's maps sit, and what masks its alpha: perm 4 adds
/// an alpha map (tex87) and moves the dye's mask and roughness up.
public interface IBannerNoiseLayout
{
    static float2 dyeMaskUv(D4Interpolants i);
    static float2 roughnessUv(D4Interpolants i);
    static float alpha(float alpha, D4Interpolants i);
}

public struct BannerNoisePlain : IBannerNoiseLayout
{
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float alpha(float alpha, D4Interpolants i) { return alpha; }
};

public struct BannerNoiseMasked : IBannerNoiseLayout
{
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float alpha(float alpha, D4Interpolants i) { return d4Sample(tex87, i.texcoord11().zw).x * alpha; }
};

/// `scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided`: the
/// banner without the HSV shift or alpha map, its alpha eaten by the blue noise.
public struct EnvBannerBlueNoise<L : IBannerNoiseLayout> : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().zw;
        float4 base = d4Sample(albedo, uv);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), L.dyeMaskUv(i));
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float threshold = d4DitherThreshold(i.position().xy);
        float alpha = saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) +
                               mat(AlphaScalar) * base.a);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, L.roughnessUv(i))).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, d4StandardUv(uv, i.texcoord8().xy)).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord8().zw), i.texcoord10().xy, i.texcoord10().zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord11().xy)).xy);
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = L.alpha(alpha, i);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4BannerTranslucency(i, i.texcoord9().zw, L.dyeMaskUv(i));
    }
};
