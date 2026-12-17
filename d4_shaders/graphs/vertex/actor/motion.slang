// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actors' vertex animations (vertex::IAnim), each a graph's node over the
// skinned position and normal, its parameters by name.

#include "prelude.slangh"

namespace diablo4::vertex
{
/// The rig's noise: how fast it scrolls and swirls with time.
static const float kRigScrollRate = 0.01;
static const float kRigSwirlRate = 0.1;
/// A directional level's wave: its phase's slope and bias, and a sway on top.
static const float kRigWaveSlope = asfloat(0x3ECCCCCCu);
static const float kRigWaveBias = asfloat(0x3ECCCCCEu);
static const float kRigSwayRate = 0.2;
static const float kRigSwayDepth = 0.4;
/// How far an erratic level's noise tips its axis.
static const float kRigTip = 5.0;
/// The last directional level's angle scale, the erratic lower levels' scale, and
/// the erratic gust's rate.
static const float kRigLastLevelScale = 1.25;
static const float kRigErraticScale = 0.75;
static const float kRigGustRate = 0.3;
/// The pivot movement's stagger on its speed, and the amount curve's half-turn.
static const float kPivotStaggerSpeed = 0.25;
static const float kPivotHalfTurn = asfloat(0x40490FDCu);
/// The noise direction's nudge off zero before it is made unit.
static const float kDirectionNudge = 9.99999975e-06;

/// The rig's noise (texture 97) at a level's @p phase, scaled by @p scale: it scrolls
/// with time and the actor's own offset.
[ForceInline]
float vrigNoise(float phase, float scale)
{
    float time = scene::time();
    float speed = mat(VertAnimVRIGNoiseSpeed);
    float scroll = (time * kRigScrollRate) * speed + actor::animSeed();
    return noiseMap.SampleLevel(d4Sampler0, float2(mad(sin(time * kRigSwirlRate) * speed, phase * scale, scroll),
                                                mad(cos(time * kRigSwirlRate) * speed, phase * scale, scroll)), 0.0).x;
}

/// The three levels moving the bind-pose position about their pivots, each
/// where uv1.y reaches it; the skinning's offset rides on top. Last frame's
/// position is this frame's.
[ForceInline]
void vrigMove(VertexIn v, AxisTurn level3, AxisTurn level2, AxisTurn level1, inout float3 position, inout float3 normal)
{
    float uv1y = v.texcoord1().y;
    float3 bind = v.position().xyz;
    float mask3 = min(max(uv1y - 2.0, 0.0), 1.0);
    float mask2 = min(max(uv1y - 1.0, 0.0), 1.0);
    float mask1 = min(max(uv1y, 0.0), 1.0);
    float3 moved = level2.move(level3.move(bind, mask3), mask2);
    position = (moved + (position - bind)) + mask1 * level1.delta(moved);
    normal = level1.turn(level2.turn(level3.turn(normal, mask3), mask2), mask1);
}

/// A directional level: it turns about the axis across the pivot's direction
/// and the force's, by the noise at its phase times a wave. The last level
/// reads the noise and scales its angle a quarter further (@p scale 1.25).
[ForceInline]
AxisTurn vrigDirectional(float u, float row, float rows, float strength, float scale)
{
    float4 pivot = vrigPivot(u, row, rows);
    float phase = pivot.w + actor::animSeed();
    float wave = (phase * kRigWaveSlope + kRigWaveBias) + sin(scene::time() * kRigSwayRate) * kRigSwayDepth;
    float3 force = float3(mat(ForcePositionX), mat(ForcePositionY), mat(ForcePositionZ));
    float3 axis = normalize(cross(normalize(force - pivot.xyz), normalize(pivot.xyz)));
    return axisTurn(pivot.xyz, axis, (((wave * scale) * strength) * mat(VertAnimVRIGNoiseStrength)) *
                                           mad(vrigNoise(phase, scale), 2.0, -1.0));
}

/// An erratic level: the noise at its phase both tips its axis off the pivot's
/// direction and turns it; @p gust (the second noise) scales every level.
[ForceInline]
AxisTurn vrigErratic(float u, float row, float rows, float gust, float scale)
{
    float4 pivot = vrigPivot(u, row, rows);
    float noise = vrigNoise(pivot.w + actor::animSeed(), scale);
    float3 dir = normalize(pivot.xyz);
    float push = noise * kRigTip;
    float3 axis = normalize(normalize(float3(dir.x + (1.0 - push), dir.y - push, dir.z)));
    return axisTurn(pivot.xyz, axis, ((gust * scale) * mat(VertAnimVRIGNoiseStrength)) * mad(noise, 2.0, -1.0));
}
} // namespace diablo4::vertex

/// The `_vertanim_vrig_directional` shaders: each level turns towards the force
/// position by its own strength.
public struct VertexRigDirectional : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float rows = vertex::vrigRows();
        float u = v.texcoord1().x;
        vertex::vrigMove(v, vertex::vrigDirectional(u, vertex::kRigLevel3Row, rows, mat(VertAnimVRIGLevel3RotationStrength), 1.0),
                   vertex::vrigDirectional(u, vertex::kRigLevel2Row, rows, mat(VertAnimVRIGLevel2RotationStrength), 1.0),
                   vertex::vrigDirectional(u, vertex::kRigLevel1Row, rows, mat(VertAnimVRIGLevel1RotationStrength),
                                           vertex::kRigLastLevelScale), position, normal);
    }
};

