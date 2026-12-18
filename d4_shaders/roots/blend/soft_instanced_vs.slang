// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The soft parallax surface's vertex root (`scene_def_gsoft_parallaxocclusion`): the
// instanced environment's (roots/environment/instanced_vs.slang) with the vertex's normal
// and tangent replaced by the object's up and its V before anything reads them, where
// EnvForceVertNormalUp says. The instanced root reads both straight from the stream.

#include "prelude.slangh"

namespace diablo4::soft
{
/// The object's up and the tangent along its V that EnvForceVertNormalUp puts in place of the vertex's.
static const float3 kUpNormal = float3(0.0, 0.0, 1.0);
static const float4 kUpTangent = float4(0.0, 1.0, 0.0, 1.0);
} // namespace diablo4::soft

[shader("vertex")]
public Interpolants soft_instanced_up_vs_main<G : vertex::IGraph, F : vertex::INormalFrame>(VertexIn v)
{
    bool up = matOn(EnvForceVertNormalUp);
    float4 tangent = up ? soft::kUpTangent : v.tangent();
    float3 n = up ? soft::kUpNormal : v.normal().xyz;
    float3 p = v.position().xyz;
    float4x4 view = scene::view();
    float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
    float4 m0 = vertex::composeRow(view[0], w0, w1, w2), m1 = vertex::composeRow(view[1], w0, w1, w2),
           m2 = vertex::composeRow(view[2], w0, w1, w2), m3 = vertex::composeRow(view[3], w0, w1, w2);
    float4 viewPos = float4(vertex::applyRow(m0, p), vertex::applyRow(m1, p), vertex::applyRow(m2, p), vertex::applyRow(m3, p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 frame = F.frame(v, float3x3(m0.xyz, m1.xyz, m2.xyz));
    o.setTexcoord1(float4(normalize(mul(frame, n)), 0.0));
    o.setTexcoord2(vertex::tangentOut(mul(frame, tangent.xyz), tangent.w));

    float4x4 prevView = scene::prevView();
    float4 pw0 = v.texcoord9(), pw1 = v.texcoord10(), pw2 = v.texcoord11();
    o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(vertex::composeRow(prevView[0], pw0, pw1, pw2), p),
                                     vertex::applyRow(vertex::composeRow(prevView[1], pw0, pw1, pw2), p),
                                     vertex::applyRow(vertex::composeRow(prevView[2], pw0, pw1, pw2), p))));

    vertex::setFade(o, FadeFloored.fade(v.texcoord17()));

    G.vertex(v, o);
    return o;
}
