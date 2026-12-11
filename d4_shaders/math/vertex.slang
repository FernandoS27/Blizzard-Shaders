// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex template's pieces, in the order the game's compiler left them.

implementing d4_shaders;

/// Row r of view · [world; 0 0 0 1]: the translation's add comes last.
public float4 d4ComposeRow(float4 viewRow, float4 w0, float4 w1, float4 w2)
{
    float4 m = mul(viewRow.xyz, float3x4(w0, w1, w2));
    m.w = m.w + viewRow.w;
    return m;
}

/// One affine row applied to a point.
public float d4ApplyRow(float4 m, float3 p) { return m.w + mad(m.z, p.z, mad(m.y, p.y, m.x * p.x)); }

/// The appearance's box in world space: its centre through the world rows, and
/// its radius at the largest of their scales.
public float4 d4BoxInWorld(float4 w0, float4 w1, float4 w2)
{
    float3 c = d4AppearanceCenter();
    float largest = max(dot(w0.xyz, w0.xyz), max(dot(w1.xyz, w1.xyz), dot(w2.xyz, w2.xyz)));
    return float4(d4ApplyRow(w0, c), d4ApplyRow(w1, c), d4ApplyRow(w2, c), sqrt(largest) * d4AppearanceRadius());
}

/// @p t at unit length, or zero where it has no length to speak of.
public float3 d4UnitOrZero(float3 t)
{
    float len = sqrt(t.x * t.x + t.y * t.y + t.z * t.z);
    return len > 1.1920929e-07 ? t / len : float3(0.0, 0.0, 0.0);
}

/// The tangent the template passes on, and the bitangent's sign, flipped for
/// a mirrored draw.
public float4 d4TangentOut(float3 t, float w)
{
    float sign = (d4AppearanceFlags() & 4u) != 0u ? -1.0 : 1.0;
    return float4(d4UnitOrZero(t), sign * w);
}

/// Last frame's clip x, y and w of a point in last frame's view space.
public float4 d4PrevClip(float3 prevViewPos)
{
    float4x4 prevProj = d4PrevProjection();
    return float4(d4ApplyRow(prevProj[0], prevViewPos), d4ApplyRow(prevProj[1], prevViewPos),
                  d4ApplyRow(prevProj[3], prevViewPos), 0.0);
}

/// The draw's fade, in the colour after the vertex colour where the graph
/// passes one (the slot then declares COLOR1).
public void d4SetFade(inout D4Interpolants o, float fade)
{
#ifdef D4_IO_AT_COLOR1
    o.setColor1(float4(fade, 0.0, 0.0, 0.0));
#else
    o.setColor0(float4(fade, 0.0, 0.0, 0.0));
#endif
}

/// Four palette bones blended by weight, each a 3×4 of three rows. The index
/// goes through a float, as the game's does.
public float3x4 d4BlendBones(float4 palette[384], uint4 index, float4 weight)
{
    int4 at = int4(float4(index)) * 3;
    float3x4 b0 = float3x4(palette[at.x], palette[at.x + 1], palette[at.x + 2]);
    float3x4 b1 = float3x4(palette[at.y], palette[at.y + 1], palette[at.y + 2]);
    float3x4 b2 = float3x4(palette[at.z], palette[at.z + 1], palette[at.z + 2]);
    float3x4 b3 = float3x4(palette[at.w], palette[at.w + 1], palette[at.w + 2]);
    return ((b0 * weight.x + b1 * weight.y) + b2 * weight.z) + b3 * weight.w;
}
