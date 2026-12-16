// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The nodes the environment's layered graphs share. Each is written in the
// order the game's compiler left its float operations, since dxc -Gis keeps
// ours where we put them.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// How far a surface faces @p dir: saturate(pow(saturate((saturate(dot) + bias) * 2), power)).
public float facingMask(float3 dir, float3 worldNormal, float bias, float power)
{
    return saturate(pow(saturate((saturate(dot(dir, worldNormal)) + bias) * 2.0), power));
}

/// How much @p worldNormal takes the directional colour: its facing toward
/// LayeredDirectionalVectorX..Z, by LayeredDirectionalOpacity.
public float directionalAmount(float3 worldNormal)
{
    float3 dir = float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ));
    return facingMask(dir, worldNormal, mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
           mat(LayeredDirectionalOpacity);
}

/// How much @p worldNormal faces layer 2's direction (LayeredDirectionalVector2,
/// biased by LayeredDirectionalBias2).
public float layer2Facing(float3 worldNormal)
{
    return saturate(saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, worldNormal)) + mat(LayeredDirectionalBias2)) * 2.0)))));
}

/// Layer 2's blend: where it faces (@p facing2), above its height @p height2
/// (inverted as LayeredDirectionalHeightInvert2 says).
public float layer2Blend(float facing2, float height2)
{
    return saturate(saturate(facing2 - saturate(invertBy(height2, mat(LayeredDirectionalHeightInvert2)))) *
                    mat(LayeredDirectionalPower2));
}

/// 1 faded toward the mask's 1B @p channel (or its inverse, as
/// EnvDirectionalBlendMask1BInvert says) by EnvDirectionalBlendMask1BInfluence.
public float directionalMask1B(float channel)
{
    return mat(EnvDirectionalBlendMask1BInfluence) *
               ((channel - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (channel * -2.0 + 1.0)) + 1.0;
}

/// The base's UV with V pushed along the paint strokes (tex159), most at the
/// middle of the mask's edge @p edgeMask, where EnvStaticUsePaintstrokesDistortion is on.
public float2 paintstrokeUv(float2 uv, float edgeMask)
{
    float strokes = sampleMap(tex159, uv * mat(LayeredPaintstrokesTiling)).x;
    float edgeCurve = saturate((edgeMask - 0.5) * 2.0);
    float v = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                  ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                            (3.0 - edgeCurve * 2.0) + uv.y
                  : uv.y;
    return float2(uv.x, v);
}

/// A layer's UV set by its switch: 0 the first, 1 the second, else none.
public float2 layerUv(float which, float2 first, float2 second)
{
    float2 uv = float2(0.0, 0.0);
    if (which == 0.0)
        uv = first;
    else if (which == 1.0)
        uv = second;
    return uv;
}
} // namespace diablo4::env
