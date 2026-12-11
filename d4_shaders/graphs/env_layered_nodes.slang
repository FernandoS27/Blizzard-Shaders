// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The nodes the environment's layered graphs share. Each is written in the
// order the game's compiler left its float operations, since dxc -Gis keeps
// ours where we put them.

implementing d4_shaders;

/// A smoothstep's curve of @p t, scaled by @p w: t * t * w * (3 - 2t).
public float d4SmoothScaled(float t, float w) { return t * t * w * (3.0 - t * 2.0); }

/// A tangent-space normal map's texel: xy from 0..1, z rebuilt.
public float3 d4UnpackNormal(float2 texel)
{
    float2 n = texel * 2.0 - 1.0;
    return float3(n, sqrt(max(1.0 - n.x * n.x - n.y * n.y, 0.0)));
}

/// The tangent-space @p n in view space, as the template transforms it.
public float3 d4TangentToView(float3 n, D4Interpolants i)
{
    float4 t = i.viewTangent();
    float3 bitangent = cross(i.viewNormal(), t.xyz) * t.w;
    return mul(n, float3x3(t.xyz, bitangent, i.viewNormal()));
}

/// The view-space @p v in the template's tangent space.
public float3 d4ViewToTangent(float3 v, D4Interpolants i)
{
    float4 t = i.viewTangent();
    float3 bitangent = cross(i.viewNormal(), t.xyz) * t.w;
    return mul(float3x3(t.xyz, bitangent, i.viewNormal()), v);
}

/// A view-space direction in world space.
public float3 d4ViewToWorld(float3 v) { return mul((float3x3)d4InverseView(), v); }

/// This pixel's world position.
public float3 d4WorldPosition(D4Interpolants i) { return mul(d4InverseView(), float4(i.viewPosition(), 1.0)).xyz; }

/// How far a surface faces @p dir: saturate(pow(saturate((saturate(dot) + bias) * 2), power)).
public float d4FacingMask(float3 dir, float3 worldNormal, float bias, float power)
{
    return saturate(pow(saturate((saturate(dot(dir, worldNormal)) + bias) * 2.0), power));
}

/// A layer's UV set by its switch: 0 the first, 1 the second, else none.
public float2 d4LayerUv(float which, float2 first, float2 second)
{
    float2 uv = float2(0.0, 0.0);
    if (which == 0.0)
        uv = first;
    else if (which == 1.0)
        uv = second;
    return uv;
}

/// The template's roughness lerp: below 0.5 it scales the roughness, above it
/// lifts it towards 1.
public float d4RoughnessLerp(float rough, float lerpValue)
{
    float l = lerpValue * 2.0;
    return lerp(saturate(l) * rough, 1.0, saturate(l - 1.0));
}

/// The vertex fade: kept where the vertex colour reaches the dither threshold.
public float d4DitherVisible(D4Interpolants i, float threshold) { return i.color0().x >= threshold ? 1.0 : 0.0; }
