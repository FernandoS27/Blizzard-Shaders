// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gwatr_worldUV` (V5 round 4, layer 18): two normal maps drifting over the world's
// xy, laid one on the other, and the ripples' slopes bend the scene behind, which the water
// lying behind the surface dims and Helltide's water colour covers as the world is wet. The
// normal turns about the view's x by the material's angle.

#include "prelude.slangh"
__include "graphs/water/rippled";

namespace diablo4::water
{
/// The world-projected normal maps: the first (tex47) and the second (tex48) [inferred].
public property Texture2D<float4> worldNormalMap1 { get { return tex47; } }
public property Texture2D<float4> worldNormalMap2 { get { return tex48; } }

/// The ripples' slopes against the maps' normal: five times over, z left at kRippleFlatness.
static const float kRippleGain = 5.0;
/// The scene behind the surface, made 0.6 deep (in its depth gap) before it darkens the
/// Helltide colour by up to 0.4 (0.6 - 1).
static const float kGapShadePower = 0.6;
static const float kHelltideShadeFall = -0.39999998;
/// RT2.y's surface steps, all of them dry, none wet [inferred].
static const float kWetSurfaceSteps = 6.975;
/// The world water's roughness, and its depth's scale before the material's power.
static const float kWorldWaterRoughness = 0.1;
static const float kWorldDepthScale = 10.0;

/// The ripples' height field (pass texture 20) differenced one texel (CBStatic 33.x) along v
/// (x) and along u (y).
float2 rippleSlopes(float2 uv)
{
    float texel = scene::rippleField().x;
    float h = pass20.Sample(passSampler3, uv).x;
    float alongU = pass20.Sample(passSampler3, float2(texel + uv.x, uv.y)).x - h;
    float alongV = pass20.Sample(passSampler3, float2(uv.x, texel + uv.y)).x - h;
    return float2(alongV, alongU);
}

/// One of the world maps' uvs: the world's yx tiled, drifting along its direction.
float2 worldDrift(float2 worldYx, float tiling, float drift, float dirX, float dirY)
{
    return float2(dirX * drift, dirY * drift) + tiling * worldYx;
}
} // namespace diablo4::water

/// The world water: the maps' uvs from the world position, the ripples' as the scene water's
/// (WaterRippledUvs).
public struct WaterWorldUv : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 worldYx = worldPosition(i).yx;
        float drift2 = scene::time() * mat(WorldUVs2Speed), drift1 = mat(WorldUVs1Speed) * scene::time();
        float2 uv2 = water::worldDrift(worldYx, mat(WorldUVs2Tiling), drift2, mat(WorldUVs2XDir), mat(WorldUVs2YDir));
        float2 uv1 = water::worldDrift(worldYx, mat(WorldUVs1Tiling), drift1, mat(WorldUVs1XDir), mat(WorldUVs1YDir));

        // The second map scaled, the first laid on it at its own scale.
        float3 lower = unpackNormal(sampleMap(water::worldNormalMap2, uv2).xy);
        float3 upper = unpackNormal(sampleMap(water::worldNormalMap1, uv1).xy);
        float scale2 = mat(EnvWaterNormalIntensity2), scale1 = mat(EnvWaterNormalIntensity);
        float3 base = float3(lower.x * scale2, lower.y * scale2, (lower.z - 1.0) * scale2 + 1.0);
        float upperZ = (upper.z - 1.0) * scale1 + 1.0;
        float lift = base.z * scale1;
        float3 laid = normalize(float3(base.x * upperZ + lift * upper.x, base.y * upperZ + lift * upper.y, upperZ * base.z));

        float2 slope = water::rippleSlopes(WaterRippledUvs.ripple(i));
        float inv = rsqrt(dot(float3(slope, water::kRippleFlatness), float3(slope, water::kRippleFlatness)));
        float3 ripple = float3((inv * water::kRippleGain) * slope.x, (slope.y * water::kRippleGain) * inv,
                               inv * water::kRippleFlatness);
        float3 n = tangentToView(normalize(laid + ripple), i);
        float turn = mat(EnvWaterNormalRotation);
        float sinTurn = sin(turn), cosTurn = cos(turn);

        // The scene behind, bent by the laid maps alone (their xy by the albedo's intensity).
        float bend = mat(EnvNormalIntensityForWaterAlbedo);
        float viewZ = i.viewPosition().z;
        float2 bent = water::refractedUv(water::screenUv(i), tangentToView(float3(bend * laid.x, bend * laid.y, laid.z), i),
                                         viewZ);
        float depth = powExp2(water::thickness(bent, viewZ) * water::kWorldDepthScale, mat(EnvWaterAlbedoDepthPower));
        float3 color = water::absorbed(depth * kNegLog2E, mat(WaterTranslucency).xyz) * water::refracted(bent);

        // Helltide's water over it as the world is wet, darker where the gap behind is deep.
        float shade = saturate(powExp2(saturate(forward::depthGap(viewZ, i.position().xy)), water::kGapShadePower));
        float3 sea = scene::helltideWaterColor();
        float wet = scene::helltideWetness();

        Surface s;
        s.albedo = ((sea - color) + (sea * water::kHelltideShadeFall) * shade) * wet + color;
        s.roughness = water::kWorldWaterRoughness;
        s.metal = round(water::kWetSurfaceSteps - wet * water::kWetSurfaceSteps) * kByteStep;
        s.ao = 1.0;
        s.normal = float3(n.x, dot(n.yz, float2(cosTurn, -sinTurn)), dot(n.yz, float2(sinTurn, cosTurn)));
        s.emission = 0.0;
        s.coverage = fadeKept(i) ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};
