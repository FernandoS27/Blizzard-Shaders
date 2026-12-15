// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3`: EnvIgcBlood's colours and
// translucency, blended by sharper rims and the vertex animation's weighted
// colour (TEXCOORD8), which also lights the blood; the vertex colour cuts it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvIgcBloodVat : ID4ViewTranslucentGraph
{
    /// One minus the facing of the view.
    static float rim(D4Interpolants i)
    {
        float3 view = normalize(-i.viewPosition());
        return 1.0 - dot(normalize(view), normalize(i.viewNormal()));
    }

    /// The vertex colour's largest weighted channel.
    static float wet(D4Interpolants i)
    {
        float4 c = i.texcoord8();
        return max(max(mat(VertColorMultR) * c.x, mat(VertColorMultG) * c.y), mat(VertColorMultB) * c.z);
    }

    static float lit(D4Interpolants i) { return clamp(pow(rim(i), 1.0) * 3.0, 0.0, 1.0); }

    public static D4Surface evaluate(D4Interpolants i)
    {
        float r = rim(i);
        float glow = (mat(IGCLerpMin) + pow(r, 2.0) * mat(FresnelPower)) + (mat(IGCLerpMax) - mat(IGCLerpMin)) * wet(i);

        D4Surface s;
        s.albedo = lerp(mat(IGCBloodColor1).xyz, mat(IGCBloodColor2).xyz, clamp(pow(r, 5.0) * 3.0, 0.0, 1.0));
        s.roughness = lerp(mat(Roughness), mat(RoughnessMax), lit(i));
        s.metal = round(mat(Metalness) * 7.0) * 0.125490203 + round(mat(IGCSpecularIntensity) * 31.0) * 0.00392156886;
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = glow * 0.550000012 * mat(EmissiveMultiplier);
        s.coverage = (d4DitherNoise(i.position().xy) > 1.0 ? 0.0 : 1.0) * i.color0().x;
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4ClearLight(lerp(mat(TranslucencyMin).xyz, mat(TranslucencyMax).xyz, max(wet(i) * 3.0, lit(i))));
    }
};
