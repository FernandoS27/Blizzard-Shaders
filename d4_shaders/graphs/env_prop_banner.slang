// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' banners (`prop_def_gbuff_basic_vertanim_banner_alphatest` and its
// two-sided variant): the scene banner's world-dyed surface without its HSV shift
// or alpha map, the props' hit flash, and light passing through the cloth.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropBanner : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().zw;
        float4 base = d4Sample(albedo, uv);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord11().xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, i.texcoord11().zw)).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, d4StandardUv(uv, i.texcoord8().xy)).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord9().xy), i.texcoord10().xy, i.texcoord9().zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord10().zw)).xy);
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = mat(AlphaScalar) * base.a;
        d4PropHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4BannerTranslucency(i, i.texcoord8().zw, i.texcoord11().xy);
    }
};
