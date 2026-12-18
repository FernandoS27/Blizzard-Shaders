// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward polar particles' vertex graph (V5, fork V, roots/vfx/particle_vs.slang),
// `vfx_particle_blend_uber_{unlit,lit}_polar`: the G-buffer polar forms' interpolants
// (graphs/vertex/vfx/particle_gbuffer.slang) on the forward billboard, and no fresnel.

#include "prelude.slangh"
__include "graphs/vertex/vfx/particle_gbuffer";

/// The quad's tangent (its frame's x) in view space at TEXCOORD3, as the G-buffer forms pass it;
/// then kSets of the record's UV sets from TEXCOORD7, the corner's UV and the flat values, as
/// VfxParticleGBufferUvs lays them for a polar form. The auxiliary alpha is COLOR1.w.
public struct VfxParticlePolarUvs<let kSets : int> : IParticleUvs
{
    public static float auxAlpha(VertexIn v) { return v.color1().w; }

    public static void vertex(VertexIn v, float fresnel, inout Interpolants o)
    {
        float3 tangent = mul(draw::normalMatrix(), particle::frameX(particle::facing(v)));
        o.setTexcoord3(float4(vertex::unitOrZero(tangent), 1.0));
        VfxParticleGBufferUvs<kSets, 1, VfxParticleTailNone>.vertex(v, v.position().xy, float3(0.0, 0.0, 0.0), o);
    }
};

/// The lit polar forms: VfxParticleLit's light under the frame's dimming lights
/// (nodes/vfx/forward_dimmers.slang).
public struct VfxParticleLitDimmed : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        particle::passLight<true>(v, viewPos, clip, viewNormal, o);
    }
};
