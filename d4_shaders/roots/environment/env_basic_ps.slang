// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `env_basic` (pixel): the environment's G-buffer programs that share the
// basic template, `scene_def_gbuff_*` and `prop_def_gbuff_*` but the layered
// ones. A slot picks its shader's graph, the pass's alpha test and how back
// faces turn.

implementing d4_shaders;
using namespace diablo4;

[shader("fragment")]
public D4GBuffer env_basic_ps_main<G : IGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    return gbuffer::writeGBuffer<A, F>(G.evaluate(i), i);
}

/// The same template for a graph whose normal is built in view space (water).
[shader("fragment")]
public D4GBuffer env_view_ps_main<G : IViewGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    Surface s = G.evaluate(i);
    return gbuffer::writeGBufferPacked<A, F>(s, s.normal, s.metal, i);
}

namespace diablo4
{
/// A view-space graph that also passes light through: the targets' w carry it.
public interface IViewTranslucentGraph : IViewGraph
{
    /// RT0..RT3's w, from the surface the graph returned.
    static float4 translucency(Surface s, Interpolants i);
}

/// An anisotropic graph: the surface, and the flow's direction (xy, -1..1, along the
/// vertex tangent frame) and the anisotropy's strength (z).
public interface IAnisoGraph
{
    static Surface evaluate(Interpolants i);
    static float3 flow(Interpolants i);
}

/// The anisotropic model's targets: RT1.w marks it, the flow direction @p dir (unit) is
/// encoded tangent to the turned normal into RT0.w and RT2.w, its strength into RT3.w.
D4GBuffer anisoTargets(Surface s, Interpolants i, float3 turned, float3 dir, float strength)
{
    float2 flow = gbuffer::encodeTangentDirection(dir, turned);
    D4GBuffer o;
    o.rt0 = float4(gbuffer::encodeVelocity(i.viewPosition(), i.prevClip()).xyz, flow.x);
    o.rt1 = float4(spheremap(turned), gbuffer::encodeEmission(s.emission), gbuffer::kAnisotropicId);
    o.rt2 = float4(s.roughness, gbuffer::encodeMetal(s.metal), s.ao, flow.y);
    o.rt3 = float4(s.albedo, strength);
    return o;
}

/// An anisotropic graph whose flow is a view-space direction of its own.
public interface IAnisoViewGraph
{
    static Surface evaluate(Interpolants i);
    /// xyz the flow, unnormalised; w the anisotropy's strength.
    static float4 flow(Interpolants i);
}
} // namespace diablo4

[shader("fragment")]
public D4GBuffer env_view_translucent_ps_main<G : IViewTranslucentGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    Surface s = G.evaluate(i);
    D4GBuffer o = gbuffer::writeGBufferPacked<A, F>(s, s.normal, s.metal, i);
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
    static float3 turn(float3 normal, Interpolants i);
}

/// Turned when the draw is two-sided (CBAppearance's flag).
public struct HairFacingTwoSided : IHairFacing
{
    public static float3 turn(float3 normal, Interpolants i)
    {
        return i.isFrontFace() || (appearance::flags() & appearance::kTwoSided) == 0u ? normal : -normal;
    }
};

public struct HairFacingNone : IHairFacing
{
    public static float3 turn(float3 normal, Interpolants i) { return normal; }
};

/// Turned on every back face (the face read without CBAppearance's flag).
public struct HairFacingAlways : IHairFacing
{
    public static float3 turn(float3 normal, Interpolants i) { return i.isFrontFace() ? normal : -normal; }
};

/// The cinematics' hair: the actors' hair template (actor_hair_ps_main) with the
/// environment's facing.
[shader("fragment")]
public D4GBuffer env_hair_ps_main<G : actor::IHairGraph, A : IAlphaTest, F : IHairFacing>(Interpolants i)
{
    actor::Hair h = G.evaluate(i);
    actor::Surface s = h.surface;
    A.apply(s.alpha);
    float3 turned = F.turn(normalize(s.viewNormal), i);
    float2 strand = gbuffer::encodeTangentDirection(normalize(h.strand), turned);
    D4GBuffer o;
    o.rt0 = float4(gbuffer::encodeVelocity(i.viewPosition(), i.prevClip()).xyz, strand.x);
    o.rt1 = float4(spheremap(turned), gbuffer::encodeEmission(s.emission), 1.0);
    o.rt2 = float4(s.roughness, h.shading, s.ao, strand.y);
    o.rt3 = float4(s.albedo, h.shift);
    return o;
}

/// The anisotropic model: RT0.w and RT2.w carry the flow made tangent to the
/// (turned) normal, spheremap-encoded; RT3.w its strength.
[shader("fragment")]
public D4GBuffer env_aniso_ps_main<G : IAnisoGraph, A : IAlphaTest, F : IHairFacing>(Interpolants i)
{
    Surface s = G.evaluate(i);
    portableClip(s.coverage > 0.5 ? 1.0 : -1.0);
    A.apply(s.alpha);
    float3x3 frame = i.tangentFrame();
    float3 turned = F.turn(normalize(mul(s.normal, frame)), i);
    float3 flow = G.flow(i);
    return anisoTargets(s, i, turned, normalize(flow.x * frame[0] + frame[1] * flow.y), flow.z);
}

/// env_aniso_ps_main for a flow the graph builds in view space.
[shader("fragment")]
public D4GBuffer env_aniso_view_ps_main<G : IAnisoViewGraph, A : IAlphaTest, F : IHairFacing>(Interpolants i)
{
    Surface s = G.evaluate(i);
    portableClip(s.coverage > 0.5 ? 1.0 : -1.0);
    A.apply(s.alpha);
    float3 turned = F.turn(normalize(tangentToView(s.normal, i)), i);
    float4 flow = G.flow(i);
    return anisoTargets(s, i, turned, normalize(flow.xyz), flow.w);
}
