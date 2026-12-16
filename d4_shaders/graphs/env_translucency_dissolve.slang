// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_physicalTranslucency_dissolve`: EnvPropDissolve's surface on
// other UV sets, without the HSV shift, passing light through as the layered
// physical translucency does.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// dissolveDirection with the sphere's corner summed from the translation.
float dissolveDirectionCentred(Interpolants i)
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
        p = (translation + sphere.w + mul((float3x3)m, i.viewPosition()) - sphere.xyz) / (sphere.w * 2.0);
    }
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return saturate(abs(dot(p, dir)));
}

Dissolve dissolveCentred(Interpolants i, float2 mapUv)
{
    Dissolve d;
    d.value = lerp(1.0, sampleMap(tex19, mapUv).x, mat(AlphaTextureDissolveContribution));
    if (mat(EnvUseDirectionalDissolve) > 0.5)
    {
        float along = dissolveDirectionCentred(i);
        along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
        d.value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * d.value;
    }
    float run = saturate(appearance::age() * mat(Speed));
    if (mat(DissolveAnimationMethod) == DissolveDriver.Value)
        run = mat(AlphaDissolve);
    d.progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
    return d;
}

/// The world-dyed colour, brightened, with Helltide's desaturation.
float3 translucencyDissolveColor(Interpolants i)
{
    float3 base = sampleMap(albedo, i.texcoord9().zw).rgb;
    float3 dyed = worldDyed(base, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord11().zw);
    float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * mat(EnvAlbedoBrightness));
    return helltideDesaturate(color);
}
} // namespace diablo4::env

public struct EnvPropTranslucencyDissolve : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
        env::Dissolve d = env::dissolveCentred(i, i.texcoord11().xy);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float4 base = sampleMap(albedo, uv01.zw);
        float threshold = ditherThreshold(i.position().xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.zw : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        float glow = env::propGlow(i.texcoord12().xy, threshold);
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        emission = mat(ExposureCompensationEnabled) > 0.5 ? env::unexposed(emission) : emission;

        float3 color = env::translucencyDissolveColor(i);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.zw, uv23.xy)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = 1.0;
        s.alpha = keep * keep * lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * ditherVisible(i, threshold);
        env::propHitFlashOn(s, i);
        return s;
    }

    /// Coloured by the albedo before the edge and the hit flash.
    public static float4 translucency(Surface s, Interpolants i)
    {
        Surface plain = s;
        plain.albedo = env::translucencyDissolveColor(i);
        return env::layered2Translucency(plain, i.texcoord9().xy);
    }
};
