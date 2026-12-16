// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_subsurface_alphatest` and its scene twin: the
// translucent standard surface with a fresnel colour added under the AO, and
// the light it passes dimmed by the AO.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSubsurfaceFresnel : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float4 base = d4Sample(albedo, uv);
        float3 n = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord9().zw)).xy);
        float d = saturate(dot(normalize(-i.viewPosition()), d4TangentToView(n, i)));
        float rim = d4Pow(1.0 - d, mat(F1Power)) * mat(F1Strength) + d4Pow(d, mat(F2Power)) * mat(F2Strength);
        float fresnel = saturate(rim * 2.0 - 1.0);
        fresnel = mat(FresnelInverse) > 0.5 ? 1.0 - fresnel : fresnel;
        float occlusion = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord7().zw), i.texcoord8().zw, i.texcoord9().xy)).x;

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord10().zw);
        float3 color = (mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) +
                       (fresnel * mat(FresnelColorPropScene).xyz) * occlusion;
        color = saturate(color * mat(EnvAlbedoBrightness));

        D4Surface s;
        s.albedo = d4HelltideDesaturate(color);
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, i.texcoord11().xy)).x, mat(EnvRoughnessLerp));
        s.metal = d4BoostedMetal(d4Sample(metal, d4StandardUv(uv, i.texcoord7().xy)).x);
        s.ao = occlusion;
        s.normal = n;
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float4 t = d4Sample(tex104, i.texcoord10().xy);
        return d4ThinTranslucency(t, (t.a * s.ao) * d4TranslucencyTint(t));
    }
};
