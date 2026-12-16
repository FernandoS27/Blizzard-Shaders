// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' banners (`prop_def_gbuff_basic_vertanim_banner_alphatest` and its
// two-sided variant): the scene banner's world-dyed surface without its HSV shift
// or alpha map, the props' hit flash, and light passing through the cloth.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropBanner : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().zw;
        float4 base = sampleMap(albedo, uv);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord11().xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, i.texcoord11().zw)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord8().xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord9().xy), i.texcoord10().xy, i.texcoord9().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord10().zw)).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = mat(AlphaScalar) * base.a;
        env::propHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::bannerTranslucency(i, i.texcoord8().zw, i.texcoord11().xy);
    }
};
