// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3`: EnvIgcBlood's colours and
// translucency, blended by sharper rims and the vertex animation's weighted
// colour (TEXCOORD8), which also lights the blood; the vertex colour cuts it.

#include "prelude.slangh"
__include "graphs/env/scene/variants";

/// The blood's vertex weights, on TEXCOORD8.
public struct BloodVatUvs
{
    public static float4 weights(Interpolants i) { return i.texcoord8(); }
};

public struct EnvIgcBloodVat : IViewTranslucentGraph
{
    static const float kRimGain = 3.0, kColorRimPower = 5.0, kGlowScale = 0.55, kWetGain = 3.0;

    /// One minus the facing of the view.
    static float rim(Interpolants i)
    {
        float3 view = normalize(-i.viewPosition());
        return 1.0 - dot(normalize(view), normalize(i.viewNormal()));
    }

    /// The vertex colour's largest weighted channel.
    static float wet(Interpolants i)
    {
        float4 c = BloodVatUvs.weights(i);
        return max(max(mat(VertColorMultR) * c.x, mat(VertColorMultG) * c.y), mat(VertColorMultB) * c.z);
    }

    static float lit(Interpolants i) { return clamp(pow(rim(i), 1.0) * kRimGain, 0.0, 1.0); }

    public static Surface evaluate(Interpolants i)
    {
        float r = rim(i);
        float glow = (mat(IGCLerpMin) + pow(r, 2.0) * mat(FresnelPower)) + (mat(IGCLerpMax) - mat(IGCLerpMin)) * wet(i);

        Surface s;
        s.albedo = lerp(mat(IGCBloodColor1).xyz, mat(IGCBloodColor2).xyz, clamp(pow(r, kColorRimPower) * kRimGain, 0.0, 1.0));
        s.roughness = lerp(mat(Roughness), mat(RoughnessMax), lit(i));
        s.metal = gbuffer::encodeMetalOver(mat(Metalness), mat(IGCSpecularIntensity));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = glow * kGlowScale * mat(EmissiveMultiplier);
        s.coverage = (ditherNoise(i.position().xy) > 1.0 ? 0.0 : 1.0) * i.color0().x;
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::clearLight(lerp(mat(TranslucencyMin).xyz, mat(TranslucencyMax).xyz, max(wet(i) * kWetGain, lit(i))));
    }
};
