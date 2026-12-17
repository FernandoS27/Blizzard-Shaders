// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The particle vertex root (V3, fork V): `vfx_particle_blend_uber_{unlit,lit}`'s billboards,
// a corner a vertex, placed off the record the CPU builds (nodes/vfx/particle_vertex.slang)
// in the object's space, then the forward interpolants. U routes the record's UV sets, L the
// light the lit forms pass.

#include "prelude.slangh"

[shader("vertex")]
public Interpolants vfx_particle_vs_main<U : IParticleUvs, L : IParticleLight>(VertexIn v)
{
    float4 pos = v.position();
    float4 centre = v.texcoord9();
    float4 q = particle::rolledFacing(particle::ownFacing() > 0.0 ? v.texcoord8() : particle::viewFacing(), centre.w);
    float2 align = particle::alignment();
    float3 p = particle::placeCorner(q, centre.xyz, float2(align.x * pos.z + pos.x, align.y * pos.w + pos.y));
    float3 n = particle::bentNormal(q, pos.xy);

    float3x4 world = draw::world();
    float3 worldPos = float3(vertex::applyRow(world[0], p), vertex::applyRow(world[1], p), vertex::applyRow(world[2], p));
    float4x4 worldView = draw::worldView();
    float4 viewPos = float4(vertex::applyRow(worldView[0], p), vertex::applyRow(worldView[1], p),
                            vertex::applyRow(worldView[2], p), vertex::applyRow(worldView[3], p));
    float4 clip = mul(scene::projection(), viewPos);

    Interpolants o;
    o.setPosition(clip);
    o.setTexcoord0(viewPos);
    float4 screen = v.texcoord11();
    o.setTexcoord1(float4(screen.x / clip.w, -screen.y / clip.w, 0.0, 0.0));
    float3 viewNormal = normalize(mul(draw::normalMatrix(), n));
    if (particle::normalUp() > 0.5)
    {
        float4x4 view = scene::view();
        viewNormal = normalize(float3(view[0].z, view[1].z, view[2].z));
    }
    o.setTexcoord2(float4(viewNormal, U.auxAlpha(v)));
    L.light(v, viewPos, clip, viewNormal, o);
    o.setFog(float4(vfx::blendFogDistance(worldPos), 0.0, 0.0, 0.0));
    o.setTexcoord15(float4(vfx::blendPlayersFade(worldPos), 0.0, 0.0, 0.0));
    vfxSetColor(v, o);
    U.vertex(v, particle::fresnel(n), o);
    return o;
}
