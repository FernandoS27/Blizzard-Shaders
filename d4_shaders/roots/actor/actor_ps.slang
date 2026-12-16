// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root 2, `actor_opaque`: the character template (heroes, items, monsters, NPCs
// and mounts). The template is the environment's but for its tail: a character
// graph builds its normal in view space, keeps only the vertex fade's dither as
// its coverage, and may clip its alpha inside the actor's clipping volume.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::actor
{
/// What a character graph hands the template.
public struct Surface
{
    public float3 albedo;
    public float roughness;
    public float metal;
    public float ao;
    /// View space, unnormalised.
    public float3 viewNormal;
    public float emission;
    /// The vertex fade's dither: false discards.
    public bool visible;
    /// What the alpha test compares.
    public float alpha;
};

public interface IGraph
{
    static Surface evaluate(Interpolants i);
}

/// The template's tests: the vertex fade's dither, then the pass's alpha test on what
/// the clip volume leaves of the alpha.
void applyTests<A : IAlphaTest, V : IClipVolume>(Surface s, Interpolants i)
{
    portableClip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
}

/// The template's four targets, the w lanes 0 but RT1's: @p shadingModel (the model's
/// id over 3).
D4GBuffer gBufferTargets<F : IFacing>(Surface s, Interpolants i, float shadingModel)
{
    D4GBuffer o;
    o.rt0 = gbuffer::encodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(s.viewNormal, i), gbuffer::encodeEmission(s.emission), shadingModel);
    o.rt2 = float4(s.roughness, gbuffer::encodeMetal(s.metal), s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}

/// The subsurface template: RT1.w marks a translucent pixel, and the w lanes carry its
/// translucency (gbuffer::packTranslucency) over RT0's @p rt0Bits.
[ForceInline]
D4GBuffer subsurface<G : IGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing, V : IClipVolume>(
    Interpolants i, float rt0Bits)
{
    Surface s = G.evaluate(i);
    applyTests<A, V>(s, i);
    bool translucent = T.on(i);
    D4GBuffer o = gBufferTargets<F>(s, i, float(translucent) * gbuffer::kShadingIdStep);
    if (translucent)
        gbuffer::packTranslucency(o, T.color(i), rt0Bits);
    return o;
}

/// A graph that also gives a specular level, 0..1.
public interface ISpecularGraph
{
    static Surface evaluate(Interpolants i, out float specular);
}

/// A cloth graph with a flow map: the surface, and the flow's direction (xy, -1..1)
/// and the anisotropy's strength (z).
public interface IAnisoGraph
{
    static Surface evaluate(Interpolants i);
    static float3 flow(Interpolants i);
}

/// An anisotropic cloth pixel: the flow @p dir made tangent to the turned normal @p normal,
/// its strength @p flowStrength.
D4GBuffer anisoGBuffer(Surface s, Interpolants i, float3 normal, float3 dir, float flowStrength)
{
    bool cloth = 1.0 - s.metal > 0.0;
    bool front = i.isFrontFace() || (appearance::flags() & appearance::kTwoSided) == 0u;
    float3 turned = front ? normal : -normal;
    // gbuffer::encodeTangentDirection, split as the game's: the normalise's rsqrt before the
    // branch, the encode in it.
    float3 tangent = dir - turned * dot(dir, turned);
    float r = rsqrt(dot(tangent, tangent));
    float2 aniso = float2(0.0, 0.0);
    float strength = 0.0;
    if (cloth)
    {
        float e = sqrt((r * 8.0) * tangent.z + 8.0);
        aniso = float2((tangent.x * r) / e + 0.5, (tangent.y * r) / e + 0.5);
        strength = flowStrength;
    }
    D4GBuffer o;
    o.rt0 = float4(gbuffer::encodeVelocity(i.viewPosition(), i.prevClip()).xyz, aniso.x);
    o.rt1 = float4(spheremap(turned), gbuffer::encodeEmission(s.emission), cloth ? gbuffer::kAnisotropicId : 0.0);
    o.rt2 = float4(s.roughness, gbuffer::encodeMetal(s.metal), s.ao, aniso.y);
    o.rt3 = float4(s.albedo, strength);
    return o;
}

/// What a hair graph hands the template: the surface (its alpha the dithered strands),
/// the strands' direction and their shading.
public struct Hair
{
    public Surface surface;
    /// The strands' direction in view space, unnormalised.
    public float3 strand;
    /// RT2.y: the scattering in the top three bits, the specular reflectance in the low five.
    public float shading;
    /// RT3.w: the highlight's shift.
    public float shift;
};

public interface IHairGraph
{
    static Hair evaluate(Interpolants i);
}

/// A graph that picks its own shading model, RT1.w's id (0 opaque, 1 translucent, 5 the
/// frozen swipe's), and gives the translucency colour models 1 and 5 pack.
public interface IModelGraph
{
    static Surface evaluate(Interpolants i, out gbuffer::ShadingModel model, out float3 translucency);
}
} // namespace diablo4::actor

