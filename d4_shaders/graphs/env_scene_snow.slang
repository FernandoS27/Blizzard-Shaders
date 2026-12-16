// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_snow`: the world-dyed scene surface under snow. Where the
// surface faces up, two detail normal maps projected over world xy are blended
// into its own, and glints (a noise that moves with the eye) tilt the normal
// toward the sun's half vector and smooth it. A fuzzy rim, edge and cavity
// colours from a curvature map, and a flat translucency colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// A detail normal map's texel flattened toward +z by @p intensity.
float3 snowDetail(float2 texel, float intensity)
{
    float3 n = unpackNormal(texel);
    return float3(n.xy * intensity, (n.z - 1.0) * intensity + 1.0);
}
} // namespace diablo4::env

public struct EnvSceneSnow : IViewTranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 world = worldPosition(i);
        float up = saturate(pow(saturate(viewToWorld(i.viewNormal()).z), 2.5) * 5.0);

        // The two detail maps, the second's flattening applied to the first's xy through its z.
        float2 uvA = mat(EnvWorldProjectionTiling) * world.yx, uvB = mat(EnvWorldProjectionTiling2) * world.yx;
        float3 d1 = unpackNormal(sampleMap(tex212, uvA).xy);
        float3 d2 = env::snowDetail(sampleMap(tex213, uvB).xy, mat(NormalIntensityDetailMap2));
        float d1z = (d1.z - 1.0) * mat(NormalIntensityDetailMap1) + 1.0;
        float3 detail = normalize(normalize(
            float3(d2.xy * d1z + (d2.z * mat(NormalIntensityDetailMap1)) * d1.xy, d1z * d2.z)));

        bool standard = mat(StandardTextureUVType) == UvSet.First;
        float2 uv0 = i.texcoord9().xy;
        float3 n = unpackNormal(sampleMap(normal, standard ? uv0 : i.texcoord10().zw).xy);
        float3 blended = normalize(float3(n.xy * detail.z + detail.xy * n.z, n.z * detail.z));
        n = lerp(n, blended, up);

        float g = sampleMap(tex100, vfxEyePosition().xy * 2.0 + world.yx * 0.200000003).x;
        float glint = saturate(((g * g) * ((mat(EnvGlintMultiplier) * 8.0) * sampleMap(tex97, uvB).x)) * up);
        float3 view = normalize(-i.viewPosition());
        n = lerp(n, viewToTangent(normalize(scene::sunDirection() + view), i), glint);
        float3 viewNormal = tangentToView(n, i);

        float facing = lerp(dot(view, n), dot(viewNormal, scene::sunDirection()), mat(EnvFuzzyShadingDirectionalInfluence));
        float edge = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower)) * mat(EnvFuzzyShadingEdgeEffect);

        float4 base = sampleMap(albedo, uv0);
        float3 dyed = env::worldDyed(base.rgb, world, viewToWorld(i.viewNormal()), i.texcoord11().xy);
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 lit = c * (edge + 1.0);
        float3 color = ((c - lit) + edge * (mat(EnvFuzzyShadingEdgeColor).xyz - c)) * mat(EnvColorOverrideInfluence) + lit;

        // The curvature map's edges and cavities.
        float curvature = sampleMap(tex108, i.texcoord7().xy).x;
        float a = saturate((curvature - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin)));
        float b = saturate(((1.0 - curvature) - mat(LayeredCavityColorMin)) /
                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin)));
        float3 edgeShift = (mat(LayeredEdgeColor).xyz - color) * smoothScaled(a, mat(LayeredEdgeColorOpacity));
        float3 cavityShift = (mat(LayeredCavityColor).xyz - (edgeShift + color)) *
                             smoothScaled(b, mat(LayeredCavityColorOpacity));
        color = saturate(mat(EnvAlbedoBrightness) * ((edgeShift + cavityShift) * mat(EnvCurvatureColorInfluence) + color));

        float threshold = ditherThreshold(i.position().xy);
        float glow = (mat(Emissive) * scene::wetness().x) * saturate(scene::sunStrength() * 0.00200000009);
        float4x4 v = scene::view();

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(
            roughnessLerp(sampleMap(roughness, standard ? uv0 : i.texcoord11().zw).x, mat(EnvPreRoughnessLerp)) *
                (1.0 - glint),
            mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(boostedMetal(sampleMap(metal, standard ? uv0 : i.texcoord8().xy).x));
        s.ao = sampleMap(ao, env::occlusionUv(standard ? uv0 : i.texcoord8().zw, i.texcoord9().zw, i.texcoord10().xy)).x;
        s.normal = lerp(viewNormal, float3(v[0].z, v[1].z, v[2].z), mat(EnvNormalLerpToWorldUp));
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::clearLight(mat(TranslucencyColor).xyz * mat(EnvTranslucencyScale));
    }
};
