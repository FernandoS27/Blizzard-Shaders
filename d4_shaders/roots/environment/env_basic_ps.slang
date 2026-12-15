// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `env_basic` (pixel): the environment's G-buffer programs that share the
// basic template, `scene_def_gbuff_*` and `prop_def_gbuff_*` but the layered
// ones. A slot picks its shader's graph, the pass's alpha test and how back
// faces turn.

implementing d4_shaders;

[shader("fragment")]
public D4GBuffer env_basic_ps_main<G : ID4Graph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    return d4WriteGBuffer<A, F>(G.evaluate(i), i);
}

/// The same template for a graph whose normal is built in view space (water).
[shader("fragment")]
public D4GBuffer env_view_ps_main<G : ID4ViewGraph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    D4Surface s = G.evaluate(i);
    return d4WriteGBufferPacked<A, F>(s, s.normal, s.metal, i);
}

/// A view-space graph that also passes light through: the targets' w carry it.
public interface ID4ViewTranslucentGraph : ID4ViewGraph
{
    /// RT0..RT3's w, from the surface the graph returned.
    static float4 translucency(D4Surface s, D4Interpolants i);
}

[shader("fragment")]
public D4GBuffer env_view_translucent_ps_main<G : ID4ViewTranslucentGraph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    D4Surface s = G.evaluate(i);
    D4GBuffer o = d4WriteGBufferPacked<A, F>(s, s.normal, s.metal, i);
    float4 w = G.translucency(s, i);
    o.rt0.w = w.x;
    o.rt1.w = w.y;
    o.rt2.w = w.z;
    o.rt3.w = w.w;
    return o;
}

/// How a hair program turns a back face's normal; the strand is made tangent to the
/// turned one.
public interface IHairFacing
{
    static float3 turn(float3 n, D4Interpolants i);
}

/// Turned when the draw is two-sided (CBAppearance's flag).
public struct HairFacingTwoSided : IHairFacing
{
    public static float3 turn(float3 n, D4Interpolants i)
    {
        return i.isFrontFace() || (d4AppearanceFlags() & 2u) == 0u ? n : -n;
    }
};

public struct HairFacingNone : IHairFacing
{
    public static float3 turn(float3 n, D4Interpolants i) { return n; }
};

/// Turned on every back face (the face read without CBAppearance's flag).
public struct HairFacingAlways : IHairFacing
{
    public static float3 turn(float3 n, D4Interpolants i) { return i.isFrontFace() ? n : -n; }
};

/// The cinematics' hair: the actors' hair template (actor_hair_ps_main) with the
/// environment's facing.
[shader("fragment")]
public D4GBuffer env_hair_ps_main<G : ID4ActorHairGraph, A : IAlphaTest, F : IHairFacing>(D4Interpolants i)
{
    D4ActorHair h = G.evaluate(i);
    D4ActorSurface s = h.surface;
    A.apply(s.alpha);
    float3 nf = F.turn(normalize(s.viewNormal), i);
    float3 d = normalize(h.strand);
    float3 o = d - nf * dot(d, nf);
    float r = rsqrt(dot(o, o));
    float e = sqrt((r * 8.0) * o.z + 8.0);
    D4GBuffer g;
    g.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, (o.x * r) / e + 0.5);
    g.rt1 = float4(d4Spheremap(nf), d4EncodeEmission(s.emission), 1.0);
    g.rt2 = float4(s.roughness, h.shading, s.ao, (o.y * r) / e + 0.5);
    g.rt3 = float4(s.albedo, h.shift);
    return g;
}

/// An anisotropic graph: the surface, and the flow's direction (xy, -1..1, along the
/// vertex tangent frame) and the anisotropy's strength (z).
public interface ID4AnisoGraph
{
    static D4Surface evaluate(D4Interpolants i);
    static float3 flow(D4Interpolants i);
}

/// The anisotropic model: RT0.w and RT2.w carry the flow made tangent to the
/// (turned) normal, spheremap-encoded; RT3.w its strength.
[shader("fragment")]
public D4GBuffer env_aniso_ps_main<G : ID4AnisoGraph, A : IAlphaTest, F : IHairFacing>(D4Interpolants i)
{
    D4Surface s = G.evaluate(i);
    d4Clip(s.coverage > 0.5 ? 1.0 : -1.0);
    A.apply(s.alpha);
    float4 t = i.viewTangent();
    float3 bitangent = cross(i.viewNormal(), t.xyz) * t.w;
    float3 nf = F.turn(normalize(mul(s.normal, float3x3(t.xyz, bitangent, i.viewNormal()))), i);
    float3 f = G.flow(i);
    float3 d = normalize(f.x * t.xyz + bitangent * f.y);
    float3 o = d - nf * dot(d, nf);
    float r = rsqrt(dot(o, o));
    float e = sqrt((r * 8.0) * o.z + 8.0);
    D4GBuffer g;
    g.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, (o.x * r) / e + 0.5);
    g.rt1 = float4(d4Spheremap(nf), d4EncodeEmission(s.emission), 0.666666687);
    g.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, (o.y * r) / e + 0.5);
    g.rt3 = float4(s.albedo, f.z);
    return g;
}

/// An anisotropic graph whose flow is a view-space direction of its own.
public interface ID4AnisoViewGraph
{
    static D4Surface evaluate(D4Interpolants i);
    /// xyz the flow, unnormalised; w the anisotropy's strength.
    static float4 flow(D4Interpolants i);
}

/// env_aniso_ps_main for a flow the graph builds in view space.
[shader("fragment")]
public D4GBuffer env_aniso_view_ps_main<G : ID4AnisoViewGraph, A : IAlphaTest, F : IHairFacing>(D4Interpolants i)
{
    D4Surface s = G.evaluate(i);
    d4Clip(s.coverage > 0.5 ? 1.0 : -1.0);
    A.apply(s.alpha);
    float3 nf = F.turn(normalize(d4TangentToView(s.normal, i)), i);
    float4 f = G.flow(i);
    float3 d = normalize(f.xyz);
    float3 o = d - nf * dot(d, nf);
    float r = rsqrt(dot(o, o));
    float e = sqrt((r * 8.0) * o.z + 8.0);
    D4GBuffer g;
    g.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, (o.x * r) / e + 0.5);
    g.rt1 = float4(d4Spheremap(nf), d4EncodeEmission(s.emission), 0.666666687);
    g.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, (o.y * r) / e + 0.5);
    g.rt3 = float4(s.albedo, f.w);
    return g;
}
