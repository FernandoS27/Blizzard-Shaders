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

/// The instance's fade from its TEXCOORD17.
public interface ID4InstanceFade
{
    static float fade(float4 t17);
}

/// x, its .y raised to the appearance's floor first: the template's.
public struct FadeFloored : ID4InstanceFade
{
    public static float fade(float4 t17) { return max(d4AppearanceFadeFloor(), t17.y) * t17.x; }
};

/// x alone (the one-sided banners).
public struct FadeUnfloored : ID4InstanceFade
{
    public static float fade(float4 t17) { return t17.x; }
};

[ForceInline]
D4Interpolants d4InstancedVs<G : ID4VertexGraph, F : ID4NormalFrame, A : ID4VertexAnim, D : ID4InstanceFade,
                             let kLast : int>(D4VertexIn v)
{
    float3 p = v.position().xyz;
    float3 n = v.normal().xyz;
    A.displace(v, false, p, n);
    float4x4 view = d4View();
    float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
    float4 m0 = d4ComposeRow(view[0], w0, w1, w2), m1 = d4ComposeRow(view[1], w0, w1, w2),
           m2 = d4ComposeRow(view[2], w0, w1, w2), m3 = d4ComposeRow(view[3], w0, w1, w2);
    float4 viewPos = float4(d4ApplyRow(m0, p), d4ApplyRow(m1, p), d4ApplyRow(m2, p), d4ApplyRow(m3, p));

    D4Interpolants o;
    o.setPosition(mul(d4Projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 frame = F.frame(v, float3x3(m0.xyz, m1.xyz, m2.xyz));
    o.setTexcoord1(float4(normalize(mul(frame, n)), 0.0));
    o.setTexcoord2(d4TangentOut(mul(frame, v.tangent().xyz), v.tangent().w));

    float3 prevP = p;
    if (kLast != 0)
    {
        float3 prevN = v.normal().xyz;
        prevP = v.position().xyz;
        A.displace(v, true, prevP, prevN);
    }
    float4x4 prevView = d4PrevView();
    float4 pw0 = v.texcoord9(), pw1 = v.texcoord10(), pw2 = v.texcoord11();
    o.setTexcoord4(d4PrevClip(float3(d4ApplyRow(d4ComposeRow(prevView[0], pw0, pw1, pw2), prevP),
                                     d4ApplyRow(d4ComposeRow(prevView[1], pw0, pw1, pw2), prevP),
                                     d4ApplyRow(d4ComposeRow(prevView[2], pw0, pw1, pw2), prevP))));

    d4SetFade(o, D.fade(v.texcoord17()));

    G.vertex(v, o);
    return o;
}

[shader("vertex")]
public D4Interpolants instanced_vs_main<G : ID4VertexGraph, F : ID4NormalFrame>(D4VertexIn v)
{
    return d4InstancedVs<G, F, NoVertexAnim, FadeFloored, 0>(v);
}

[shader("vertex")]
public D4Interpolants instanced_anim_vs_main<G : ID4VertexGraph, F : ID4NormalFrame, A : ID4VertexAnim>(D4VertexIn v)
{
    return d4InstancedVs<G, F, A, FadeFloored, 0>(v);
}

[shader("vertex")]
public D4Interpolants instanced_anim_fade_vs_main<G : ID4VertexGraph, F : ID4NormalFrame, A : ID4VertexAnim,
                                                  D : ID4InstanceFade>(D4VertexIn v)
{
    return d4InstancedVs<G, F, A, D, 0>(v);
}

/// The step run again on last frame's clock for last frame's position.
[shader("vertex")]
public D4Interpolants instanced_anim_last_vs_main<G : ID4VertexGraph, F : ID4NormalFrame, A : ID4VertexAnim,
                                                  D : ID4InstanceFade>(D4VertexIn v)
{
    return d4InstancedVs<G, F, A, D, 1>(v);
}
