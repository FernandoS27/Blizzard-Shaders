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

#define mat(name) D4_MAT_##name

/// A detail normal map's texel flattened toward +z by @p intensity.
float3 d4SnowDetail(float2 texel, float intensity)
{
    float3 n = d4UnpackNormal(texel);
    return float3(n.xy * intensity, (n.z - 1.0) * intensity + 1.0);
}

public struct EnvSceneSnow : ID4ViewTranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 world = d4WorldPosition(i);
        float up = saturate(pow(saturate(d4ViewToWorld(i.viewNormal()).z), 2.5) * 5.0);

        // The two detail maps, the second's flattening applied to the first's xy through its z.
        float2 uvA = mat(EnvWorldProjectionTiling) * world.yx, uvB = mat(EnvWorldProjectionTiling2) * world.yx;
        float3 d1 = d4UnpackNormal(d4Sample(tex212, uvA).xy);
        float3 d2 = d4SnowDetail(d4Sample(tex213, uvB).xy, mat(NormalIntensityDetailMap2));
        float d1z = (d1.z - 1.0) * mat(NormalIntensityDetailMap1) + 1.0;
        float3 detail = normalize(normalize(
            float3(d2.xy * d1z + (d2.z * mat(NormalIntensityDetailMap1)) * d1.xy, d1z * d2.z)));

        bool standard = mat(StandardTextureUVType) == 0.0;
        float2 uv0 = i.texcoord9().xy;
        float3 n = d4UnpackNormal(d4Sample(normal, standard ? uv0 : i.texcoord10().zw).xy);
        float3 blended = normalize(float3(n.xy * detail.z + detail.xy * n.z, n.z * detail.z));
        n = lerp(n, blended, up);

        float g = d4Sample(tex100, vfxEyePosition().xy * 2.0 + world.yx * 0.200000003).x;
        float glint = saturate(((g * g) * ((mat(EnvGlintMultiplier) * 8.0) * d4Sample(tex97, uvB).x)) * up);
        float3 view = normalize(-i.viewPosition());
        n = lerp(n, d4ViewToTangent(normalize(d4SunDirection() + view), i), glint);
        float3 viewNormal = d4TangentToView(n, i);

        float facing = lerp(dot(view, n), dot(viewNormal, d4SunDirection()), mat(EnvFuzzyShadingDirectionalInfluence));
        float edge = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower)) * mat(EnvFuzzyShadingEdgeEffect);

        float4 base = d4Sample(albedo, uv0);
        float3 dyed = d4WorldDye(base.rgb, world, d4ViewToWorld(i.viewNormal()), i.texcoord11().xy);
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 lit = c * (edge + 1.0);
        float3 color = ((c - lit) + edge * (mat(EnvFuzzyShadingEdgeColor).xyz - c)) * mat(EnvColorOverrideInfluence) + lit;

        // The curvature map's edges and cavities.
        float curvature = d4Sample(tex108, i.texcoord7().xy).x;
        float a = saturate((curvature - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin)));
        float b = saturate(((1.0 - curvature) - mat(LayeredCavityColorMin)) /
                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin)));
        float3 edgeShift = (mat(LayeredEdgeColor).xyz - color) * (((a * a) * mat(LayeredEdgeColorOpacity)) * (3.0 - a * 2.0));
        float3 cavityShift = (mat(LayeredCavityColor).xyz - (edgeShift + color)) *
                             (((b * b) * mat(LayeredCavityColorOpacity)) * (3.0 - b * 2.0));
        color = saturate(mat(EnvAlbedoBrightness) * ((edgeShift + cavityShift) * mat(EnvCurvatureColorInfluence) + color));

        float threshold = d4DitherThreshold(i.position().xy);
        float glow = (mat(Emissive) * d4Wetness().x) * saturate(d4SunStrength() * 0.00200000009);
        float4x4 v = d4View();

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(
            d4RoughnessLerp(d4Sample(roughness, standard ? uv0 : i.texcoord11().zw).x, mat(EnvPreRoughnessLerp)) *
                (1.0 - glint),
            mat(EnvRoughnessLerp));
        s.metal = d4EncodeMetal(saturate(d4Sample(metal, standard ? uv0 : i.texcoord8().xy).x * 1.20000005));
        s.ao = d4Sample(ao, d4AoUv(standard ? uv0 : i.texcoord8().zw, i.texcoord9().zw, i.texcoord10().xy)).x;
        s.normal = lerp(viewNormal, float3(v[0].z, v[1].z, v[2].z), mat(EnvNormalLerpToWorldUp));
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4ClearLight(mat(TranslucencyColor).xyz * mat(EnvTranslucencyScale));
    }
};
