// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The liquids that bend the scene by their surface's normal, so that it reads as reflected
// (V6, fork L): `actor_postDist_liquidReflection`, its `_B` form and its `_vertAnim` form.
// Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// What their vertex programs pass: the UV pairs two to a TEXCOORD from 8 (graphs/vertex/vfx/
/// liquid_push.slang lists them).
public struct VfxLiquidLayout
{
    [ForceInline] public static float2 pair(Interpolants i, int k) { return vfxPackedPair(i, 8, k); }
};

namespace diablo4::legacy
{
/// The normal of the forms with no normal map, in tangent space and not unit: the grey (155 of
/// 255) their graph leaves in its place, unpacked.
static const float kUnmappedNormal = 0.215764;
static const float3 kUnmappedNormalTexel = float3(kUnmappedNormal, kUnmappedNormal, 1.0);
/// The `_B` form's vector shrinks with a tenth of the distance.
static const float kLiquidDistanceScale = -0.1;
} // namespace diablo4::legacy

/// What the two mapped forms differ in.
public interface IVfxLiquidForm
{
    /// The surface's normal in tangent space.
    static float3 surfaceNormal(Interpolants i);
    /// The distortion maps' push.
    static float2 push(Interpolants i);
    /// The shape's coverage.
    static float shape(Interpolants i);
    /// @p v as seen from the surface's distance.
    static float2 atDistance(float2 v, Interpolants i);
}

/// `actor_postDist_liquidReflection`: a normal map (pair 0), two distortion maps (5 and 6) and
/// the shape (7).
public struct VfxLiquidMapped : IVfxLiquidForm
{
    public static float3 surfaceNormal(Interpolants i) { return unpackNormal(sampleMap(normal, VfxLiquidLayout.pair(i, 0)).xy); }
    public static float2 push(Interpolants i)
    {
        return vfx::mapPush1(VfxLiquidLayout.pair(i, 5)) + vfx::mapPush2(VfxLiquidLayout.pair(i, 6));
    }
    public static float shape(Interpolants i)
    {
        return sampleMapWith(vfx::shapeMap, vfxShapeSampler, VfxLiquidLayout.pair(i, 7)).x;
    }
    public static float2 atDistance(float2 v, Interpolants i) { return v; }
};

/// `_B`: no normal map, one distortion map (pair 5), and the shape (7) by a noise (0); its vector
/// shrinks with distance.
public struct VfxLiquidNoise : IVfxLiquidForm
{
    public static float3 surfaceNormal(Interpolants i) { return legacy::kUnmappedNormalTexel; }
    public static float2 push(Interpolants i) { return vfx::mapPush1(VfxLiquidLayout.pair(i, 5)); }
    public static float shape(Interpolants i)
    {
        float shaped = sampleMapWith(vfx::shapeMap, vfxShapeSampler, VfxLiquidLayout.pair(i, 7)).x;
        return shaped * sampleMap(vfx::noiseMap2, VfxLiquidLayout.pair(i, 0)).x;
    }
    public static float2 atDistance(float2 v, Interpolants i) { return v / (i.viewPosition().z * legacy::kLiquidDistanceScale); }
};

/// The liquid's vector: F's push by the effect's own strength, and against it the surface's
/// view-space normal (its x turned about: the scene moves toward where the surface faces), by
/// Vertex Normal Distortion Multiplier; F's shape softened against the scene.
public struct VfxLiquidReflection<F : IVfxLiquidForm> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 push = (F.push(i) * actor::vfxValues().y) * mat(UVDistortionGlobalStrength);
        float2 facing = mat(VertexNormalDistortionMultiplier) * tangentToView(F.surfaceNormal(i), i).xy;
        float2 bent = float2(push.x - facing.x, facing.y + push.y) * mat(DistortionMultiplier);
        float coverage = saturate(F.shape(i) * mat(AlphaBrightness));
        return float4(F.atDistance(bent, i), 0.0, legacy::softened(coverage, vfx::gapBehind(i)) * i.fade());
    }
};

/// `_vertAnim`: the surface's normal alone, whole and everywhere.
public struct VfxLiquidReflectionBare : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 facing = tangentToView(legacy::kUnmappedNormalTexel, i).xy;
        return float4(-(facing.x * mat(DistortionMultiplier)), mat(DistortionMultiplier) * facing.y, 0.0, 1.0);
    }
};
