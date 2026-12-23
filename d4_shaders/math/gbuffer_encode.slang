// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The engine template's G-buffer encodes.

#include "prelude.slangh"

namespace diablo4
{
/// One step of an 8-bit channel, 1/255.
public static const float kByteStep = 0.003921569;
} // namespace diablo4

namespace diablo4::gbuffer
{
/// RT1.w: the shading model's id (nodes/frame/gbuffer's kD4Shading*) in thirds, and the
/// anisotropic model's (2/3).
public static const float kShadingIdStep = 0.33333334;
public static const float kAnisotropicId = 0.6666667;

/// RT2.y's low five bits for the standard surface, under its metalness: 16/255.
public static const float kStandardSurfaceBits = 0.0627451;

/// The low bits under a translucency's top nibble: RT0.w's (12/255) and RT3.w's (4/255).
public static const float kTranslucentRt0Bits = 0.047058824;
public static const float kTranslucentRt3Bits = 0.015686275;

/// A 0..1 value in a byte's top three bits (8 steps of 32/255), its top four bits
/// (16 steps of 16/255) or its low five bits (32 steps of 1/255).
public static const float kTop3Levels = 7.0;
public static const float kTop3Step = 0.1254902;
public static const float kTop4Levels = 15.0;
public static const float kTop4Step = 0.0627451;
public static const float kLow5Levels = 31.0;
public float byteTop3(float value) { return round(value * kTop3Levels) * kTop3Step; }
public float byteTop4(float value) { return round(value * kTop4Levels) * kTop4Step; }
public float byteLow5(float value) { return round(value * kLow5Levels) * kByteStep; }

/// RT2.y: @p metal in the top three bits over @p lowBits (0..1) in the low five.
public float encodeMetalOver(float metal, float lowBits) { return byteTop3(metal) + byteLow5(lowBits); }

/// The surface's move in NDC (y up) since last frame, each frame's jitter taken
/// off: it stands at @p viewPosition now, and stood at @p prevClip (x, y and w) then.
public float2 screenMotion(float3 viewPosition, float3 prevClip)
{
    float4 clipPos = mul(scene::projection(), float4(viewPosition, 1.0));
    float2 ndc = clipPos.xy / clipPos.w;
    float2 prevNdc = prevClip.xy / prevClip.z;
    float4 jitter = scene::jitter();
    return ndc - jitter.xy - prevNdc + jitter.zw;
}

/// RT0: the screen velocity since last frame (screenMotion), in UV units
/// (y down). Each axis is scaled into 0..1 by a power of two, 2^-15..1, and
/// the two exponents share z.
public float4 encodeVelocity(float3 viewPosition, float3 prevClip)
{
    float2 delta = screenMotion(viewPosition, prevClip);
    float2 e = min(max(ceil(log2(abs(delta * float2(0.5, -0.5)))), -15.0), 0.0);  // formula
    float2 enc = delta * float2(0.25, -0.25) * (1.0 / exp2(e)) + 0.5;  // formula
    return float4(enc, ((e.x + 15.0) * 16.0 + (e.y + 15.0)) * kByteStep, 0.0);  // formula
}

/// A fifteenth: one step of a nibble packed in 0..1.
public static const float kNibbleStep = 0.06666667;
/// An 8-bit channel's 0..1 to its top nibble's 0..16 (255 / 16).
public static const float kByteToNibble = 15.9375;

/// RT1.z: log2 of the emission, clamped to -8..7, in 0..1 (fifteenths).
public static const float kEmissionLog2Low = -8.0;
public static const float kEmissionLog2High = 7.0;
public static const float kEmissionLog2Offset = 8.0;
public float encodeEmission(float emission)
{
    return (min(max(log2(emission), kEmissionLog2Low), kEmissionLog2High) + kEmissionLog2Offset) * kNibbleStep;
}

/// RT2.y: metalness in the top three bits over the standard surface's.
public float encodeMetal(float metal) { return byteTop3(metal) + kStandardSurfaceBits; }

/// A strand's or a flow's @p direction made tangent to the (turned) @p normal,
/// spheremap-encoded for two w lanes: the normalise folded into the encode.
public float2 encodeTangentDirection(float3 direction, float3 normal)
{
    float3 tangent = direction - normal * dot(direction, normal);
    float invLen = rsqrt(dot(tangent, tangent));
    float scale = sqrt((invLen * 8.0) * tangent.z + 8.0);  // formula
    return float2((tangent.x * invLen) / scale + 0.5, (tangent.y * invLen) / scale + 0.5);
}

/// The light through a translucent surface as the w lanes carry it (SpeedTree's
/// packing): gamma-encoded, x in RT0.w's top nibble over @p rt0Bits, y whole in
/// RT2.w (z here), z in RT3.w's top nibble over 4/255. RT1.w (y here) is the
/// caller's.
public float4 translucencyLanes(float3 light, float rt0Bits)
{
    float3 encoded = gammaEncode(light);
    return float4(byteTop4(encoded.x) + rt0Bits, 0.0, encoded.y, byteTop4(encoded.z) + kTranslucentRt3Bits);
}
public float4 translucencyLanes(float3 light) { return translucencyLanes(light, kTranslucentRt0Bits); }

/// translucencyLanes with RT2.w kept at least one step, so a lit pixel never
/// reads as unlit.
public float4 translucencyLanesLit(float3 light)
{
    float4 lanes = translucencyLanes(light);
    return float4(lanes.x, 0.0, max(kByteStep, lanes.z), lanes.w);
}

/// translucencyLanes written into @p o's RT0.w, RT2.w and RT3.w.
public void packTranslucency(inout D4GBuffer o, float3 light, float rt0Bits)
{
    float4 lanes = translucencyLanes(light, rt0Bits);
    o.rt0.w = lanes.x;
    o.rt2.w = lanes.z;
    o.rt3.w = lanes.w;
}

/// The template's tail: the graph's normal into view space, the coverage and
/// alpha tests, and the four targets.
public D4GBuffer writeGBuffer<A : IAlphaTest, F : IFacing>(Surface s, Interpolants i)
{
    return writeGBufferPacked<A, F>(s, tangentToView(s.normal, i), encodeMetal(s.metal), i);
}

/// The tail for a normal already in view space and RT2.y already packed: the
/// byte holds metalness in its top three bits and flags below (16 is the
/// standard surface's; water writes 5).
public D4GBuffer writeGBufferPacked<A : IAlphaTest, F : IFacing>(Surface s, float3 viewNormal, float rt2y,
                                                                    Interpolants i)
{
    portableClip(s.coverage > 0.5 ? 1.0 : -1.0);
    A.apply(s.alpha);
    D4GBuffer o;
    o.rt0 = encodeVelocity(i.viewPosition(), i.prevClip());
    o.rt1 = float4(F.encode(viewNormal, i), encodeEmission(s.emission), 0.0);
    o.rt2 = float4(s.roughness, rt2y, s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}

/// RT0 of a pass that writes no motion: no velocity, its exponent at the floor, which
/// the effects' template spells as a log of zero.
public float4 encodeNoVelocity()
{
    float exponent = min(max(ceil(log2(0.0)), -15.0), 0.0);  // formula: encodeVelocity's at no motion
    return float4(0.5, 0.5, (exponent + 15.0) * kNibbleStep, 0.0);  // formula
}

/// The effects' template's tail (`ps_graph_effect_gbuffer`, the G-buffer particles): the
/// alpha test, no motion, and the graph's normal already in view space.
public D4GBuffer writeEffectGBuffer<A : IAlphaTest, F : IFacing>(Surface s, Interpolants i)
{
    A.apply(s.alpha);
    D4GBuffer o;
    o.rt0 = encodeNoVelocity();
    o.rt1 = float4(F.encode(s.normal, i), encodeEmission(s.emission), 0.0);
    o.rt2 = float4(s.roughness, encodeMetal(s.metal), s.ao, 0.0);
    o.rt3 = float4(s.albedo, 0.0);
    return o;
}
} // namespace diablo4::gbuffer
