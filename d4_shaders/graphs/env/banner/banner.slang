// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scene's banners and cloth (`scene_def_gbuff_basic_vertanim_banner_alphatest`
// and its two-sided variant): the scene's world-dyed surface, each map on a UV
// set of its own, an alpha map, and light passing through the cloth.

#include "prelude.slangh"

/// The emissive map (sharpened where UseSharpen says), flickering along TEXCOORD14.x.
public struct BannerGlowFlicker : IBannerGlow
{
    public static BannerLayout uvs(Interpolants i) { return BannerLayout.emissive(i); }
    public static float glow(BannerLayout uv, Interpolants i)
    {
        float mask = env::sharpenedMask(sampleMap(emissiveMaskMap, uv.own.maps.emissive).x);
        return (mat(EnvEmissiveMultiplier) + mask * env::flicker(uv.flickerPhase)) * mask;
    }
};

/// The banners: the scene's colour (world dye, HSV shift on the tinted colour,
/// brightness, Helltide), an alpha map, and a translucency colour from its own
/// map (or the map's luma on a flat colour) where that map is bright enough.
public struct EnvBanner<G : IBannerGlow> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BannerLayout at = G.uvs(i);
        env::OwnUvs uv = at.own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float glow = G.glow(at, i);
        float3 color = env::bannerColor(base, glow, uv.maps.dyeMask, i);
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = saturate(lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float threshold = ditherThreshold(i.position().xy);
        float a = lerp(base.a, sampleMap(env::alphaTestMap, at.alphaMap).x, mat(AlphaTextureInfluence));

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(mat(AlphaScalar) * a) * mat(AlphaScalar);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Uvs maps = G.uvs(i).own.maps;
        return env::bannerTranslucency(i, maps.albedo, maps.dyeMask);
    }
};

/// Where a blue-noise banner's maps sit, and what masks its alpha: perm 4 adds
/// an alpha mask and moves the dye's mask and roughness up.
public interface IBannerNoise
{
    static BannerLayout uvs(Interpolants i);
    static float alpha(float alpha, BannerLayout uv);
}

public struct BannerNoisePlain : IBannerNoise
{
    public static BannerLayout uvs(Interpolants i) { return BannerLayout.blueNoise(i); }
    public static float alpha(float alpha, BannerLayout uv) { return alpha; }
};

public struct BannerNoiseMasked : IBannerNoise
{
    public static BannerLayout uvs(Interpolants i) { return BannerLayout.blueNoiseMasked(i); }
    public static float alpha(float alpha, BannerLayout uv) { return sampleMap(env::bannerAlphaMaskMap, uv.alphaMap).x * alpha; }
};

/// `scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided`: the
/// banner without the HSV shift or alpha map, its alpha eaten by the blue noise.
public struct EnvBannerBlueNoise<L : IBannerNoise> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BannerLayout at = L.uvs(i);
        env::OwnUvs uv = at.own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = saturate(env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);
        float alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = L.alpha(alpha, at);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Uvs maps = L.uvs(i).own.maps;
        return env::bannerTranslucency(i, maps.albedo, maps.dyeMask);
    }
};
