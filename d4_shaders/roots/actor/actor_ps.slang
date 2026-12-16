// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root 2, `actor_opaque`: the character template (heroes, items, monsters, NPCs
// and mounts). The template is the environment's but for its tail: a character
// graph builds its normal in view space, keeps only the vertex fade's dither as
// its coverage, and may clip its alpha inside the actor's clipping volume.

implementing d4_shaders;

/// What a character graph hands the template.
public struct D4ActorSurface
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

public interface ID4ActorGraph
{
    static D4ActorSurface evaluate(D4Interpolants i);
}

/// Whether the actor's clipping volume (hair under a helm) cuts the alpha.
public interface IClipVolume
{
    static float apply(float alpha, D4Interpolants i);
}

public struct ClipVolumeOff : IClipVolume
{
    public static float apply(float alpha, D4Interpolants i) { return alpha; }
};

/// Inside the volume (CBActor 10..12) the alpha is 0.
public struct ClipVolumeOn : IClipVolume
{
    public static float apply(float alpha, D4Interpolants i)
    {
        float3 world = mul(d4InverseView(), float4(i.viewPosition(), 1.0)).xyz;
        float4 a = d4ClipVolumeA(), b = d4ClipVolumeB();
        float3 d = world - a.xyz;
        bool inside = false;
        int kind = d4ClipVolumeKind();
        if (kind == 1)
        {
            inside = dot(d, d) < a.w * a.w;
        }
        else if (kind == 2)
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
        else if (kind == 3)
        {
            // d rotated by the quaternion b, then compared with the half extents.
            float tx = (d.z * b.y - d.y * b.z) + d.x * b.w;
            float ty = (d.x * b.z - d.z * b.x) + d.y * b.w;
            float tz = (d.y * b.x - d.x * b.y) + d.z * b.w;
            float tw = (d.x * b.x + d.y * b.y) + d.z * b.z;
            float3 e = d4ClipVolumeExtents();
            inside = abs(((tz * b.y - ty * b.z) + tw * b.x) + tx * b.w) <= e.x &&
                     abs(((tx * b.z - tz * b.x) + tw * b.y) + ty * b.w) <= e.y &&
                     abs(((ty * b.x - tx * b.y) + tw * b.z) + tz * b.w) <= e.z;
        }
        return inside ? 0.0 : alpha;
    }
};

/// The template's tests: the vertex fade's dither, then the pass's alpha test on what
/// the clip volume leaves of the alpha.
void d4ActorTests<A : IAlphaTest, V : IClipVolume>(D4ActorSurface s, D4Interpolants i)
{
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
}

/// The template's four targets, the w lanes 0 but RT1's: @p shadingModel (the model's
/// id over 3).
D4GBuffer d4ActorTargets<F : IFacing>(D4ActorSurface s, D4Interpolants i, float shadingModel)
{
    D4GBuffer o;
    o.rt0 = d4EncodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), shadingModel);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}

[shader("fragment")]
public D4GBuffer actor_ps_main<G : ID4ActorGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4ActorTests<A, V>(s, i);
    return d4ActorTargets<F>(s, i, 0.0);
}

/// Cloth without a flow map: a pixel not wholly metal marks the cloth shading model in
/// the G-buffer's w lanes, its anisotropy tangent flat.
[shader("fragment")]
public D4GBuffer actor_cloth_ps_main<G : ID4ActorGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4ActorTests<A, V>(s, i);
    bool cloth = 1.0 - s.metal > 0.0;
    float flatTangent = cloth ? 0.5 : 0.0;
    D4GBuffer o = d4ActorTargets<F>(s, i, cloth ? kD4AnisotropicId : 0.0);
    o.rt0.w = flatTangent;
    o.rt2.w = flatTangent;
    return o;
}

/// Cloth on every pixel, metal or not (the treasure goblins).
[shader("fragment")]
public D4GBuffer actor_cloth_all_ps_main<G : ID4ActorGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4ActorTests<A, V>(s, i);
    D4GBuffer o = d4ActorTargets<F>(s, i, kD4AnisotropicId);
    o.rt0.w = 0.5;
    o.rt2.w = 0.5;
    return o;
}

/// A subsurface graph's translucency: its colour (rgb, scaled) and where it is on.
public interface IActorTranslucency
{
    static float3 color(D4Interpolants i);
    static bool on(D4Interpolants i) { return true; }
}

