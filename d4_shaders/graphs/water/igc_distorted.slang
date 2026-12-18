// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_water` (V5 round 4, layer 18): two normal maps moved by the UV distortion as the skinned
// VFX uber moves its maps, laid one over the other; the scene behind bent by the vertex normal
// and dimmed by the water behind the surface, dithered out where it meets the scene.

#include "prelude.slangh"

namespace diablo4::water
{
/// What the water behind the surface is scaled by before its power.
static const float kIgcDepthScale = 10.0;
/// The soft edge reaches 1 a fifth of a unit in front of the scene behind.
static const float kIgcSoftSharpness = 5.0;

/// @p over laid on @p base: each xy scaled by the other's z, the z's multiplied.
float3 laidNormals(float3 over, float3 base)
{
    return float3(over.x * base.z + over.z * base.x, over.y * base.z + over.z * base.y, over.z * base.z);
}
} // namespace diablo4::water

/// The IGC water's sets: the normals' pairs (TEXCOORD8), the distortion's (9).
struct WaterIgcDistortedUvs
{
    float2 normal1, normal2, distortion;

    __init(Interpolants i)
    {
        split(i.texcoord8(), normal1, normal2);
        distortion = i.texcoord9().xy;
    }
};

/// The normal maps (`47` under `48`) moved by the distortion (`105`), normalised, scaled by Normal
/// Intensity about +z; the scene behind at the uv the vertex normal bends, through the water
/// behind it (ten times its depth to Env Water Albedo Depth Power).
public struct WaterIgcDistorted : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        WaterIgcDistortedUvs uv = WaterIgcDistortedUvs(i);
        float2 warp = toSigned(sampleMap(vfx::distortionMap1, uv.distortion).xy);
        float2 offset = VfxActorSkinned.distortion(actor::vfxValues(), warp);
        float3 lower = unpackNormal(sampleMap(vfx::detailNormalMap, offset * mat(UVDistortionNormal2Strength) + uv.normal2).xy);
        float3 upper = unpackNormal(sampleMap(vfx::normalMap, mat(UVDistortionNormal1Strength) * offset + uv.normal1).xy);
        float3 laid = water::laidNormals(upper, lower);
        float inv = rsqrt(dot(laid, laid));
        float scale = inv * mat(NormalIntensity);
        float3 mapped = float3(scale * laid.x, scale * laid.y, (inv * laid.z - 1.0) * mat(NormalIntensity) + 1.0);

        float viewZ = i.viewPosition().z;
        float2 bent = water::refractedUv(water::screenUv(i), tangentToView(i.viewNormal(), i), viewZ);
        float depth = powExp2(water::thickness(bent, viewZ) * water::kIgcDepthScale, mat(EnvWaterAlbedoDepthPower));
        float kept = water::softEdge(i, water::kIgcSoftSharpness) < ditherNoise(i.position().xy) ? 0.0 : 1.0;

        Surface s;
        s.albedo = water::absorbed(depth * kNegLog2E, mat(WaterTranslucency).xyz) * water::refracted(bent);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = tangentToView(mapped, i);
        s.emission = 0.0;
        s.coverage = kept;
        s.alpha = 1.0;
        return s;
    }
};
