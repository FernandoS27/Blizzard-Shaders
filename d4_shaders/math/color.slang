// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Colour nodes the material graphs share.

implementing d4_shaders;

/// Hue, saturation, value; hue in 0..1 (the branchless HCV form).
public float3 d4RgbToHsv(float3 c)
{
    float4 p = (c.g < c.b) ? float4(c.bg, -1.0, 0.666666687) : float4(c.gb, 0.0, -0.333333343);
    float4 q = (c.r < p.x) ? float4(p.xyw, c.r) : float4(c.r, p.yzx);
    float chroma = q.x - min(q.w, q.y);
    float hue = abs((q.w - q.y) / (6.0 * chroma + kD4FloatEpsilon) + q.z);
    return float3(hue, chroma / (q.x + kD4FloatEpsilon), q.x);
}

public float3 d4HsvToRgb(float3 hsv)
{
    float h6 = hsv.x * 6.0;
    float3 rgb = saturate(float3(abs(h6 - 3.0) - 1.0, 2.0 - abs(h6 - 2.0), 2.0 - abs(h6 - 4.0)));
    return ((rgb - 1.0) * hsv.y + 1.0) * hsv.z;
}

/// The graphs' HSV adjust: hue turned and wrapped, saturation and value added.
public float3 d4HsvShift(float3 hsv, float hue, float saturation, float value)
{
    return float3(frac(hue + hsv.x), saturate(saturation + hsv.y), saturate(hsv.z + value));
}

/// Luma by NTSC weights, as the dye nodes take it.
public float d4LumaNtsc(float3 c) { return dot(float3(0.300000012, 0.589999974, 0.109999999), c); }

/// An RGBA8 colour packed in a uint, red in the low byte.
public float4 d4UnpackRgba8(uint packed)
{
    return float4(float(packed & 255u), float((packed >> 8) & 255u), float((packed >> 16) & 255u), float(packed >> 24)) *
           kD4ByteStep;
}

/// The gamma the engine stores light and vertex colours in, and its inverse.
public static const float kD4Gamma = 2.2;
public static const float kD4InvGamma = 0.454545438;

/// A linear @p value gamma-encoded, and a gamma-encoded @p value made linear.
public float d4GammaEncode(float value) { return pow(value, kD4InvGamma); }
public float3 d4GammaEncode(float3 value) { return pow(value, kD4InvGamma); }
public float3 d4GammaDecode(float3 value) { return pow(value, kD4Gamma); }

/// Luma by Rec. 709 weights.
public float d4LumaRec709(float3 c) { return dot(c, float3(0.212599993, 0.715200007, 0.0722000003)); }
