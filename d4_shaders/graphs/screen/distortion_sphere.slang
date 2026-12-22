// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The distortion spheres (layer 4; V6, fork A): a shell that bends the scene as its normal faces,
// the bend read off a sphere map (`vfx_actor_distortionSphere`, its `_hitflash` form and its
// `_singlePass` one). Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// Where the sphere's vertex leaves its fresnel, and the single pass's its mask's UV.
struct DistortionSphereLayout
{
    [ForceInline] static float fresnel(Interpolants i) { return i.texcoord8().x; }
    [ForceInline] static float2 mask(Interpolants i) { return i.texcoord8().xy; }
};

/// How much of a sphere's push shows at a pixel.
public interface IDistortionSphereCoverage
{
    static float coverage(Interpolants i);
}

/// The vertex's fresnel.
public struct DistortionSphereVertexFresnel : IDistortionSphereCoverage
{
    public static float coverage(Interpolants i) { return DistortionSphereLayout.fresnel(i); }
};

/// `_singlePass`: the pixel's own rim, or its complement by Fresnel Inverse, by a mask.
public struct DistortionSphereMasked : IDistortionSphereCoverage
{
    public static float coverage(Interpolants i)
    {
        float mask = sampleMap(vfx::distortionSphereMask, DistortionSphereLayout.mask(i)).x;
        return saturate(invertBy(vfx::distortionRim(i), mat(FresnelInverse))) * mask;
    }
};

/// The sphere map's push at the pixel's normal, by the strength of A's values and C's coverage.
public struct DistortionSphere<A : IVfxActor, C : IDistortionSphereCoverage> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 push = (mat(UVDistortionGlobalStrength) * vfx::sphereBend(i)) * vfx::distortionStrength(A.values(i));
        return float4(vfx::pushAtDepth(push, i.viewPosition().z, i.fade()), C.coverage(i));
    }
};
