// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX vertex halves' linear colour, facing and fresnel, the skinned effect's
// space, and the simulation baked to textures, which the env and wind noise halves reuse.

#include "prelude.slangh"

namespace diablo4::vertex
{
/// The simulation's normal: a 10-bit value of two 5-bit halves, each mapped to
/// -2..2, then unfolded from the equal-area map.
static const float kNormalHighSteps = 31.96875;
static const float kNormalBits = 1023.0;
static const float kNormalHalfSteps = 32.0;
static const float kNormalUnpack = 0.12903225;
static const float kEqualAreaQuarter = 0.25;
} // namespace diablo4::vertex

[ForceInline]
void vfxSetColor(VertexIn v, inout Interpolants o)
{
    float4 color = v.color0();
    o.setColor0(float4(gammaDecode(color.xyz), color.w));
}

/// 1 - N·V of a vertex, folded for a double-sided draw: both in view space, from the
/// world rows @p world, the object-space point @p position and normal @p normal.
float vfxVertexFacing(float3x4 world, float3 position, float3 normal)
{
    float3 toEye = (-float3(world[0].w, world[1].w, world[2].w) - mul((float3x3)world, position)) + scene::vfxEyePosition();
    float3x3 view = (float3x3)scene::view();
    float3 eyeDir = normalize(normalize(mul(view, toEye)));
    float3 viewNormal = normalize(mul(view, mul((float3x3)world, normal)));
    float nDotV = dot(eyeDir, viewNormal);
    return (1.0 - nDotV) - (abs(nDotV) - nDotV) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
}

float vfxFresnelTerm(float logFacing, float power, float slope, float inverse)
{
    float fresnel = saturate(exp2(logFacing * power) * slope);
    return invertBy(fresnel, inverse);
}

/// What the actor forms pass of the fresnel: the emissive's (x) or, `_alphatest`,
/// the alpha's (x) and the emissive's (y).
public interface IVfxVertexFresnel
{
    static float4 value(float facing);
}

/// Where an actor form's vertex sits: its world rows, its object-space point and
/// normal (as the root moved them), and the raw values it passes on.
public interface IVfxActorSpace
{
    static float3x4 world(VertexIn v);
    static float3 position(VertexIn v);
    static float3 normal(VertexIn v);
    static void raw(VertexIn v, inout Interpolants o);
}

/// A skinned effect: the actor's dissolve value [inferred: row 0's x of CBActor].
public struct VfxActorSkinnedSpace : IVfxActorSpace
{
    public static float3x4 world(VertexIn v) { return draw::world(); }
    public static float3 position(VertexIn v)
    {
        return mul(vertex::blendBones(gBones, v.blendIndices(), v.blendWeight()), v.position());
    }
    public static float3 normal(VertexIn v)
    {
        return mul((float3x3)vertex::blendBones(gBones, v.blendIndices(), v.blendWeight()), v.normal().xyz);
    }
    public static void raw(VertexIn v, inout Interpolants o) { o.setTexcoord3(float4(actor::effectValue(), 0.0, 0.0, 0.0)); }
};

/// `vfx_actor_gBuffer_simulation_lit_pbr`: a simulation baked to textures, a
/// vertex a column (uv0.x), a frame a run of rows from uv0.y. Texture 11 holds
/// the position across vertAnim_min..vertAnim_scale and, in w, the normal (two
/// 5-bit halves of a 10-bit value, an equal-area map), both yxz; texture 13 the
/// step to the next frame (×2−1, times vertAnim_scale), which takes last
/// frame's position back. The tangent is the object's x.
public struct VfxSimulationPose : vertex::IObjectPose
{
    /// The first row of the frame at @p time, over CBAppearance 6.w [inferred:
    /// the frames]; this frame's time is 6.x, last frame's 7.x [inferred: 0..1].
    static float frameAt(float time) { return floor(appearance::animFrames() * time); }
    static float frames() { return appearance::animFrames() + kFloatEpsilon; }
    static float2 uv(VertexIn v)
    {
        return float2(v.texcoord0().x, frameAt(appearance::animTime()) / frames() + v.texcoord0().y);
    }

    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        float4 s = vertex::simulationMap.SampleLevel(d4Sampler0, uv(v), 0.0);
        float range = mat(VertAnimScale) - mat(VertAnimMin);
        position = float3(range * s.y + mat(VertAnimMin), range * s.x + mat(VertAnimMin), range * s.z + mat(VertAnimMin));
        float high = floor(s.w * vertex::kNormalHighSteps);
        float2 f = float2(high, s.w * vertex::kNormalBits - high * vertex::kNormalHalfSteps) * vertex::kNormalUnpack - 2.0;
        float d = dot(f, f);
        float k = sqrt(1.0 - d * vertex::kEqualAreaQuarter);
        normal = clamp(float3(k * f.x, f.y * k, 1.0 - d * 0.5), -1.0, 1.0).yxz;
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        return vertex::tangentOut(float3(normalMatrix[0].x, normalMatrix[1].x, normalMatrix[2].x), 1.0);
    }

    public override static float3 lastPosition(VertexIn v, float3 position)
    {
        float3 step = toSigned(vertex::simulationStepMap.SampleLevel(d4Sampler0, uv(v), 0.0).xyz);
        float back = (frameAt(appearance::animTime()) - frameAt(appearance::lastAnimTime())) / frames();
        return (step * mat(VertAnimScale)) * back + position;
    }
};
