// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' blood (`IGC_actor_blood_mbVAT` and `_mbVAT3`): no maps. Two
// colours and two translucency colours, each pair blended by a fresnel.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvIgcBlood : IViewTranslucentGraph
{
    /// The fresnel, its half-lambert form scaled by FresnelPower.
    static float fresnel(Interpolants i)
    {
        float3 view = normalize(-i.viewPosition());
        float d = dot(normalize(view), normalize(i.viewNormal()));
        return clamp((pow(1.0 - d, 1.0) * 0.5 + 0.5) * mat(FresnelPower), 0.0, 1.0);
    }

    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        s.albedo = lerp(mat(IGCBloodColor1).xyz, mat(IGCBloodColor2).xyz, fresnel(i));
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetalOver(mat(Metalness), mat(IGCSpecularIntensity));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(Emissive);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }

    /// The translucency colour (gamma 1/2.2, x and z in 4 bits), RT1.w left 0.
    public static float4 translucency(Surface s, Interpolants i)
    {
        return gbuffer::translucencyLanesLit(lerp(mat(TranslucencyMin).xyz, mat(TranslucencyMax).xyz, fresnel(i)));
    }
};
