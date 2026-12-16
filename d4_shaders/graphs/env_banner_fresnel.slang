// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided_fresnel`:
// the blue-noise banner, its colour boosted by a fresnel on the vertex normal,
// dithered away near the camera.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvBannerBlueNoiseFresnel : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().zw;
        float4 base = sampleMap(albedo, uv);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord11().zw);

        // The fresnel (both sides where FresnelDoubleSided, inverted where FresnelInverse) scales the colour.
        float3 view = normalize(-i.viewPosition());
        float d = dot(normalize(view), normalize(i.viewNormal()));
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float fresnel = saturate(pow((1.0 - d) - (abs(d) - d) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
        fresnel = invertBy(fresnel, asSwitch(mat(FresnelInverse)));
        float3 color = ((mat(EnvFresnelColorBoost) - 1.0) * fresnel + 1.0) * (mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb);
        color = saturate(saturate(color) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float noise = ditherNoise(i.position().xy);
        float visible = ditherVisible(i, threshold);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, i.texcoord12().xy)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord8().xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord8().zw), i.texcoord10().xy, i.texcoord10().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord11().xy)).xy);
        s.emission = 0.0;
        s.coverage = visible * visible * env::nearMask(i, noise);
        s.alpha = saturate(blueNoiseAlphaCut(noise) + mat(AlphaScalar) * base.a);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::bannerTranslucency(i, i.texcoord9().zw, i.texcoord11().zw);
    }
};