/// The subsurface template: RT1.w marks a translucent pixel, and the w lanes carry its
/// translucency (d4PackTranslucency) over RT0's @p rt0Bits.
[ForceInline]
D4GBuffer d4ActorSubsurface<G : ID4ActorGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing, V : IClipVolume>(
    D4Interpolants i, float rt0Bits)
{
    D4ActorSurface s = G.evaluate(i);
    d4ActorTests<A, V>(s, i);
    bool translucent = T.on(i);
    D4GBuffer o = d4ActorTargets<F>(s, i, float(translucent) * kD4ShadingIdStep);
    if (translucent)
        d4PackTranslucency(o, T.color(i), rt0Bits);
    return o;
}

/// The subsurface root, 12/255 under RT0.w's packed x.
[shader("fragment")]
public D4GBuffer actor_subsurface_ps_main<G : ID4ActorGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing,
                                         V : IClipVolume>(D4Interpolants i)
{
    return d4ActorSubsurface<G, T, A, F, V>(i, kD4TranslucentRt0Bits);
}

/// The subsurface root with 6/255 under RT0.w's packed x (the jelly treasure goblins').
[shader("fragment")]
public D4GBuffer actor_subsurface_flag6_ps_main<G : ID4ActorGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing,
                                               V : IClipVolume>(D4Interpolants i)
{
    return d4ActorSubsurface<G, T, A, F, V>(i, 0.0235294122);
}

/// A graph that also gives a specular level, 0..1.
public interface ID4ActorSpecularGraph
{
    static D4ActorSurface evaluate(D4Interpolants i, out float specular);
}

/// The subsurface root, the specular level in RT2.y's five low bits where the metal's
/// flag would be.
[shader("fragment")]
public D4GBuffer actor_subsurface_spec_ps_main<G : ID4ActorSpecularGraph, T : IActorTranslucency, A : IAlphaTest,
                                              F : IFacing, V : IClipVolume>(D4Interpolants i)
{
    float specular;
    D4ActorSurface s = G.evaluate(i, specular);
    d4ActorTests<A, V>(s, i);
    bool translucent = T.on(i);
    D4GBuffer o = d4ActorTargets<F>(s, i, float(translucent) * kD4ShadingIdStep);
    o.rt2.y = d4EncodeMetalOver(s.metal, specular);
    if (translucent)
        d4PackTranslucency(o, T.color(i), kD4TranslucentRt0Bits);
    return o;
}

/// A cloth graph with a flow map: the surface, and the flow's direction (xy, -1..1)
/// and the anisotropy's strength (z).
public interface ID4ActorAnisoGraph
{
    static D4ActorSurface evaluate(D4Interpolants i);
    static float3 flow(D4Interpolants i);
}

/// Cloth with a flow map (two-sided draws only): RT0.w and RT2.w carry the anisotropy
/// direction, the flow bent along the first UV's screen-space bitangent and made
/// tangent to the turned normal, spheremap-encoded; RT3.w its strength.
[shader("fragment")]
public D4GBuffer actor_aniso_ps_main<G : ID4ActorAnisoGraph, A : IAlphaTest, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4ActorTests<A, V>(s, i);
    float3 n = normalize(s.viewNormal);
    float3 p = i.viewPosition();
    float2 uv = i.texcoord8().xy;
    // The cotangent frame of the first UV set, from the screen derivatives.
    float3 dpdx = d4DdxCoarse(p), dpdy = d4DdyCoarse(p);
    float2 duvdx = d4DdxCoarse(uv), duvdy = d4DdyCoarse(uv);
    float3 dpdyPerp = cross(dpdy, n), dpdxPerp = cross(n, dpdx);
    float3 tangent = dpdxPerp * duvdy.x + dpdyPerp * duvdx.x;
    float3 bitangent = dpdxPerp * duvdy.y + dpdyPerp * duvdx.y;
    float invMax = 1.0 / (sqrt(max(dot(tangent, tangent), dot(bitangent, bitangent))) + 0.00100000005);
    float3 flow = G.flow(i);
    return d4AnisoGBuffer(s, i, n, normalize((bitangent * flow.y) * invMax + flow.x * i.viewTangent().xyz), flow.z);
}

