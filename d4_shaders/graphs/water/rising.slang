// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gwatr_rising` (V5 round 4, layer 18): the normal map read four times drifting apart,
// laid pairwise and over the ripples, calmer where the water has risen (the vertex half's
// TEXCOORD11.x); the scene behind, bent and dimmed, over the albedo; foam where the water meets
// the scene, its reach swaying with a wave. Its alpha opens over the foam wave's height.

#include "prelude.slangh"
__include "graphs/water/igc_distorted";
__include "graphs/water/world_uv";

namespace diablo4::water
{
/// The rising water's foam [inferred]: its noise (tex15), its colour mask (tex11) and its wave's
/// height (texture 17, the world dye's slot).
public property Texture2D<float4> foamNoiseMap { get { return tex15; } }
public property Texture2D<float4> foamMaskMap { get { return tex11; } }
public property Texture2D<float4> foamWaveMap { get { return worldDye; } }

/// The normal map's drift per second at an EnvWaterNormalSpeed of 1, and each of the first
/// three reads' rates along u and v (the fourth drifts at 1, 1) [inferred: to break the tiling].
static const float kRisingDriftRate = 0.015;
static const float kRisingDriftAU = 1.156;
static const float kRisingDriftAV = 1.1123;
static const float kRisingDriftBU = 1.0156;
static const float kRisingDriftBV = 1.1312;
static const float kRisingDriftCU = 1.153;
static const float kRisingDriftCV = 1.086;
/// The thickness's scale before the material's power.
static const float kRisingDepthScale = 10.0;
/// RT2.y: the rising water's surface bits [inferred: 7/255].
static const float kRisingSurfaceBits = 0.02745098;

/// @p over laid on @p base (laidNormals) with @p over's length divided out as the lane
/// products go (the game's order), @p base already unit.
float3 laidUnnormalized(float3 over, float3 base)
{
    float inv = rsqrt(dot(over, over));
    float overZ = inv * over.z;
    return float3((base.z * over.x) * inv + base.x * overZ, (base.z * over.y) * inv + base.y * overZ, overZ * base.z);
}
} // namespace diablo4::water

/// The rising water's sets: the ripples' (TEXCOORD7.xy), the foam noise's and the albedo's (8;
/// the albedo's u also the foam wave's phase), the wave height's and the normal map's (9), the
/// foam mask's (10.xy); how risen the water is (11.x).
struct RisingWaterLayout
{
    float2 ripple, foamNoise, base, waveHeight, normals, foamMask;
    float risen;

    __init(Interpolants i)
    {
        ripple = i.texcoord7().xy;
        split(i.texcoord8(), foamNoise, base);
        split(i.texcoord9(), waveHeight, normals);
        foamMask = i.texcoord10().xy;
        risen = i.texcoord11().x;
    }
};

/// The rising water.
public struct WaterRising : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        RisingWaterLayout uv = RisingWaterLayout(i);
        float drift = (mat(EnvWaterNormalSpeed) * water::kRisingDriftRate) * scene::time();
        float2 at = uv.normals;
        float3 a = unpackNormal(sampleMap(normal, float2(drift * water::kRisingDriftAU + at.x, at.y - drift * water::kRisingDriftAV)).xy);
        float3 b = unpackNormal(sampleMap(normal, float2(at.x - drift * water::kRisingDriftBU, drift * water::kRisingDriftBV + at.y)).xy);
        float3 c = unpackNormal(sampleMap(normal, float2(at.x - drift * water::kRisingDriftCU, at.y - drift * water::kRisingDriftCV)).xy);
        float3 d = unpackNormal(sampleMap(normal, float2(drift + at.x, drift + at.y)).xy);
        float3 pairs = water::laidUnnormalized(water::laidNormals(d, c), normalize(water::laidNormals(b, a)));

        // The ripples under the four reads; the whole by the calm's intensity.
        float2 slope = water::rippleSlopes(uv.ripple);
        float invRipple = rsqrt(dot(float3(slope, water::kRippleFlatness), float3(slope, water::kRippleFlatness)));
        float3 ripple = float3(slope.x * invRipple, invRipple * slope.y, invRipple * water::kRippleFlatness);
        float3 laid = normalize(water::laidUnnormalized(pairs, ripple));
        float calm = mat(EnvCalmWaterModifier), risen = uv.risen;
        float scale = lerp(calm, mat(EnvWaterNormalIntensity), risen);
        float3 n = tangentToView(normalize(float3(laid.x * scale, laid.y * scale, (laid.z - 1.0) * scale + 1.0)), i);
        float turn = mat(EnvWaterNormalRotation);
        float sinTurn = sin(turn), cosTurn = cos(turn);

        // The scene behind, bent by the laid normal at the albedo's intensity, over the albedo.
        float bend = lerp(calm, mat(EnvNormalIntensityForWaterAlbedo), risen);
        float viewZ = i.viewPosition().z;
        float2 bent = water::refractedUv(water::screenUv(i), tangentToView(float3(bend * laid.x, bend * laid.y, bend * (laid.z - 1.0) + 1.0), i),
                                         viewZ);
        float depth = powExp2(water::thickness(bent, viewZ) * water::kRisingDepthScale, mat(EnvWaterAlbedoDepthPower));
        float3 through = water::absorbed(depth * kNegLog2E, mat(WaterTranslucency).xyz) * water::refracted(bent);
        float3 body = lerp(sampleMap(albedo, uv.base).rgb, through, mat(EnvWaterAlbedoInfluence));

        // The foam: its edge at the scene behind reaching with the wave, its mask noised.
        float2 noise = toSigned(sampleMap(water::foamNoiseMap, uv.foamNoise).xy);
        float wave = sin((mat(EnvFoamWaveSpeed) * scene::time() + mat(EnvWaterFoamWaveAmplitud) * uv.base.x) + noise.x);
        float gap = forward::depthGap(viewZ, i.position().xy);
        float edge = powExp2(forward::softFade(gap, (clamp(abs(wave), 0.0, 1.0) * 0.5 + 0.5) * mat(EnvSoftAlphaDistanceFoam)),
                             mat(EnvSoftAlphaPowerFoam));
        float foamPower = mat(EnvNoiseFoamPower);
        float2 foamUv = float2(foamPower * noise.x + uv.foamMask.x, foamPower * noise.y + uv.foamMask.y);
        float3 foam = powExp2(sampleMap(water::foamMaskMap, foamUv).rgb, mat(EnvWaterFoamColorMaskPower)) * mat(EnvWaterFoamStrength) *
                      (mat(EnvFoamBaseFactor) + (1.0 - edge));
        float height = mat(EnvFoamWaveHeight) * sampleMap(water::foamWaveMap, uv.waveHeight).x;

        Surface s;
        s.albedo = saturate(lerp(body, mat(EnvWaterFoamColor).xyz, foam));
        s.roughness = mat(EnvRoughness);
        s.metal = water::kRisingSurfaceBits;
        s.ao = 1.0;
        s.normal = float3(n.x, dot(n.yz, float2(cosTurn, -sinTurn)), dot(n.yz, float2(sinTurn, cosTurn)));
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = (clamp(forward::softFade(gap, abs(height * mat(EnvSoftAlphaDistance))), 0.5, 1.0) - 0.5) * 2.0;
        return s;
    }
};
