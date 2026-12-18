// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The G-buffer particle vertex root (V4, fork V): `vfx_particle_gBuffer_uber_lit`'s family,
// `particle_pbr` and the hollow goop's `_proc_particle` billboards. The corner is placed off
// the same record as the forward particle root's (roots/vfx/particle_vs.slang); what the
// G-buffer is handed differs: the view point, the screen point, and the view-space normal and
// tangent (the quad's frame x), with no light, fog or fresnel. U routes the rest.

#include "prelude.slangh"

/// What a G-buffer particle program passes on past the billboard's view-space frame: the
/// auxiliary alpha TEXCOORD2.w carries, and the interpolants from TEXCOORD7, off the record,
/// the corner's offset @p corner (POSITION.xy) and its point @p p in the object's space.
public interface IParticleGBufferUvs
{
    static float auxAlpha(VertexIn v);
    static void vertex(VertexIn v, float2 corner, float3 p, inout Interpolants o);
}

[shader("vertex")]
public Interpolants vfx_particle_gbuffer_vs_main<U : IParticleGBufferUvs>(VertexIn v)
{
    particle::Billboard b = particle::billboard(v);
    float4 viewPos = vertex::applyRows(draw::worldView(), b.corner);
    float4 clip = mul(scene::projection(), viewPos);

    Interpolants o;
    o.setPosition(clip);
    o.setTexcoord0(viewPos);
    o.setTexcoord1(particle::screenPoint(v, clip));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord2(float4(particle::viewNormal(normalMatrix, b.normal), U.auxAlpha(v)));
    o.setTexcoord3(float4(vertex::unitOrZero(mul(normalMatrix, particle::frameX(b.facing))), 1.0));
    vfxSetColor(v, o);
    U.vertex(v, v.position().xy, b.corner, o);
    return o;
}
