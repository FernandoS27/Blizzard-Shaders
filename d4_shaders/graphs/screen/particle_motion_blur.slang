// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The particles that smear the scene (V6, layer 23): `vfx_particle_post_motionBlur` along their
// own motion, its `_uvDist` forms along two distortion maps, and `vfx_particle_post_blur` along
// the quad. Their root is roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

__include "graphs/screen/particle_distortion";

/// What only the blurs read of the particle's vertex program.
public struct VfxBlurParticleLayout
{
    /// The particle's last step in the view's axes (its record's TEXCOORD11) over clip w, y down.
    [ForceInline] public static float2 motion(Interpolants i) { return i.texcoord1().xy; }
    /// The quad's normal and its x, in view space, w the bitangent's sign.
    [ForceInline] public static float3 quadNormal(Interpolants i) { return i.texcoord2().xyz; }
    [ForceInline] public static float4 quadTangent(Interpolants i) { return i.texcoord3(); }
};

/// The blur's shape (`108`) alone.
public struct VfxScreenCoverageBlurShape : IVfxScreenCoverage
{
    public static float shape(Interpolants i)
    {
        return sampleMapWith(vfx::blurShapeMap, vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape)).x * i.color0().w;
    }
};

/// `_uvDist`: the distortion's two maps as a velocity, by Motion Blur Velocity Scale.
public struct VfxScreenWarpVelocity : IVfxScreenWarp
{
    public static float2 offset(Interpolants i) { return VfxScreenWarpTwoMaps.offset(i); }
    public override static float scale() { return mat(MotionBlurVelocityScale); }
};

/// `vfx_particle_post_motionBlur`: the particle's own motion by the vertex's light (1) and Motion
/// Blur Velocity Scale, over its shape.
public struct VfxScreenParticleMotion : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float coverage = VfxScreenCoverageBlurShape.shape(i) * VfxScreenEdgeSoft.edge(i);
        float2 velocity = (VfxBlurParticleLayout.motion(i) * VfxParticleLayout.vertexLight(i).xy) * mat(MotionBlurVelocityScale);
        return float4(velocity, 0.0, coverage);
    }
};

/// `vfx_particle_post_blur`: along the quad's V axis on the screen (its bitangent, x turned as
/// the screen's V runs down), by Motion Blur Intensity; over the shape (`12`) by noise 1 (`97`).
public struct VfxScreenParticleAxisBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 tangent = VfxBlurParticleLayout.quadTangent(i);
        float2 bitangent = cross(VfxBlurParticleLayout.quadNormal(i), tangent.xyz).xy;
        float noise = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_noise1)).x;
        float shape = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_shape)).x;
        float2 axis = ((VfxParticleLayout.vertexLight(i).xy * tangent.w) * bitangent) * mat(MotionBlurIntensity);
        return float4(-axis.x, axis.y, 0.0, shape * noise);
    }
};
