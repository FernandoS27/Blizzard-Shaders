// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex graphs of the effects that move the scene (V6): the polar distortion's and the
// quad blur's particles (roots/vfx/particle_unfogged_vs.slang), the distortion trail's strip
// (roots/vfx/trail_vs.slang).

#include "prelude.slangh"
__include "graphs/vertex/vfx/particle_gbuffer";
__include "graphs/vertex/vfx/particle_unique";
__include "graphs/vertex/vfx/uvs";

/// `vfx_particle_post_distortion_polar` and the water's ripple (`particle_water_sim`): kSets of the
/// record's UV sets two to an interpolant from TEXCOORD7, the corner's UV and the flat values, as
/// VfxParticleGBufferUvs lays them for a polar form; no tangent or fresnel. T has the auxiliary
/// alpha: the ripple's dissolve amount, 1 for the distortion.
public struct VfxParticleCornerUvs<let kSets : int, T : IParticleGBufferTail> : IParticleUvs
{
    public static float auxAlpha(VertexIn v) { return T.auxAlpha(v); }

    public static void vertex(VertexIn v, float fresnel, inout Interpolants o)
    {
        VfxParticleGBufferUvs<kSets, 1, T>.vertex(v, v.position().xy, float3(0.0, 0.0, 0.0), o);
    }
};

/// `vfx_particle_post_blur`: VfxParticleSetsUvsWith's sets, and the quad's tangent (its frame's x)
/// in view space at TEXCOORD3.
public struct VfxParticleTangentUvs<let kSets : int> : IParticleUvs
{
    public static float auxAlpha(VertexIn v) { return 1.0; }

    public static void vertex(VertexIn v, float fresnel, inout Interpolants o)
    {
        float3 tangent = mul(draw::normalMatrix(), particle::frameX(particle::facing(v)));
        o.setTexcoord3(float4(vertex::unitOrZero(tangent), 1.0));
        VfxParticleSetsUvsWith<kSets, VfxParticleTailNoAux>.vertex(v, fresnel, o);
    }
};

/// `vfx_ropeOrTrail_postDistortion`: VfxRopeUvs's values and pairs, and the draw's fade on
/// COLOR0's x in place of the vertex's colour.
public struct VfxRopeFadeUvs<let kCount : int, let kPairs0 : int, let kPairs7 : int, let kPairs14 : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        VfxRopeUvs<kCount, kPairs0, kPairs7, kPairs14>.vertex(v, o);
        o.setColor0(float4(draw::fade(), 0.0, 0.0, 0.0));
    }
};
