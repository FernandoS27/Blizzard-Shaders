// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' dissolving surface (`prop_def_gbuff_basic_dissolve`): the props'
// standard surface, cut away by a dissolve that a map and a direction drive,
// with a glowing, coloured edge.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifndef D4_S_gradientSampler
#define D4_S_gradientSampler s0
#endif
/// The sampler the edge's colour gradient (tex89) is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_gradientSampler, 2)]]
#endif
SamplerState gradientSampler : register(D4_S_gradientSampler);

/// The dissolve edge's colour: AlphaDissolveEdgeColor, or where DissolveEdgeColorMode
/// is 1 the gradient's at 1 - @p edge.
public float3 d4DissolveEdgeColor(float edge)
{
    float3 color = mat(AlphaDissolveEdgeColor).xyz;
    if (mat(DissolveEdgeColorMode) == 1.0)
        color = d4SampleWith(tex89, gradientSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;
    return color;
}

/// Where along EnvDir a pixel sits, 0..1: in the appearance's bounds
/// (DirectionalDissolveSpace 0) or in a world sphere (1, centre and radius
/// from the vertex program).
float d4DissolveDirection(D4Interpolants i)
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
        p = ((sphere.w - sphere.xyz) + translation + mul((float3x3)m, i.viewPosition())) / (sphere.w * 2.0);
    }
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return saturate(abs(dot(p, dir)));
}

/// The dissolve's two sides: where the surface stands (`value`) and how far
/// the dissolve has run (`progress`); a pixel is kept while value < progress.
struct D4Dissolve
{
    float value, progress;
}

D4Dissolve d4Dissolve(D4Interpolants i, float2 mapUv)
{
    D4Dissolve d;
    d.value = lerp(1.0, d4Sample(tex19, mapUv).x, mat(AlphaTextureDissolveContribution));
    if (mat(EnvUseDirectionalDissolve) > 0.5)
    {
        float along = d4DissolveDirection(i);
        along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
        d.value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * d.value;
    }
    float run = saturate(d4AppearanceAge() * mat(Speed));
    if (mat(DissolveAnimationMethod) == 1.0)
        run = mat(AlphaDissolve);
    d.progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
    return d;
}

/// The props' standard surface under the dissolve; UseDissolveEdge lays a
/// colour (flat, or read along a gradient) and a glow on the band the
/// dissolve is about to take.
public struct EnvPropDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        D4Dissolve d = d4Dissolve(i, uv23.zw);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float4 base = d4Sample(albedo, uv01.xy);
        float threshold = d4DitherThreshold(i.position().xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        float glow = d4PropGlow(uv45.zw, threshold);
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        emission = mat(ExposureCompensationEnabled) > 0.5 ? d4Unexposed(emission) : emission;

        float3 color = d4PropAlbedo(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv45.xy);
        float3 edgeColor = d4DissolveEdgeColor(edge);

        D4Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = d4BoostedMetal(d4Sample(metal, uv).x);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = 1.0;
        s.alpha = keep * keep * lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * d4DitherVisible(i, threshold);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
