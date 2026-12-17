// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The particle vertex programs' graphs (V3, fork V, roots/vfx/particle_vs.slang): where the
// record's UV sets ride, and the light the lit forms pass.

#include "prelude.slangh"

/// @p xy with zw undefined, so a store of it leaves those lanes unwritten.
float4 vfxParticleHalfPair(float2 xy)
{
    float4 r;
    r.xy = xy;
    return r;
}

/// kSets of the record's UV sets two to an interpolant from TEXCOORD7 (an odd one's zw left
/// unwritten), its flat values (TEXCOORD10) in the next, and the fresnel in the one after.
/// The auxiliary alpha (COLOR1.w) where kAux is 1, else 1.
public struct VfxParticleUvs<let kSets : int, let kAux : int> : IParticleUvs
{
    public static float auxAlpha(VertexIn v) { return kAux != 0 ? v.color1().w : 1.0; }

    public static void vertex(VertexIn v, float fresnel, inout Interpolants o)
    {
        for (int j = 0; j < kSets; j += 2)
        {
            float2 first = particle::uvSet(v, j);
            o.setTexcoord(7 + j / 2, j + 1 < kSets ? float4(first, particle::uvSet(v, j + 1)) : vfxParticleHalfPair(first));
        }
        o.setTexcoord(7 + (kSets + 1) / 2, v.texcoord10());
        o.setTexcoord(8 + (kSets + 1) / 2, float4(fresnel, 0.0, 0.0, 0.0));
    }
};

/// The unlit forms: the light in front whole (TEXCOORD4) and no fog volume (TEXCOORD5).
public struct VfxParticleUnlit : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        o.setTexcoord4(float4(1.0, 1.0, 1.0, 1.0));
        o.setTexcoord5(float4(0.0, 0.0, 0.0, 1.0));
    }
};

/// The lit forms: where the particle is lit (CBOther 23.w), the frame's lights at its centre
/// (TEXCOORD9) on the vertex's normal, in front (TEXCOORD4) and through it (TEXCOORD6), else
/// the light in front whole and none through; and the froxel fog to the vertex (TEXCOORD5).
public struct VfxParticleLit : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        float4 front = float4(1.0, 1.0, 1.0, 1.0);
        float3 back = float3(0.0, 0.0, 0.0);
        [branch]
        if (vertexlight::litSwitch() > 0.5)
        {
            vertexlight::Lighting l = vertexlight::particleLighting(v.texcoord9().xyz, viewNormal);
            front = l.front;
            back = l.back;
        }
        o.setTexcoord4(front);
        o.setTexcoord5(vertexlight::froxelFog(viewPos, clip));
        o.setTexcoord6(float4(back, 0.0));
    }
};
