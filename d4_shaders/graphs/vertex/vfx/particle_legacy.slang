// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The old particles' vertex graphs (V5 round 2, fork D, roots/vfx/particle_vs.slang and
// roots/vfx/particle_unfogged_vs.slang): the `DEPRECATED_particle_*` programs pass their UV sets
// with no fresnel (graphs/vertex/vfx/particle_unique.slang's VfxParticleSetsUvsWith), the lit
// ones the light in front under the dimming lights.

#include "prelude.slangh"
__include "graphs/vertex/vfx/particle_unique";

/// The unfogged lit form (`_aMask`): the light in front under the dimming lights (TEXCOORD4), as
/// VfxParticleLitFrontDimmed's, and no fog volume (TEXCOORD5).
public struct VfxParticleLitFrontNoVolume : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        float4 front = float4(1.0, 1.0, 1.0, 1.0);
        [branch]
        if (appearance::particleLit() > 0.5)
            front = vertexlight::particleLighting<true>(v.texcoord9().xyz, viewNormal).front;
        o.setTexcoord4(front);
        o.setTexcoord5(float4(0.0, 0.0, 0.0, 1.0));
    }
};
