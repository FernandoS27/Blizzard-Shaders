// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The soft banners (`scene_def_gsoft_basic_alphablend_doublesided_vertanim_banner` and the
// props'): the blue-noise banners' maps, the world-dyed colour without an HSV shift, and an
// alpha the soft edge fades, which the pass tests and blends by.

#include "prelude.slangh"

/// What a soft banner adds to its surface: the scenes' nothing, the props' glow floor and
/// hit flash.
public interface ISoftBannerKind
{
    static void finish(inout Surface s, float threshold, Interpolants i);
}

public struct SoftBannerScene : ISoftBannerKind
{
    public static void finish(inout Surface s, float threshold, Interpolants i) { s.emission = 0.0; }
};

public struct SoftBannerProp : ISoftBannerKind
{
    public static void finish(inout Surface s, float threshold, Interpolants i)
    {
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        env::propHitFlashOn(s, i);
    }
};

/// BannerLayout.blueNoise's maps, each on its own set where StandardTextureUVType says; the
/// albedo's alpha scaled by AlphaScalar and faded by the soft edge.
public struct EnvSoftBannerOf<K : ISoftBannerKind> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = BannerLayout.blueNoise(i).own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = env::softPlainAlbedo(env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i));
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = mat(AlphaScalar) * base.a * env::softEdge(i);
        K.finish(s, threshold, i);
        return s;
    }
};

public typealias EnvSoftBanner = EnvSoftBannerOf<SoftBannerScene>;
public typealias EnvSoftPropBanner = EnvSoftBannerOf<SoftBannerProp>;
