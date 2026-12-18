// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unlit uber particle's variants' vertex graphs (V5 round 2, fork E, roots/vfx/particle_vs.slang):
// their UV sets ride as the lit variants' do (VfxParticleSetsUvs); `_emissive` passes the fog
// volume beside the light in front.

#include "prelude.slangh"
__include "graphs/vertex/vfx/particle_variants";

/// `_emissive`: the light in front whole (TEXCOORD4) and the fog volume (TEXCOORD5).
public struct VfxParticleUnlitFogVolume : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        o.setTexcoord4(float4(1.0, 1.0, 1.0, 1.0));
        o.setTexcoord5(vertexlight::froxelFog(viewPos, clip));
    }
};