/// The `_vertanim_vrig_erratic` shaders: the levels shake on their own noise,
/// all three swelling with a second noise (texture 98) read at the time alone.
public struct VertexRigErratic : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float t = scene::time() * vertex::kRigGustRate;
        float speed = mat(VertAnimVRIGNoiseSpeed);
        float gust = vertex::gustMap.SampleLevel(d4Sampler0, float2(speed * sin(t) + actor::animSeed(),
                                                          speed * cos(t) + actor::animSeed()), 0.0).x *
                         mat(VertAnimVRIGNoise2Strength) + 1.0;
        float rows = vertex::vrigRows();
        float u = v.texcoord1().x;
        vertex::vrigMove(v, vertex::vrigErratic(u, vertex::kRigLevel3Row, rows, gust, 1.0),
                   vertex::vrigErratic(u, vertex::kRigLevel2Row, rows, gust, vertex::kRigErraticScale),
                   vertex::vrigErratic(u, vertex::kRigLevel1Row, rows, gust, vertex::kRigErraticScale), position, normal);
    }
};

/// The `_pivotmovement` shaders: the vertex colour (×2−1) is each vertex's
/// offset from its pivot, turned about the rotation axis, which the noise
/// (texture 100) tips about z. The swing method picks the angle: 0 (and any
/// other) a sine swing plus the noise, 1 the amount curve's half-turns plus the
/// noise, 2 the swing's running phase. uv1.x, or the sign of the colour's
/// alpha, weighs the turn; the alpha also staggers each vertex's time. The
/// normal stays.
public struct VertexPivotMovement : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float t = last ? vertex::lastFrameTime() : scene::time();
        float4 color = v.color0();
        float3 axis = float3(mat(VertAnimPivotMoveRotationAxisX), mat(VertAnimPivotMoveRotationAxisY),
                             mat(VertAnimPivotMoveRotationAxisZ));
        float size = sqrt((axis.y * axis.y + axis.z * axis.z) + axis.x * axis.x);
        float sizeSq = size * size;
        float stagger = mat(VertAnimPivotSwingRandomScale) * color.w + actor::animSeed();
        float spin = mat(VertAnimNoiseSpeed) * t;
        float noise = vertex::noise4Map.SampleLevel(d4Sampler0, float2(mad(sin(spin) * sizeSq, mat(VertAnimNoiseSize), stagger),
                                                            mad(cos(spin) * sizeSq, mat(VertAnimNoiseSize), stagger)), 0.0).x *
                      mat(VertAnimNoiseStrength);
        float phase = mad(t, mat(VertAnimPivotSwingSpeed) * (stagger * vertex::kPivotStaggerSpeed + 1.0), stagger);
        float swing = mad(sin(phase), mad(stagger, mat(VertAnimPivotSwingAmount) * sizeSq, mat(VertAnimPivotSwingMin)),
                          mat(VertAnimPivotSwingPushMax) * sizeSq) + noise;
        float method = mat(PivotSwingMethod);
        float angle = method == PivotSwing.Swing ? swing
                    : method == PivotSwing.Curve ? mat(PivotMovementAmountCurve) * vertex::kPivotHalfTurn + noise
                    : method == PivotSwing.Phase ? phase
                    : swing;
        float3 unitAxis = normalize(axis);
        float tilt = noise * mat(VertAnimPivotSwingAxisVariation);
        float cosTilt = cos(tilt), sinTilt = sin(tilt);
        vertex::AxisTurn turn = vertex::axisTurn(float3(0.0, 0.0, 0.0),
                                     normalize(float3(cosTilt * unitAxis.x - sinTilt * unitAxis.y,
                                                      cosTilt * unitAxis.y + sinTilt * unitAxis.x, unitAxis.z)),
                                     angle);
        float weight = matOn(UseWeightFromMesh) ? v.texcoord1().x : float(sign(color.w));
        position = weight * turn.spin(mad(color.xyz, 2.0, -1.0) * mat(VertAnimPivotEffectScale)) + position;
    }
};

/// The `_noise_directional` shaders: two noises (texture 100 through transform 6,
/// 99 through transform 4) multiplied, with contrast, pick an amount between the
/// min and the max that pushes the vertex along a direction: (0) its position,
/// (2) the vertex colour, (3) the material's, (1 and any other) its normal. The
/// noise reads the angle and height in the bounds (source 0), uv0 (1) or uv1
/// (2); the colour's alpha masks it.
public struct VertexNoiseDirectional : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 objectPos = v.position();
        float4 color = v.color0();
        float source = mat(VertAnimNoiseSource);
        float2 uv = mad(v.texcoord1().xy, float(source == NoiseUv.Second),
                        mad(actor::boundsCylinderUv(objectPos), float(source == NoiseUv.BoundsCylinder),
                            v.texcoord0().xy * float(source == NoiseUv.First)));
        float noise = saturate((vertex::noise4Map.SampleLevel(d4Sampler0, uvTransform(6, uv), 0.0).x *
                                mat(VertAnimNoiseContrastFactor)) *
                               vertex::noise3Map.SampleLevel(d4Sampler0, uvTransform(4, uv), 0.0).x);
        float amount = (mat(VertAnimNoiseMax) - mat(VertAnimNoiseMin)) * noise + mat(VertAnimNoiseMin);
        float mode = mat(VertAnimNoiseDirection);
        float3 dir = mode == NoiseDirection.Position ? position
                   : mode == NoiseDirection.Normal ? normal
                   : mode == NoiseDirection.VertexColor ? mad(color.xyz, 2.0, -1.0)
                   : mode == NoiseDirection.Material ? float3(mat(VertAnimNoiseDirectionX), mat(VertAnimNoiseDirectionY), mat(VertAnimNoiseDirectionZ))
                   : normal;
        dir = dir + vertex::kDirectionNudge;
        position = ((dir * color.w) * rsqrt(dot(dir, dir))) * amount + position;
    }
};