/// Whether the actor's clipping volume (hair under a helm) cuts the alpha.
public interface IClipVolume
{
    static float apply(float alpha, Interpolants i);
}

public struct ClipVolumeOff : IClipVolume
{
    public static float apply(float alpha, Interpolants i) { return alpha; }
};

/// Inside the volume (CBActor 10..12) the alpha is 0.
public struct ClipVolumeOn : IClipVolume
{
    public static float apply(float alpha, Interpolants i)
    {
        float3 world = mul(scene::inverseView(), float4(i.viewPosition(), 1.0)).xyz;
        float4 a = actor::clipVolumeA(), b = actor::clipVolumeB();
        float3 d = world - a.xyz;
        bool inside = false;
        actor::ClipVolumeShape shape = actor::clipVolumeShape();
        if (shape == actor::ClipVolumeShape.Sphere)
        {
            inside = dot(d, d) < a.w * a.w;
        }
        else if (shape == actor::ClipVolumeShape.Capsule)
        {
            float3 axis = b.xyz - a.xyz;
            float length2 = dot(axis, axis);
            float along = dot(d, axis);
            if (along > 0.0 && along < length2)
            {
                float3 c = cross(d, axis);
                inside = dot(c, c) / length2 <= a.w * a.w;
            }
        }
        else if (shape == actor::ClipVolumeShape.Box)
        {
            // d rotated by the quaternion b, then compared with the half extents.
            float tx = (d.z * b.y - d.y * b.z) + d.x * b.w;
            float ty = (d.x * b.z - d.z * b.x) + d.y * b.w;
            float tz = (d.y * b.x - d.x * b.y) + d.z * b.w;
            float tw = (d.x * b.x + d.y * b.y) + d.z * b.z;
            float3 e = actor::clipVolumeExtents();
            inside = abs(((tz * b.y - ty * b.z) + tw * b.x) + tx * b.w) <= e.x &&
                     abs(((tx * b.z - tz * b.x) + tw * b.y) + ty * b.w) <= e.y &&
                     abs(((ty * b.x - tx * b.y) + tw * b.z) + tz * b.w) <= e.z;
        }
        return inside ? 0.0 : alpha;
    }
};

[shader("fragment")]
public D4GBuffer actor_ps_main<G : actor::IGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(Interpolants i)
{
    actor::Surface s = G.evaluate(i);
    actor::applyTests<A, V>(s, i);
    return actor::gBufferTargets<F>(s, i, 0.0);
}

/// Cloth without a flow map: a pixel not wholly metal marks the cloth shading model in
/// the G-buffer's w lanes, its anisotropy tangent flat.
[shader("fragment")]
public D4GBuffer actor_cloth_ps_main<G : actor::IGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(Interpolants i)
{
    actor::Surface s = G.evaluate(i);
    actor::applyTests<A, V>(s, i);
    bool cloth = 1.0 - s.metal > 0.0;
    float flatTangent = cloth ? 0.5 : 0.0;
    D4GBuffer o = actor::gBufferTargets<F>(s, i, cloth ? gbuffer::kAnisotropicId : 0.0);
    o.rt0.w = flatTangent;
    o.rt2.w = flatTangent;
    return o;
}

/// Cloth on every pixel, metal or not (the treasure goblins).
[shader("fragment")]
public D4GBuffer actor_cloth_all_ps_main<G : actor::IGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(Interpolants i)
{
    actor::Surface s = G.evaluate(i);
    actor::applyTests<A, V>(s, i);
    D4GBuffer o = actor::gBufferTargets<F>(s, i, gbuffer::kAnisotropicId);
    o.rt0.w = 0.5;
    o.rt2.w = 0.5;
    return o;
}

/// A subsurface graph's translucency: its colour (rgb, scaled) and where it is on.
public interface IActorTranslucency
{
    static float3 color(Interpolants i);
    static bool on(Interpolants i) { return true; }
}

/// The subsurface root, 12/255 under RT0.w's packed x.
[shader("fragment")]
public D4GBuffer actor_subsurface_ps_main<G : actor::IGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing,
                                         V : IClipVolume>(Interpolants i)
{
    return actor::subsurface<G, T, A, F, V>(i, gbuffer::kTranslucentRt0Bits);
}

/// The subsurface root with 6/255 under RT0.w's packed x (the jelly treasure goblins').
[shader("fragment")]
public D4GBuffer actor_subsurface_flag6_ps_main<G : actor::IGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing,
                                               V : IClipVolume>(Interpolants i)
{
    return actor::subsurface<G, T, A, F, V>(i, 0.0235294122);
}

/// The subsurface root, the specular level in RT2.y's five low bits where the metal's
/// flag would be.
[shader("fragment")]
public D4GBuffer actor_subsurface_spec_ps_main<G : actor::ISpecularGraph, T : IActorTranslucency, A : IAlphaTest,
                                              F : IFacing, V : IClipVolume>(Interpolants i)
{
    float specular;
    actor::Surface s = G.evaluate(i, specular);
    actor::applyTests<A, V>(s, i);
    bool translucent = T.on(i);
    D4GBuffer o = actor::gBufferTargets<F>(s, i, float(translucent) * gbuffer::kShadingIdStep);
    o.rt2.y = gbuffer::encodeMetalOver(s.metal, specular);
    if (translucent)
        gbuffer::packTranslucency(o, T.color(i), gbuffer::kTranslucentRt0Bits);
    return o;
}

