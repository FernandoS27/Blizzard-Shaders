// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit uber particle's variants' vertex graphs (V5 round 2, fork F, roots/vfx/particle_vs.slang):
// `_flow`, `_emissive`, `_fakeReflection`, `_nearMask` and their kin pass their UV sets with no
// fresnel; some pass no light from behind; the environment's `_noShadow` forms light without
// the shadow maps.

#include "prelude.slangh"
__include "graphs/vertex/vfx/particle_gbuffer";

/// kSets of the record's UV sets (up to 8) two to an interpolant from TEXCOORD7, then the flat
/// values; no fresnel. The auxiliary alpha is COLOR1.w.
public struct VfxParticleSetsUvs<let kSets : int> : IParticleUvs
{
    public static float auxAlpha(VertexIn v) { return v.color1().w; }

    public static void vertex(VertexIn v, float fresnel, inout Interpolants o)
    {
        VfxParticleGBufferUvs<kSets, 0, VfxParticleTailNone>.vertex(v, v.position().xy, float3(0.0, 0.0, 0.0), o);
    }
};

/// The lit forms that pass only the light in front (TEXCOORD4) and the fog volume (TEXCOORD5):
/// VfxParticleLit with nothing through the particle.
public struct VfxParticleLitFront : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        float4 front = float4(1.0, 1.0, 1.0, 1.0);
        [branch]
        if (appearance::particleLit() > 0.5)
            front = vertexlight::particleLighting<false>(v.texcoord9().xyz, viewNormal).front;
        o.setTexcoord4(front);
        o.setTexcoord5(vertexlight::froxelFog(viewPos, clip));
    }
};

/// The environment's `_noShadow` forms: VfxParticleLit's light with no shadow maps
/// (vertexlight::particleLightingUnshadowed).
public struct VfxParticleLitUnshadowed : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        float4 front = float4(1.0, 1.0, 1.0, 1.0);
        float3 back = float3(0.0, 0.0, 0.0);
        [branch]
        if (appearance::particleLit() > 0.5)
        {
            vertexlight::Lighting l = vertexlight::particleLightingUnshadowed(v.texcoord9().xyz, viewNormal);
            front = l.front;
            back = l.back;
        }
        o.setTexcoord4(front);
        o.setTexcoord5(vertexlight::froxelFog(viewPos, clip));
        o.setTexcoord6(float4(back, 0.0));
    }
};
