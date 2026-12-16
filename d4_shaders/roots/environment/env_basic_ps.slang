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
    static float3 turn(float3 normal, D4Interpolants i);
}

/// Turned when the draw is two-sided (CBAppearance's flag).
public struct HairFacingTwoSided : IHairFacing
{
    public static float3 turn(float3 normal, D4Interpolants i)
    {
        return i.isFrontFace() || (d4AppearanceFlags() & 2u) == 0u ? normal : -normal;
    }
};

public struct HairFacingNone : IHairFacing
{
    public static float3 turn(float3 normal, D4Interpolants i) { return normal; }
};

/// Turned on every back face (the face read without CBAppearance's flag).
public struct HairFacingAlways : IHairFacing
{
    public static float3 turn(float3 normal, D4Interpolants i) { return i.isFrontFace() ? normal : -normal; }
};

/// The cinematics' hair: the actors' hair template (actor_hair_ps_main) with the
/// environment's facing.
[shader("fragment")]
public D4GBuffer env_hair_ps_main<G : ID4ActorHairGraph, A : IAlphaTest, F : IHairFacing>(D4Interpolants i)
{
    D4ActorHair h = G.evaluate(i);
    D4ActorSurface s = h.surface;
    A.apply(s.alpha);
    float3 turned = F.turn(normalize(s.viewNormal), i);
    float2 strand = d4EncodeTangentDirection(normalize(h.strand), turned);
    D4GBuffer o;
    o.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, strand.x);
    o.rt1 = float4(d4Spheremap(turned), d4EncodeEmission(s.emission), 1.0);
    o.rt2 = float4(s.roughness, h.shading, s.ao, strand.y);
    o.rt3 = float4(s.albedo, h.shift);
    return o;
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
    float3x3 frame = i.tangentFrame();
    float3 turned = F.turn(normalize(mul(s.normal, frame)), i);
    float3 flow = G.flow(i);
    return d4AnisoTargets(s, i, turned, normalize(flow.x * frame[0] + frame[1] * flow.y), flow.z);
}

/// The anisotropic model's targets: RT1.w marks it, the flow direction @p dir (unit) is
/// encoded tangent to the turned normal into RT0.w and RT2.w, its strength into RT3.w.
D4GBuffer d4AnisoTargets(D4Surface s, D4Interpolants i, float3 turned, float3 dir, float strength)
{
    float2 flow = d4EncodeTangentDirection(dir, turned);
    D4GBuffer o;
    o.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, flow.x);
    o.rt1 = float4(d4Spheremap(turned), d4EncodeEmission(s.emission), kD4AnisotropicId);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, flow.y);
    o.rt3 = float4(s.albedo, strength);
    return o;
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
    float3 turned = F.turn(normalize(d4TangentToView(s.normal, i)), i);
    float4 flow = G.flow(i);
    return d4AnisoTargets(s, i, turned, normalize(flow.xyz), flow.w);
}
