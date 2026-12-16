// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The engine template's G-buffer encodes.

implementing d4_shaders;

/// One step of an 8-bit channel, 1/255.
public static const float kD4ByteStep = 0.00392156886;

/// RT1.w: the shading model's id (frame_gbuffer's kD4Shading*) in thirds, and the
/// anisotropic model's (2/3).
public static const float kD4ShadingIdStep = 0.333333343;
public static const float kD4AnisotropicId = 0.666666687;

/// RT2.y's low five bits for the standard surface, under its metalness: 16/255.
public static const float kD4StandardSurfaceBits = 0.0627451017;

/// The low bits under a translucency's top nibble: RT0.w's (12/255) and RT3.w's (4/255).
public static const float kD4TranslucentRt0Bits = 0.0470588244;
public static const float kD4TranslucentRt3Bits = 0.0156862754;

/// A 0..1 value in a byte's top three bits (8 steps of 32/255), its top four bits
/// (16 steps of 16/255) or its low five bits (32 steps of 1/255).
public float d4ByteTop3(float value) { return round(value * 7.0) * 0.125490203; }
public float d4ByteTop4(float value) { return round(value * 15.0) * 0.0627451017; }
public float d4ByteLow5(float value) { return round(value * 31.0) * kD4ByteStep; }

/// RT2.y: @p metal in the top three bits over @p lowBits (0..1) in the low five.
public float d4EncodeMetalOver(float metal, float lowBits) { return d4ByteTop3(metal) + d4ByteLow5(lowBits); }

/// RT0: the screen velocity since last frame, jitter removed, in UV units
/// (y down). Each axis is scaled into 0..1 by a power of two, 2^-15..1, and
/// the two exponents share z.
public float4 d4EncodeVelocity(float3 viewPosition, float3 prevClip)
{
    float4 clipPos = mul(d4Projection(), float4(viewPosition, 1.0));
    float2 ndc = clipPos.xy / clipPos.w;
    float2 prevNdc = prevClip.xy / prevClip.z;
    float4 jitter = d4Jitter();
    float2 delta = ndc - jitter.xy - prevNdc + jitter.zw;
    float2 e = min(max(ceil(log2(abs(delta * float2(0.5, -0.5)))), -15.0), 0.0);
    float2 enc = delta * float2(0.25, -0.25) * (1.0 / exp2(e)) + 0.5;
    return float4(enc, ((e.x + 15.0) * 16.0 + (e.y + 15.0)) * kD4ByteStep, 0.0);
}

/// RT1.z: log2 of the emission, clamped to -8..7, in 0..1 (fifteenths).
public float d4EncodeEmission(float emission) { return (min(max(log2(emission), -8.0), 7.0) + 8.0) * 0.0666666701; }

/// RT2.y: metalness in the top three bits over the standard surface's.
public float d4EncodeMetal(float metal) { return d4ByteTop3(metal) + kD4StandardSurfaceBits; }

/// A strand's or a flow's @p direction made tangent to the (turned) @p normal,
/// spheremap-encoded for two w lanes: the normalise folded into the encode.
public float2 d4EncodeTangentDirection(float3 direction, float3 normal)
{
    float3 tangent = direction - normal * dot(direction, normal);
    float invLen = rsqrt(dot(tangent, tangent));
    float scale = sqrt((invLen * 8.0) * tangent.z + 8.0);
    return float2((tangent.x * invLen) / scale + 0.5, (tangent.y * invLen) / scale + 0.5);
}

/// The light through a translucent surface as the w lanes carry it (SpeedTree's
/// packing): gamma-encoded, x in RT0.w's top nibble over @p rt0Bits, y whole in
/// RT2.w (z here), z in RT3.w's top nibble over 4/255. RT1.w (y here) is the
/// caller's.
public float4 d4TranslucencyLanes(float3 light, float rt0Bits)
{
    float3 encoded = d4GammaEncode(light);
    return float4(d4ByteTop4(encoded.x) + rt0Bits, 0.0, encoded.y, d4ByteTop4(encoded.z) + kD4TranslucentRt3Bits);
}
public float4 d4TranslucencyLanes(float3 light) { return d4TranslucencyLanes(light, kD4TranslucentRt0Bits); }

/// d4TranslucencyLanes with RT2.w kept at least one step, so a lit pixel never
/// reads as unlit.
public float4 d4TranslucencyLanesLit(float3 light)
{
    float4 lanes = d4TranslucencyLanes(light);
    return float4(lanes.x, 0.0, max(kD4ByteStep, lanes.z), lanes.w);
}

/// d4TranslucencyLanes written into @p o's RT0.w, RT2.w and RT3.w.
public void d4PackTranslucency(inout D4GBuffer o, float3 light, float rt0Bits)
{
    float4 lanes = d4TranslucencyLanes(light, rt0Bits);
    o.rt0.w = lanes.x;
    o.rt2.w = lanes.z;
    o.rt3.w = lanes.w;
}

/// The template's tail: the graph's normal into view space, the coverage and
/// alpha tests, and the four targets.
public D4GBuffer d4WriteGBuffer<A : IAlphaTest, F : IFacing>(D4Surface s, D4Interpolants i)
{
    return d4WriteGBufferPacked<A, F>(s, d4TangentToView(s.normal, i), d4EncodeMetal(s.metal), i);
}

/// The tail for a normal already in view space and RT2.y already packed: the
/// byte holds metalness in its top three bits and flags below (16 is the
/// standard surface's; water writes 5).
public D4GBuffer d4WriteGBufferPacked<A : IAlphaTest, F : IFacing>(D4Surface s, float3 viewNormal, float rt2y,
                                                                    D4Interpolants i)
{
    d4Clip(s.coverage > 0.5 ? 1.0 : -1.0);
    A.apply(s.alpha);
    D4GBuffer o;
    o.rt0 = d4EncodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(viewNormal, i), d4EncodeEmission(s.emission), 0.0);
    o.rt2 = float4(s.roughness, rt2y, s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}
