// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' dissolving surface (`prop_def_gbuff_basic_dissolve`): the props'
// standard surface, cut away by a dissolve that a map and a direction drive,
// with a glowing, coloured edge.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_S_gradientSampler
#define D4_S_gradientSampler s0
#endif
/// The sampler the edge's colour gradient (tex89) is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_gradientSampler, 2)]]
#endif
SamplerState gradientSampler : register(D4_S_gradientSampler);

namespace diablo4::env
{
/// The dissolve edge's colour: AlphaDissolveEdgeColor, or where DissolveEdgeColorMode
/// is 1 the gradient's at 1 - @p edge.
public float3 dissolveEdgeColor(float edge)
{
    float3 color = mat(AlphaDissolveEdgeColor).xyz;
    if (mat(DissolveEdgeColorMode) == EdgeColor.Gradient)
        color = sampleMapWith(tex89, gradientSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;
    return color;
}

/// Where along EnvDir a pixel sits, 0..1: in the appearance's bounds
/// (DirectionalDissolveSpace 0) or in a world sphere (1, centre and radius
/// from the vertex program).
float dissolveDirection(Interpolants i)
{
    float3 p = float3(0.0, 0.0, 0.0);
    if (mat(DirectionalDissolveSpace) == DissolveSpace.Bounds)
    {
        p = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
    }
    else if (mat(DirectionalDissolveSpace) == DissolveSpace.Sphere)
    {
        float4x4 m = scene::inverseView();
        float4 sphere = i.texcoord8();
        float3 translation = float3(m[0].w, m[1].w, m[2].w);
        p = ((sphere.w - sphere.xyz) + translation + mul((float3x3)m, i.viewPosition())) / (sphere.w * 2.0);
    }
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return saturate(abs(dot(p, dir)));
}

/// The dissolve's two sides: where the surface stands (`value`) and how far
/// the dissolve has run (`progress`); a pixel is kept while value < progress.
struct Dissolve
{
    float value, progress;
}

Dissolve dissolve(Interpolants i, float2 mapUv)
{
    Dissolve d;
    d.value = lerp(1.0, sampleMap(tex19, mapUv).x, mat(AlphaTextureDissolveContribution));
    if (mat(EnvUseDirectionalDissolve) > 0.5)
    {
        float along = dissolveDirection(i);
        along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
        d.value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * d.value;
    }
    float run = saturate(appearance::age() * mat(Speed));
    if (mat(DissolveAnimationMethod) == DissolveDriver.Value)
        run = mat(AlphaDissolve);
    d.progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
    return d;
}
} // namespace diablo4::env

/// The props' standard surface under the dissolve; UseDissolveEdge lays a
/// colour (flat, or read along a gradient) and a glow on the band the
/// dissolve is about to take.
public struct EnvPropDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        env::Dissolve d = env::dissolve(i, uv23.zw);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float4 base = sampleMap(albedo, uv01.xy);
        float threshold = ditherThreshold(i.position().xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        float glow = env::propGlow(uv45.zw, threshold);
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        emission = mat(ExposureCompensationEnabled) > 0.5 ? env::unexposed(emission) : emission;

        float3 color = env::propAlbedo(base, worldPosition(i), viewToWorld(i.viewNormal()), uv45.xy);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = 1.0;
        s.alpha = keep * keep * lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * ditherVisible(i, threshold);
        env::propHitFlashOn(s, i);
        return s;
    }
};
