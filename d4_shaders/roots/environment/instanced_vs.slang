// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The instanced environment's vertex root: scene pieces and Remesh, drawn from
// the instance stream (world rows at TEXCOORD5..7, last frame's at 9..11, the
// normal matrix at 13..15, the fade at 17). A graph that animates its vertices
// moves the object-space position once: last frame's clip position takes it too,
// unless the root runs the step again on last frame's clock (kLast).

implementing d4_shaders;
using namespace diablo4;

namespace diablo4
{
/// The instance's fade from its TEXCOORD17.
public interface IInstanceFade
{
    static float fade(float4 t17);
}

[ForceInline]
Interpolants instancedVs<G : vertex::IGraph, F : vertex::INormalFrame, A : vertex::IAnim, D : IInstanceFade,
                             let kLast : int>(VertexIn v)
{
    float3 p = v.position().xyz;
    float3 n = v.normal().xyz;
    A.displace(v, false, p, n);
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
    o.setTexcoord2(vertex::tangentOut(mul(frame, v.tangent().xyz), v.tangent().w));

    float3 prevP = p;
    if (kLast != 0)
    {
        float3 prevN = v.normal().xyz;
        prevP = v.position().xyz;
        A.displace(v, true, prevP, prevN);
    }
    float4x4 prevView = scene::prevView();
    float4 pw0 = v.texcoord9(), pw1 = v.texcoord10(), pw2 = v.texcoord11();
    o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(vertex::composeRow(prevView[0], pw0, pw1, pw2), prevP),
                                     vertex::applyRow(vertex::composeRow(prevView[1], pw0, pw1, pw2), prevP),
                                     vertex::applyRow(vertex::composeRow(prevView[2], pw0, pw1, pw2), prevP))));

    vertex::setFade(o, D.fade(v.texcoord17()));

    G.vertex(v, o);
    return o;
}
} // namespace diablo4

/// x, its .y raised to the appearance's floor first: the template's.
public struct FadeFloored : IInstanceFade
{
    public static float fade(float4 t17) { return max(appearance::fadeFloor(), t17.y) * t17.x; }
};

/// x alone (the one-sided banners).
public struct FadeUnfloored : IInstanceFade
{
    public static float fade(float4 t17) { return t17.x; }
};

[shader("vertex")]
public Interpolants instanced_vs_main<G : vertex::IGraph, F : vertex::INormalFrame>(VertexIn v)
{
    return instancedVs<G, F, NoVertexAnim, FadeFloored, 0>(v);
}

[shader("vertex")]
public Interpolants instanced_anim_vs_main<G : vertex::IGraph, F : vertex::INormalFrame, A : vertex::IAnim>(VertexIn v)
{
    return instancedVs<G, F, A, FadeFloored, 0>(v);
}

[shader("vertex")]
public Interpolants instanced_anim_fade_vs_main<G : vertex::IGraph, F : vertex::INormalFrame, A : vertex::IAnim,
                                                  D : IInstanceFade>(VertexIn v)
{
    return instancedVs<G, F, A, D, 0>(v);
}

/// The step run again on last frame's clock for last frame's position.
[shader("vertex")]
public Interpolants instanced_anim_last_vs_main<G : vertex::IGraph, F : vertex::INormalFrame, A : vertex::IAnim,
                                                  D : IInstanceFade>(VertexIn v)
{
    return instancedVs<G, F, A, D, 1>(v);
}
