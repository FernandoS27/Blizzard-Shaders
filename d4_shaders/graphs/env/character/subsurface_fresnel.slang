// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_subsurface_alphatest` and its scene twin: the
// translucent standard surface with a fresnel colour added under the AO, and
// the light it passes dimmed by the AO.

#include "prelude.slangh"
__include "graphs/env/scene/basic_translucent";

public struct EnvSubsurfaceFresnel : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs own = SceneTranslucentLayout.uvs(i).own;
        float2 uv = own.maps.albedo;
        float4 base = sampleMap(albedo, uv);
        float3 n = unpackNormal(sampleMap(normal, env::standardUv(uv, own.normal)).xy);
        float d = saturate(dot(normalize(-i.viewPosition()), tangentToView(n, i)));
        float rim = powExp2(1.0 - d, mat(F1Power)) * mat(F1Strength) + powExp2(d, mat(F2Power)) * mat(F2Strength);
        float fresnel = saturate(toSigned(rim));
        fresnel = matOn(FresnelInverse) ? 1.0 - fresnel : fresnel;
        float occlusion = sampleMap(ao, env::occlusionUv(env::standardUv(uv, own.ao), own.maps.aoThird, own.maps.aoSecond)).x;

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), own.maps.dyeMask);
        float3 color = (matOn(EnvWorldDyeActive) ? dyed : base.rgb) +
                       (fresnel * mat(FresnelColorPropScene).xyz) * occlusion;
        color = saturate(color * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, own.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, own.metal)).x);
        s.ao = occlusion;
        s.normal = n;
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 t = sampleMap(env::translucencyMap, SceneTranslucentLayout.uvs(i).translucency);
        return env::thinTranslucency(t, (t.a * s.ao) * env::translucencyTint(t));
    }
};
