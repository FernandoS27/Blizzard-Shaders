// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The particle vertex root (V3, fork V): `vfx_particle_blend_uber_{unlit,lit}`'s billboards,
// a corner a vertex, placed off the record the CPU builds (nodes/vertex/particle.slang) in the
// object's space, then the forward interpolants. U routes the record's UV sets, L the light the
// lit forms pass.

#include "prelude.slangh"

/// The particle programs' interpolants from TEXCOORD7: the record's UV sets, its flat values
/// and the fresnel the root computed; and the auxiliary alpha TEXCOORD2.w carries.
public interface IParticleUvs
{
    static float auxAlpha(VertexIn v);
    static void vertex(VertexIn v, float fresnel, inout Interpolants o);
}

/// What a particle's light passes the pixel half (TEXCOORD4..6), from the vertex's view and
/// clip points and its view-space normal.
public interface IParticleLight
{
    static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o);
}

[shader("vertex")]
public Interpolants vfx_particle_vs_main<U : IParticleUvs, L : IParticleLight>(VertexIn v)
{
    particle::Billboard b = particle::billboard(v);
    float3 worldPos = vertex::applyRows(draw::world(), b.corner);
    float4 viewPos = vertex::applyRows(draw::worldView(), b.corner);
    float4 clip = mul(scene::projection(), viewPos);

    Interpolants o;
    o.setPosition(clip);
    o.setTexcoord0(viewPos);
    o.setTexcoord1(particle::screenPoint(v, clip));
    float3 viewNormal = particle::viewNormal(draw::normalMatrix(), b.normal);
    o.setTexcoord2(float4(viewNormal, U.auxAlpha(v)));
    L.light(v, viewPos, clip, viewNormal, o);
    o.setFog(float4(vfx::blendFogDistance(worldPos), 0.0, 0.0, 0.0));
    o.setTexcoord15(float4(vfx::blendPlayersFade(worldPos), 0.0, 0.0, 0.0));
    vfxSetColor(v, o);
    U.vertex(v, particle::fresnel(b.normal), o);
    return o;
}