/// The flow along the vertex tangent and bitangent instead.
[shader("fragment")]
public D4GBuffer actor_aniso_tbn_ps_main<G : ID4ActorAnisoGraph, A : IAlphaTest, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4ActorTests<A, V>(s, i);
    float3 flow = G.flow(i);
    float4 t = i.viewTangent();
    float3 dir = normalize(flow.x * t.xyz + (cross(i.viewNormal(), t.xyz) * t.w) * flow.y);
    return d4AnisoGBuffer(s, i, normalize(s.viewNormal), dir, flow.z);
}

/// An anisotropic cloth pixel: the flow @p dir made tangent to the turned normal @p normal,
/// its strength @p flowStrength.
D4GBuffer d4AnisoGBuffer(D4ActorSurface s, D4Interpolants i, float3 normal, float3 dir, float flowStrength)
{
    bool cloth = 1.0 - s.metal > 0.0;
    bool front = i.isFrontFace() || (d4AppearanceFlags() & 2u) == 0u;
    float3 turned = front ? normal : -normal;
    // d4EncodeTangentDirection, split as the game's: the normalise's rsqrt before the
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
    o.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, aniso.x);
    o.rt1 = float4(d4Spheremap(turned), d4EncodeEmission(s.emission), cloth ? kD4AnisotropicId : 0.0);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, aniso.y);
    o.rt3 = float4(s.albedo, strength);
    return o;
}

/// What a hair graph hands the template: the surface (its alpha the dithered strands),
/// the strands' direction and their shading.
public struct D4ActorHair
{
    public D4ActorSurface surface;
    /// The strands' direction in view space, unnormalised.
    public float3 strand;
    /// RT2.y: the scattering in the top three bits, the specular reflectance in the low five.
    public float shading;
    /// RT3.w: the highlight's shift.
    public float shift;
};

public interface ID4ActorHairGraph
{
    static D4ActorHair evaluate(D4Interpolants i);
}

/// Hair: RT1.w marks it, back faces always turn; the strand made tangent to the turned
/// normal, spheremap-encoded, in RT0.w and RT2.w; its shading in RT2.y, its shift in RT3.w.
[shader("fragment")]
public D4GBuffer actor_hair_ps_main<G : ID4ActorHairGraph, A : IAlphaTest>(D4Interpolants i)
{
    D4ActorHair h = G.evaluate(i);
    D4ActorSurface s = h.surface;
    d4ActorTests<A, ClipVolumeOff>(s, i);
    float3 n = normalize(s.viewNormal);
    float3 turned = i.isFrontFace() ? n : -n;
    float2 strand = d4EncodeTangentDirection(normalize(h.strand), turned);
    D4GBuffer o;
    o.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, strand.x);
    o.rt1 = float4(d4Spheremap(turned), d4EncodeEmission(s.emission), 1.0);
    o.rt2 = float4(s.roughness, h.shading, s.ao, strand.y);
    o.rt3 = float4(s.albedo, h.shift);
    return o;
}

/// A graph that picks its own shading model, RT1.w's id (0 opaque, 1 translucent, 5 the
/// frozen swipe's), and gives the translucency colour models 1 and 5 pack.
public interface ID4ActorModelGraph
{
    static D4ActorSurface evaluate(D4Interpolants i, out uint model, out float3 translucency);
}

/// The subsurface root on the graph's shading model: RT1.w a third of an id below 4,
/// else 0; model 5's RT2.w kept above 1/255.
[shader("fragment")]
public D4GBuffer actor_model_ps_main<G : ID4ActorModelGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(
    D4Interpolants i)
{
    uint model;
    float3 translucency;
    D4ActorSurface s = G.evaluate(i, model, translucency);
    d4ActorTests<A, V>(s, i);
    D4GBuffer o = d4ActorTargets<F>(s, i, model < 4u ? float(model) * kD4ShadingIdStep : 0.0);
    if (model == 1u || model == 5u)
    {
        // d4PackTranslucency's lanes, RT2.w kept lit but for model 1, RT3.w after it as
        // the game's compiler placed it.
        float3 encoded = d4GammaEncode(translucency);
        o.rt0.w = d4ByteTop4(encoded.x) + kD4TranslucentRt0Bits;
        o.rt2.w = model == 1u ? encoded.y : max(kD4ByteStep, encoded.y);
        o.rt3.w = d4ByteTop4(encoded.z) + kD4TranslucentRt3Bits;
    }
    return o;
}
