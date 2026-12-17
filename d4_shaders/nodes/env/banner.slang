// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The banners' shared pieces: their UV sets, the glow a permutation adds, the dyed
// colour and the light passing through.

#include "prelude.slangh"

/// A banner's sets: its own maps (StandardTextureUVType picks the albedo's for all),
/// the alpha map's and the flicker's phase.
public struct BannerLayout
{
    public env::OwnUvs own;
    public float2 alphaMap;
    public float flickerPhase;

    /// EnvBanner's: the alpha map on TEXCOORD7.xy, metal and the occlusion's own on 9,
    /// the albedo on 10.zw, the occlusion's second and third sets on 11, the normal on
    /// 12.xy, the dye's mask on 12.zw, the roughness on 13.xy.
    public static BannerLayout plain(Interpolants i)
    {
        BannerLayout u;
        u.alphaMap = i.texcoord7().xy;
        split(i.texcoord9(), u.own.metal, u.own.ao);
        u.own.maps.albedo = i.texcoord10().zw;
        split(i.texcoord11(), u.own.maps.aoSecond, u.own.maps.aoThird);
        split(i.texcoord12(), u.own.normal, u.own.maps.dyeMask);
        u.own.roughness = i.texcoord13().xy;
        return u;
    }

    /// The emissive permutation's: the emissive map takes 12.zw, the dye's mask and
    /// the roughness move up to 13, the flicker's phase sits on 14.x.
    public static BannerLayout emissive(Interpolants i)
    {
        BannerLayout u;
        u.alphaMap = i.texcoord7().xy;
        split(i.texcoord9(), u.own.metal, u.own.ao);
        u.own.maps.albedo = i.texcoord10().zw;
        split(i.texcoord11(), u.own.maps.aoSecond, u.own.maps.aoThird);
        split(i.texcoord12(), u.own.normal, u.own.maps.emissive);
        split(i.texcoord13(), u.own.maps.dyeMask, u.own.roughness);
        u.flickerPhase = i.texcoord14().x;
        return u;
    }

    /// The blue-noise banners': metal and the occlusion's own on TEXCOORD8, the albedo
    /// on 9.zw, the occlusion's third and second sets on 10, the normal on 11.xy, the
    /// dye's mask on 11.zw, the roughness on 12.xy.
    public static BannerLayout blueNoise(Interpolants i)
    {
        BannerLayout u;
        split(i.texcoord8(), u.own.metal, u.own.ao);
        u.own.maps.albedo = i.texcoord9().zw;
        split(i.texcoord10(), u.own.maps.aoThird, u.own.maps.aoSecond);
        split(i.texcoord11(), u.own.normal, u.own.maps.dyeMask);
        u.own.roughness = i.texcoord12().xy;
        return u;
    }

    /// Perm 4's: an alpha mask takes 11.zw, the dye's mask and the roughness move up to 12.
    public static BannerLayout blueNoiseMasked(Interpolants i)
    {
        BannerLayout u;
        split(i.texcoord8(), u.own.metal, u.own.ao);
        u.own.maps.albedo = i.texcoord9().zw;
        split(i.texcoord10(), u.own.maps.aoThird, u.own.maps.aoSecond);
        split(i.texcoord11(), u.own.normal, u.alphaMap);
        split(i.texcoord12(), u.own.maps.dyeMask, u.own.roughness);
        return u;
    }
};

namespace diablo4::env
{
/// The base colour before its tint: the world dye where it is on, then the
/// emissive colour by the glow's mask.
float3 bannerColor(float4 base, float glow, float2 dyeMaskUv, Interpolants i)
{
    float3 color = dyedAlbedo(base.rgb, dyeMaskUv, i);
    return lerp(color, mat(EmissiveColor).xyz, pow(saturate(glow), mat(EnvEmisMaskPower)));
}

/// A banner's light passing through: its translucency map (@p uv, the albedo's)
/// tints the world-dyed colour where the map is bright enough.
float4 bannerTranslucency(Interpolants i, float2 uv, float2 dyeMaskUv)
{
    float4 base = sampleMap(albedo, uv);
    float3 color = matOn(EnvWorldDyeActive) ?
        worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), dyeMaskUv) : base.rgb;
    float4 t = sampleMap(translucencyMap, uv);
    return thinTranslucency(t, t.a * color * translucencyTint(t));
}
} // namespace diablo4::env

/// A banner's glow and the sets it reads: the emissive permutation adds a
/// flickering emissive map and a UV set, and the dye's mask and roughness move up.
public interface IBannerGlow
{
    static BannerLayout uvs(Interpolants i);
    static float glow(BannerLayout uv, Interpolants i);
}

public struct BannerGlowNone : IBannerGlow
{
    public static BannerLayout uvs(Interpolants i) { return BannerLayout.plain(i); }
    public static float glow(BannerLayout uv, Interpolants i) { return 0.0; }
};
