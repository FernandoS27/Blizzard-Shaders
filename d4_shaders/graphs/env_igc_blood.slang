// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' blood (`IGC_actor_blood_mbVAT` and `_mbVAT3`): no maps. Two
// colours and two translucency colours, each pair blended by a fresnel.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvIgcBlood : ID4ViewTranslucentGraph
{
    /// The fresnel, its half-lambert form scaled by FresnelPower.
    static float fresnel(D4Interpolants i)
    {
        float3 view = normalize(-i.viewPosition());
        float d = dot(normalize(view), normalize(i.viewNormal()));
        return clamp((pow(1.0 - d, 1.0) * 0.5 + 0.5) * mat(FresnelPower), 0.0, 1.0);
    }

    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s;
        s.albedo = lerp(mat(IGCBloodColor1).xyz, mat(IGCBloodColor2).xyz, fresnel(i));
        s.roughness = mat(Roughness);
        s.metal = round(mat(Metalness) * 7.0) * 0.125490203 + round(mat(IGCSpecularIntensity) * 31.0) * 0.00392156886;
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(Emissive);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }

    /// The translucency colour (gamma 1/2.2, x and z in 4 bits), RT1.w left 0.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float3 c = pow(lerp(mat(TranslucencyMin).xyz, mat(TranslucencyMax).xyz, fresnel(i)), 0.454545438);
        return float4(round(c.x * 15.0) * 0.0627451017 + 0.0470588244, 0.0, max(0.00392156886, c.y),
                      round(c.z * 15.0) * 0.0627451017 + 0.0156862754);
    }
};
