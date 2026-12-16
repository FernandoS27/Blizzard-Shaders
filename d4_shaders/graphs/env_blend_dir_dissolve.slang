// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_blenddir_dissolve`: the directional blend (world dye, no
// HSV shift, no hit flash) under the props' dissolve and its edge.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// dissolveDirection, its world sphere summed in this program's order.
float dissolveDirectionSummed(Interpolants i)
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
        p = (((translation + sphere.w) + mul((float3x3)m, i.viewPosition())) - sphere.xyz) / (sphere.w * 2.0);
    }
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return saturate(abs(dot(p, dir)));
}

/// dissolve over dissolveDirectionSummed.
Dissolve dissolveSummed(Interpolants i, float2 mapUv)
{
    Dissolve d;
    d.value = lerp(1.0, sampleMap(tex19, mapUv).x, mat(AlphaTextureDissolveContribution));
    if (mat(EnvUseDirectionalDissolve) > 0.5)
    {
        float along = dissolveDirectionSummed(i);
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

public struct EnvPropBlendDirDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        float4 base = sampleMap(albedo, uv01.xy);
        float3 n = unpackNormal(sampleMap(normal, uv01.xy).xy);
        env::BlendLayer layer = env::blendLayer(uv23.zw);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);
        env::Dissolve d = env::dissolveSummed(i, uv45.xy);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate((d.progress - d.value) * mat(DissolveEdgeHarshness));

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv45.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float threshold = ditherThreshold(i.position().xy);
        float faint = threshold <= 0.0 ? kGlowFloor : 0.0;
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + faint : faint;

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv01.xy).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv01.xy).x, layer.metal, blend));
        s.ao = lerp(sampleMap(ao, env::occlusionUv(uv01.xy, uv23.xy, uv01.zw)).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = mat(ExposureCompensationEnabled) > 0.5 ? env::unexposed(emission) : emission;
        s.coverage = ditherVisible(i, threshold) * keep;
        s.alpha = lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep;
        return s;
    }
};
