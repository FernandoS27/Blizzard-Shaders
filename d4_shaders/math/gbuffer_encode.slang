// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The engine template's G-buffer encodes.

implementing d4_shaders;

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
    return float4(enc, ((e.x + 15.0) * 16.0 + (e.y + 15.0)) * 0.00392156886, 0.0);
}

/// RT1.z: log2 of the emission, clamped to -8..7, in 0..1.
public float d4EncodeEmission(float e) { return (min(max(log2(e), -8.0), 7.0) + 8.0) * 0.0666666701; }

/// RT2.y: metalness in eight steps, centred in a 3-bit field of 8 bits.
public float d4EncodeMetal(float m) { return round(m * 7.0) * 0.125490203 + 0.0627451017; }

/// The template's tail: the graph's normal into view space, the coverage and
/// alpha tests, and the four targets.
public D4GBuffer d4WriteGBuffer<A : IAlphaTest, F : IFacing>(D4Surface s, D4Interpolants i)
{
    float4 t = i.viewTangent();
    float3 bitangent = cross(i.viewNormal(), t.xyz) * t.w;
    float3 n = mul(s.normal, float3x3(t.xyz, bitangent, i.viewNormal()));
    return d4WriteGBufferPacked<A, F>(s, n, d4EncodeMetal(s.metal), i);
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
