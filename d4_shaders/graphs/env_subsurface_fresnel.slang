// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_subsurface_alphatest` and its scene twin: the
// translucent standard surface with a fresnel colour added under the AO, and
// the light it passes dimmed by the AO.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSubsurfaceFresnel : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float4 base = sampleMap(albedo, uv);
        float3 n = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord9().zw)).xy);
        float d = saturate(dot(normalize(-i.viewPosition()), tangentToView(n, i)));
        float rim = powExp2(1.0 - d, mat(F1Power)) * mat(F1Strength) + powExp2(d, mat(F2Power)) * mat(F2Strength);
        float fresnel = saturate(rim * 2.0 - 1.0);
        fresnel = mat(FresnelInverse) > 0.5 ? 1.0 - fresnel : fresnel;
        float occlusion = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord7().zw), i.texcoord8().zw, i.texcoord9().xy)).x;

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord10().zw);
        float3 color = (mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) +
                       (fresnel * mat(FresnelColorPropScene).xyz) * occlusion;
        color = saturate(color * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, i.texcoord11().xy)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord7().xy)).x);
        s.ao = occlusion;
        s.normal = n;
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 t = sampleMap(tex104, i.texcoord10().xy);
        return env::thinTranslucency(t, (t.a * s.ao) * env::translucencyTint(t));
    }
};
