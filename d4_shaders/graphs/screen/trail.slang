// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The trails and ropes that move the scene (V6): `vfx_ropeOrTrail_postDistortion` and the old
// `trail_blend_postD` bend it (layer 4), `vfx_ropeOrTrail_motionblur` smears it (layer 23).
// Their root is roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";

// The UV sets are packed two to a TEXCOORD from 8 (D4_VFX_PAIR_<name>), a per-meter set beside
// its plain one (`PM`), as the forward trails'.

/// What only the screen trails read of the strip's vertex program.
public struct VfxScreenTrailLayout
{
    /// The draw's fade, where the strip carries no colour.
    [ForceInline] public static float fade(Interpolants i) { return i.color0().x; }
    /// The strip's tangent, in view space.
    [ForceInline] public static float3 along(Interpolants i) { return i.texcoord2().xyz; }
    /// The strip's own UV, untransformed.
    [ForceInline] public static float2 stripUv(Interpolants i) { return i.texcoord7().xy; }
};

/// `vfx_ropeOrTrail_postDistortion`: a distortion map (`105`), -1..1, by UV Distortion Global
/// Strength, Distortion Multiplier and the strip's strength, over its distance, so that it bends
/// the scene the less the farther it is. Over its shape (`12`) by Alpha Brightness Global, the
/// draw's fade and the fresnel.
public struct VfxScreenTrailDistortion : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float fresnel = vfxRopeFresnel(vfxRopeFacing(i), mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float2 warpUv = vfxRopeUv(i, mat(PerMeterUVUVDistortion1), D4_VFX_PAIR_distortionPM, D4_VFX_PAIR_distortion);
        float3 warp = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, warpUv).xyz);
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, shapeUv).x;
        float strength = mat(DistortionMultiplier) * VfxRopeLayout.values(i).y;
        float coverage = ((mat(AlphaBrightnessGlobal) * VfxScreenTrailLayout.fade(i)) * shape) * fresnel;
        return float4(((mat(UVDistortionGlobalStrength) * warp) * strength) / -i.viewPosition().z, coverage);
    }
};

/// `trail_blend_postD`: a vector map (`10`), -1..1, by UV Distortion Global Strength and the
/// strip's strength, over its shape (`108`) by the vertex's alpha.
public struct VfxScreenTrailLegacy : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 warp = toSigned(sampleMapWith(vfx::trailWarpMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xyz);
        float shape = sampleMapWith(vfx::trailWarpShapeMap, vfxShapeSampler, vfxPair(i, D4_VFX_PAIR_shape)).x;
        float strength = mat(UVDistortionGlobalStrength) * VfxRopeLayout.values(i).y;
        return float4(strength * warp, shape * i.color0().w);
    }
};

/// `vfx_ropeOrTrail_motionblur`: along the strip on the screen (its tangent, x turned as
/// `vfx_particle_post_blur`'s), by Motion Blur Intensity; over a scrolled mask (`16`) by the
/// strip's profile (`14`) and Alpha Multiplier.
public struct VfxScreenTrailBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float mask = sampleMapWith(vfx::trailBlurMaskMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_mask)).x;
        float profile = sampleMapWith(vfx::trailBlurProfileMap, vfxShapeSampler, VfxScreenTrailLayout.stripUv(i)).x;
        float coverage = saturate((profile * mask) * mat(AlphaMultiplier));
        float2 along = VfxScreenTrailLayout.along(i).xy * mat(MotionBlurIntensity);
        return float4(-along.x, along.y, 0.0, coverage);
    }
};
