// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided_fresnel`:
// the blue-noise banner, its colour boosted by a fresnel on the vertex normal,
// dithered away near the camera.

#include "prelude.slangh"
__include "graphs/env/banner/banner";

public struct EnvBannerBlueNoiseFresnel : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = BannerLayout.blueNoise(i).own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv.maps.dyeMask);

        // The fresnel (both sides where FresnelDoubleSided, inverted where FresnelInverse) scales the colour.
        float3 view = normalize(-i.viewPosition());
        float d = dot(normalize(view), normalize(i.viewNormal()));
        float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float fresnel = saturate(pow((1.0 - d) - (abs(d) - d) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
        fresnel = invertBy(fresnel, asSwitch(mat(FresnelInverse)));
        float3 color = ((mat(EnvFresnelColorBoost) - 1.0) * fresnel + 1.0) * (matOn(EnvWorldDyeActive) ? dyed : base.rgb);
        color = saturate(saturate(color) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float noise = ditherNoise(i.position().xy);
        float visible = ditherVisible(i, threshold);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = 0.0;
        s.coverage = visible * visible * env::nearMask(i, noise);
        s.alpha = saturate(blueNoiseAlphaCut(noise) + mat(AlphaScalar) * base.a);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Uvs maps = BannerLayout.blueNoise(i).own.maps;
        return env::bannerTranslucency(i, maps.albedo, maps.dyeMask);
    }
};