/// Cloth with a flow map (two-sided draws only): RT0.w and RT2.w carry the anisotropy
/// direction, the flow bent along the first UV's screen-space bitangent and made
/// tangent to the turned normal, spheremap-encoded; RT3.w its strength.
[shader("fragment")]
public D4GBuffer actor_aniso_ps_main<G : actor::IAnisoGraph, A : IAlphaTest, V : IClipVolume>(Interpolants i)
{
    actor::Surface s = G.evaluate(i);
    actor::applyTests<A, V>(s, i);
    float3 n = normalize(s.viewNormal);
    float3 viewPos = i.viewPosition();
    float2 uv = i.texcoord8().xy;
    // The cotangent frame of the first UV set, from the screen derivatives.
    float3 dpdx = ddxCoarse(viewPos), dpdy = ddyCoarse(viewPos);
    float2 duvdx = ddxCoarse(uv), duvdy = ddyCoarse(uv);
    float3 dpdyPerp = cross(dpdy, n), dpdxPerp = cross(n, dpdx);
    float3 tangent = dpdxPerp * duvdy.x + dpdyPerp * duvdx.x;
    float3 bitangent = dpdxPerp * duvdy.y + dpdyPerp * duvdx.y;
    float invMax = 1.0 / (sqrt(max(dot(tangent, tangent), dot(bitangent, bitangent))) + 0.00100000005);
    float3 flow = G.flow(i);
    return actor::anisoGBuffer(s, i, n, normalize((bitangent * flow.y) * invMax + flow.x * i.viewTangent().xyz), flow.z);
}

/// The flow along the vertex tangent and bitangent instead.
[shader("fragment")]
public D4GBuffer actor_aniso_tbn_ps_main<G : actor::IAnisoGraph, A : IAlphaTest, V : IClipVolume>(Interpolants i)
{
    actor::Surface s = G.evaluate(i);
    actor::applyTests<A, V>(s, i);
    float3 flow = G.flow(i);
    float4 tangent = i.viewTangent();
    float3 dir = normalize(flow.x * tangent.xyz + (cross(i.viewNormal(), tangent.xyz) * tangent.w) * flow.y);
    return actor::anisoGBuffer(s, i, normalize(s.viewNormal), dir, flow.z);
}

/// Hair: RT1.w marks it, back faces always turn; the strand made tangent to the turned
/// normal, spheremap-encoded, in RT0.w and RT2.w; its shading in RT2.y, its shift in RT3.w.
[shader("fragment")]
public D4GBuffer actor_hair_ps_main<G : actor::IHairGraph, A : IAlphaTest>(Interpolants i)
{
    actor::Hair h = G.evaluate(i);
    actor::Surface s = h.surface;
    actor::applyTests<A, ClipVolumeOff>(s, i);
    float3 n = normalize(s.viewNormal);
    float3 turned = i.isFrontFace() ? n : -n;
    float2 strand = gbuffer::encodeTangentDirection(normalize(h.strand), turned);
    D4GBuffer o;
    o.rt0 = float4(gbuffer::encodeVelocity(i.viewPosition(), i.prevClip()).xyz, strand.x);
    o.rt1 = float4(spheremap(turned), gbuffer::encodeEmission(s.emission), 1.0);
    o.rt2 = float4(s.roughness, h.shading, s.ao, strand.y);
    o.rt3 = float4(s.albedo, h.shift);
    return o;
}

/// The subsurface root on the graph's shading model: RT1.w a third of an id below
/// Profiled, else 0; ProfiledFull's RT2.w kept above 1/255.
[shader("fragment")]
public D4GBuffer actor_model_ps_main<G : actor::IModelGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(
    Interpolants i)
{
    gbuffer::ShadingModel model;
    float3 translucency;
    actor::Surface s = G.evaluate(i, model, translucency);
    actor::applyTests<A, V>(s, i);
    D4GBuffer o = actor::gBufferTargets<F>(s, i, uint(model) < uint(gbuffer::ShadingModel.Profiled) ? float(uint(model)) * gbuffer::kShadingIdStep : 0.0);
    if (model == gbuffer::ShadingModel.Skin || model == gbuffer::ShadingModel.ProfiledFull)
    {
        // gbuffer::packTranslucency's lanes, RT2.w kept lit but for Skin, RT3.w after it as
        // the game's compiler placed it.
        float3 encoded = gammaEncode(translucency);
        o.rt0.w = gbuffer::byteTop4(encoded.x) + gbuffer::kTranslucentRt0Bits;
        o.rt2.w = model == gbuffer::ShadingModel.Skin ? encoded.y : max(kByteStep, encoded.y);
        o.rt3.w = gbuffer::byteTop4(encoded.z) + gbuffer::kTranslucentRt3Bits;
    }
    return o;
}
