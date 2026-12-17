// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_banner_forcesim_alphatest`: the blue-noise
// banner's surface (EnvBannerBlueNoise) on sets of its own, its alpha scaled,
// unclamped and uneaten.

#include "prelude.slangh"
__include "graphs/env/banner/banner";

/// The simulated banners' sets: env::subUvs on TEXCOORD9-12.
public struct ForceSimLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        return env::subUvs(i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12());
    }
};

public struct EnvBannerForceSim : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = ForceSimLayout.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = saturate(env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i) * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Uvs maps = ForceSimLayout.uvs(i).maps;
        return env::bannerTranslucency(i, maps.albedo, maps.dyeMask);
    }
};
