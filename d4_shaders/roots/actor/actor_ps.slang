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

[shader("fragment")]
public D4GBuffer actor_ps_main<G : ID4ActorGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    D4GBuffer o;
    o.rt0 = d4EncodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), 0.0);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}

/// Cloth without a flow map: a pixel not wholly metal marks the cloth shading model in
/// the G-buffer's w lanes, its anisotropy tangent flat.
[shader("fragment")]
public D4GBuffer actor_cloth_ps_main<G : ID4ActorGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    bool cloth = 1.0 - s.metal > 0.0;
    float tangent = cloth ? 0.5 : 0.0;
    D4GBuffer o;
    o.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, tangent);
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), cloth ? 0.666666687 : 0.0);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, tangent);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}

/// Cloth on every pixel, metal or not (the treasure goblins).
[shader("fragment")]
public D4GBuffer actor_cloth_all_ps_main<G : ID4ActorGraph, A : IAlphaTest, F : IFacing, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    D4GBuffer o;
    o.rt0 = float4(d4EncodeVelocity(i.viewPosition(), i.prevClip()).xyz, 0.5);
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), 0.666666687);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, 0.5);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}

/// A subsurface graph's translucency: its colour (rgb, scaled) and where it is on.
public interface IActorTranslucency
{
    static float3 color(D4Interpolants i);
    static bool on(D4Interpolants i);
}

/// The translucency in the w lanes, as SpeedTree packs it: x and z in 4 bits over
/// flags, y whole, all gamma-encoded; RT1.w marks a translucent pixel.
[shader("fragment")]
public D4GBuffer actor_subsurface_ps_main<G : ID4ActorGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing,
                                         V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    bool translucent = T.on(i);
    D4GBuffer o;
    o.rt0 = d4EncodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), float(translucent) * 0.333333343);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    if (translucent)
    {
        float3 g = pow(T.color(i), 0.454545438);
        o.rt0.w = round(g.x * 15.0) * 0.0627451017 + 0.0470588244;
        o.rt2.w = g.y;
        o.rt3.w = round(g.z * 15.0) * 0.0627451017 + 0.0156862754;
    }
    return o;
}

/// The subsurface root with 6/255 rather than 12/255 under RT0.w's packed x (the jelly
/// treasure goblins').
[shader("fragment")]
public D4GBuffer actor_subsurface_flag6_ps_main<G : ID4ActorGraph, T : IActorTranslucency, A : IAlphaTest, F : IFacing,
                                               V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    bool translucent = T.on(i);
    D4GBuffer o;
    o.rt0 = d4EncodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), float(translucent) * 0.333333343);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    if (translucent)
    {
        float3 g = pow(T.color(i), 0.454545438);
        o.rt0.w = round(g.x * 15.0) * 0.0627451017 + 0.0235294122;
        o.rt2.w = g.y;
        o.rt3.w = round(g.z * 15.0) * 0.0627451017 + 0.0156862754;
    }
    return o;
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
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    bool translucent = T.on(i);
    D4GBuffer o;
    o.rt0 = d4EncodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), float(translucent) * 0.333333343);
    o.rt2 = float4(s.roughness, round(s.metal * 7.0) * 0.125490203 + round(specular * 31.0) * 0.00392156886, s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    if (translucent)
    {
        float3 g = pow(T.color(i), 0.454545438);
        o.rt0.w = round(g.x * 15.0) * 0.0627451017 + 0.0470588244;
        o.rt2.w = g.y;
        o.rt3.w = round(g.z * 15.0) * 0.0627451017 + 0.0156862754;
    }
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
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    float3 n = normalize(s.viewNormal);
    float3 p = i.viewPosition();
    float2 uv = i.texcoord8().xy;
    float3 dp1 = d4DdxCoarse(p), dp2 = d4DdyCoarse(p);
    float2 duv1 = d4DdxCoarse(uv), duv2 = d4DdyCoarse(uv);
    float3 dp2perp = cross(dp2, n), dp1perp = cross(n, dp1);
    float3 t = dp1perp * duv2.x + dp2perp * duv1.x;
    float3 b = dp1perp * duv2.y + dp2perp * duv1.y;
    float invMax = 1.0 / (sqrt(max(dot(t, t), dot(b, b))) + 0.00100000005);
    float3 f = G.flow(i);
    return d4AnisoGBuffer(s, i, n, normalize((b * f.y) * invMax + f.x * i.viewTangent().xyz), f.z);
}

/// The flow along the vertex tangent and bitangent instead.
[shader("fragment")]
public D4GBuffer actor_aniso_tbn_ps_main<G : ID4ActorAnisoGraph, A : IAlphaTest, V : IClipVolume>(D4Interpolants i)
{
    D4ActorSurface s = G.evaluate(i);
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    float3 f = G.flow(i);
    float4 t = i.viewTangent();
    float3 dir = normalize(f.x * t.xyz + (cross(i.viewNormal(), t.xyz) * t.w) * f.y);
    return d4AnisoGBuffer(s, i, normalize(s.viewNormal), dir, f.z);
}

/// An anisotropic cloth pixel: the flow @p dir made tangent to the turned normal @p n,
/// its strength @p flowStrength.
D4GBuffer d4AnisoGBuffer(D4ActorSurface s, D4Interpolants i, float3 n, float3 dir, float flowStrength)
{
    bool cloth = 1.0 - s.metal > 0.0;
    float3 p = i.viewPosition();
    bool front = i.isFrontFace() || (d4AppearanceFlags() & 2u) == 0u;
    float3 nf = front ? n : -n;
    float3 o = dir - nf * dot(dir, nf);
    float r = rsqrt(dot(o, o));
    float2 aniso = float2(0.0, 0.0);
    float strength = 0.0;
    if (cloth)
    {
        float e = sqrt((r * 8.0) * o.z + 8.0);
        aniso = float2((o.x * r) / e + 0.5, (o.y * r) / e + 0.5);
        strength = flowStrength;
    }
    D4GBuffer o4;
    o4.rt0 = float4(d4EncodeVelocity(p, i.prevClip()).xyz, aniso.x);
    o4.rt1 = float4(d4Spheremap(nf), d4EncodeEmission(s.emission), cloth ? 0.666666687 : 0.0);
    o4.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, aniso.y);
    o4.rt3 = float4(s.albedo, strength);
    return o4;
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
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(s.alpha);
    float3 n = normalize(s.viewNormal);
    float3 nf = i.isFrontFace() ? n : -n;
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
    d4Clip(s.visible ? 1.0 : -1.0);
    A.apply(V.apply(s.alpha, i));
    D4GBuffer o;
    o.rt0 = d4EncodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(s.viewNormal, i), d4EncodeEmission(s.emission), model < 4u ? float(model) * 0.333333343 : 0.0);
    o.rt2 = float4(s.roughness, d4EncodeMetal(s.metal), s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    if (model == 1u || model == 5u)
    {
        float3 g = pow(translucency, 0.454545438);
        o.rt0.w = round(g.x * 15.0) * 0.0627451017 + 0.0470588244;
        o.rt2.w = model == 1u ? g.y : max(0.00392156886, g.y);
        o.rt3.w = round(g.z * 15.0) * 0.0627451017 + 0.0156862754;
    }
    return o;
}
