// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_bluenoise_vertanim_banner_alphatest_doubleSided_fresnel`:
// the blue-noise banner, its colour boosted by a fresnel on the vertex normal,
// dithered away near the camera.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvBannerBlueNoiseFresnel : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().zw;
        float4 base = d4Sample(albedo, uv);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord11().zw);

        // The fresnel (both sides where FresnelDoubleSided, inverted where FresnelInverse) scales the colour.
        float3 view = normalize(-i.viewPosition());
        float d = dot(normalize(view), normalize(i.viewNormal()));
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float fresnel = saturate(pow((1.0 - d) - (abs(d) - d) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
        fresnel = saturate(ceil(mat(FresnelInverse))) * (fresnel * -2.0 + 1.0) + fresnel;
        float3 color = ((mat(EnvFresnelColorBoost) - 1.0) * fresnel + 1.0) * (mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb);
        color = saturate(saturate(color) * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        float noise = d4DitherNoise(i.position().xy);
        float visible = d4DitherVisible(i, threshold);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, i.texcoord12().xy)).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, d4StandardUv(uv, i.texcoord8().xy)).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord8().zw), i.texcoord10().xy, i.texcoord10().zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord11().xy)).xy);
        s.emission = 0.0;
        s.coverage = visible * visible * d4NearMask(i, noise);
        s.alpha = saturate(noise * -0.899999976 * mat(BluenoiseAlphaMult) + mat(AlphaScalar) * base.a);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4BannerTranslucency(i, i.texcoord9().zw, i.texcoord11().zw);
    }
};
