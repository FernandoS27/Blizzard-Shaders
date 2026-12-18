// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unfogged particle vertex root (V5 round 2, fork E): `vfx_particle_blend_uber_unlit_UI`'s
// billboards. The forward particle root's (roots/vfx/particle_vs.slang) with no fog distance
// (FOG0) and no players' fade (TEXCOORD15): the interface draws over the fog.

#include "prelude.slangh"

[shader("vertex")]
public Interpolants vfx_particle_unfogged_vs_main<U : IParticleUvs, L : IParticleLight>(VertexIn v)
{
    particle::Billboard b = particle::billboard(v);
    float4 viewPos = vertex::applyRows(draw::worldView(), b.corner);
    float4 clip = mul(scene::projection(), viewPos);

    Interpolants o;
    o.setPosition(clip);
    o.setTexcoord0(viewPos);
    o.setTexcoord1(particle::screenPoint(v, clip));
    float3 viewNormal = particle::viewNormal(draw::normalMatrix(), b.normal);
    o.setTexcoord2(float4(viewNormal, U.auxAlpha(v)));
    L.light(v, viewPos, clip, viewNormal, o);
    vfxSetColor(v, o);
    U.vertex(v, particle::fresnel(b.normal), o);
    return o;
}
