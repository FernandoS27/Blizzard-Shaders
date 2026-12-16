// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_banner_forcesim_alphatest`: the blue-noise
// banner's surface (EnvBannerBlueNoise) on sets of its own, its alpha scaled,
// unclamped and uneaten.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvBannerForceSim : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(), uv12 = i.texcoord12();
        float2 uv = uv9.zw;
        float4 base = sampleMap(albedo, uv);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv12.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, uv12.zw)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, uv9.xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, uv10.xy), uv11.xy, uv10.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, uv11.zw)).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::bannerTranslucency(i, i.texcoord9().zw, i.texcoord12().xy);
    }
};
