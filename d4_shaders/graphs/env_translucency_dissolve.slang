// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_physicalTranslucency_dissolve`: EnvPropDissolve's surface on
// other UV sets, without the HSV shift, passing light through as the layered
// physical translucency does.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// d4DissolveDirection with the sphere's corner summed from the translation.
float d4DissolveDirectionCentred(D4Interpolants i)
{
    float3 p = float3(0.0, 0.0, 0.0);
    if (mat(DirectionalDissolveSpace) == 0.0)
    {
        p = (i.texcoord7().xyz - d4BoundsMin().xyz) / (d4BoundsMax().xyz - d4BoundsMin().xyz);
    }
    else if (mat(DirectionalDissolveSpace) == 1.0)
    {
        float4x4 m = d4InverseView();
        float4 sphere = i.texcoord8();
        float3 translation = float3(m[0].w, m[1].w, m[2].w);
        p = (translation + sphere.w + mul((float3x3)m, i.viewPosition()) - sphere.xyz) / (sphere.w * 2.0);
    }
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return saturate(abs(dot(p, dir)));
}

D4Dissolve d4DissolveCentred(D4Interpolants i, float2 mapUv)
{
    D4Dissolve d;
    d.value = lerp(1.0, d4Sample(tex19, mapUv).x, mat(AlphaTextureDissolveContribution));
    if (mat(EnvUseDirectionalDissolve) > 0.5)
    {
        float along = d4DissolveDirectionCentred(i);
        along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
        d.value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * d.value;
    }
    float run = saturate(d4AppearanceAge() * mat(Speed));
    if (mat(DissolveAnimationMethod) == 1.0)
        run = mat(AlphaDissolve);
    d.progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
    return d;
}

/// The world-dyed colour, brightened, with Helltide's desaturation.
float3 d4TranslucencyDissolveColor(D4Interpolants i)
{
    float3 base = d4Sample(albedo, i.texcoord9().zw).rgb;
    float3 dyed = d4WorldDye(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord11().zw);
    float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * mat(EnvAlbedoBrightness));
    return lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
}

public struct EnvPropTranslucencyDissolve : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
        D4Dissolve d = d4DissolveCentred(i, i.texcoord11().xy);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float4 base = d4Sample(albedo, uv01.zw);
        float threshold = d4DitherThreshold(i.position().xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.zw : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        float glow = d4PropGlow(i.texcoord12().xy, threshold);
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        emission = mat(ExposureCompensationEnabled) > 0.5 ? d4Unexposed(emission) : emission;

        float3 color = d4TranslucencyDissolveColor(i);
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == 1.0)
        {
            float2 at = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
            float2 g = d4GradientScale();
            edgeColor = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        }

        D4Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.zw, uv23.xy)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = 1.0;
        s.alpha = keep * keep * lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * d4DitherVisible(i, threshold);
        d4PropHitFlashOn(s, i);
        return s;
    }

    /// Coloured by the albedo before the edge and the hit flash.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        D4Surface plain = s;
        plain.albedo = d4TranslucencyDissolveColor(i);
        return d4Layered2Translucency(plain, i.texcoord9().xy);
    }
};
