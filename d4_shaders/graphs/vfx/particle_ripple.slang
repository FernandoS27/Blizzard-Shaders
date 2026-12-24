// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A ring on the water (V9, `particle_water_sim`, layer 5), as the ripple field holds it: a height
// the water's programs difference into a normal (scene::rippleField, pass texture 20). The field
// is seen straight from above, so this graph meets no scene and no light. Its root is
// roots/vfx/ripple_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_gbuffer";

// The UV pairs are packed two to a TEXCOORD from 7 (distortion, shape, dissolve), then the quad's
// corner and the values, as the polar particles' (graphs/vfx/particle_gbuffer.slang).

namespace diablo4::ripple
{
/// The ripples fade out near the field's sides: past 0.9 on -1..1 less half a texel, by
/// 1 / (1 - 0.9) as the game's compiler rounded it.
static const float kEdge = 0.9;
static const float kEdgeScale = asfloat(0x411FFFFEu);

/// What is left of a ripple by the field's sides, on each axis.
float2 edgeFade(Interpolants i)
{
    float2 texel = scene::targetFromPixel(float2(1.0, 1.0));
    float2 onField = (i.position().xy * 2.0) * texel - 1.0;
    return 1.0 - saturate(((abs(onField) - kEdge) + texel) * kEdgeScale);
}

/// A map read at UV @p uv, two mips finer than its own.
float4 sampleFine(Texture2D<float4> map, float2 uv) { return map.SampleBias(vfxNoiseSampler, uv, scene::mipBias() - 2.0); }
} // namespace diablo4::ripple

/// The shape (`12`) moved by the distortion map (`105`), by the vertex's alpha and Ripple Strength,
/// cut by the dissolve mask (`94`) as its amount falls. The two maps are read around the quad's
/// centre where their Use PolarUV is on.
public struct VfxParticleRipple : IRippleGraph
{
    static float2 around(VfxParticlePolar p, float2 pair, float2 tiling, bool polar)
    {
        return polar ? p.at<VfxParticleDistortionOff>(pair, tiling, float2(0.0, 0.0), 0.0, false) : pair;
    }

    public static float height(Interpolants i)
    {
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 dissolveUv = around(p, vfxParticlePair(i, D4_VFX_PAIR_dissolve), float2(mat(DissolveMaskVTiling), mat(DissolveMaskUTiling)),
                                   matOn(DissolveUsePolarUV));
        float2 distortionUv = around(p, vfxParticlePair(i, D4_VFX_PAIR_distortion),
                                     float2(mat(DistortionMap1VTiling), mat(DistortionMap1UTiling)), matOn(DistortionMap1UsePolarUV));
        float keep = saturate(toSigned(VfxParticleLayout.dissolveAmount(i)) + ripple::sampleFine(vfx::dissolveMap, dissolveUv).x);

        float2 strength = (float2(mat(UVDistortion1UStrength), mat(UVDistortion1VStrength)) * VfxParticleLayout.values(i).y) *
                          mat(UVDistortionShapeStrength);
        float2 push = toSigned(ripple::sampleFine(vfx::distortionMap1, distortionUv).xy) * strength;
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, push + vfxParticlePair(i, D4_VFX_PAIR_shape)).x;

        float2 edge = ripple::edgeFade(i);
        return ((((edge.x * i.color0().w) * keep) * edge.y) * mat(RippleStrength)) * shape;
    }
};
