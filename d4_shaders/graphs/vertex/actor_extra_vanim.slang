// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex animations of P30's actor shaders (fork F), on the object root's
// ID4VertexAnim step; their parameters by name.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// VertexNoiseDirectional with its noises through transforms of the
/// material's own: texture 100 through kNoise100, 99 through kNoise99
/// (`hero_opaque_vfxLayer`: 4 and 3).
public struct VertexNoiseDirectionalAt<let kNoise100 : int, let kNoise99 : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 obj = v.position();
        float4 c = v.color0();
        float source = mat(VertAnimNoiseSource);
        float2 uv = mad(v.texcoord1().xy, float(source == 2.0),
                        mad(float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)), float(source == 0.0),
                            v.texcoord0().xy * float(source == 1.0)));
        float noise = saturate((tex100.SampleLevel(d4Sampler0, d4UvTransform(kNoise100, uv), 0.0).x *
                                mat(VertAnimNoiseContrastFactor)) *
                               tex99.SampleLevel(d4Sampler0, d4UvTransform(kNoise99, uv), 0.0).x);
        float amount = (mat(VertAnimNoiseMax) - mat(VertAnimNoiseMin)) * noise + mat(VertAnimNoiseMin);
        float mode = mat(VertAnimNoiseDirection);
        float3 dir = mode == 0.0   ? p
                     : mode == 1.0 ? n
                     : mode == 2.0 ? mad(c.xyz, 2.0, -1.0)
                     : mode == 3.0 ? float3(mat(VertAnimNoiseDirectionX), mat(VertAnimNoiseDirectionY),
                                            mat(VertAnimNoiseDirectionZ))
                                   : n;
        dir = dir + 9.99999975e-06;
        p = ((dir * c.w) * rsqrt(dot(dir, dir))) * amount + p;
    }
};

/// VertexPivotMovement where the program keeps no last pose: last frame's
/// position is this frame's (`mount_opaque_alphatest_iridescent_pivotmovement`).
public struct VertexPivotMovementOnce : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        VertexPivotMovement.displace(v, false, p, n);
    }
};

/// The game's hash of @p x, 0..1.
float actorHash(float x)
{
    return frac(cos(fmod(123456792.0, dot(float2(x, x), float2(23.1406918, 2.66514421)) * 256.0 + 1.00000001e-07)));
}

/// A lattice point's direction in -1..1, x, y and z hashed at their own points.
float3 actorHashDir(float x, float y, float z)
{
    return mad(float3(actorHash(x), actorHash(y), actorHash(z)), 2.0, -1.0);
}

/// A smooth wander through the lattice points from ceil(@p x) on (y 777 and
/// z 666 points further), a cubic curve as the game spells its de Casteljau.
float3 actorWander(float x)
{
    float n = ceil(x), f = frac(x);
    float3 c = actorHashDir(n, n + 777.0, n + 666.0);
    float3 b = actorHashDir(n + 1.0, n + 778.0, n + 667.0);
    float3 a = actorHashDir(n + 2.0, n + 779.0, n + 668.0);
    float3 cb = c - b;
    float3 d = cb + c;
    float3 ab = f * (b - a) + a;
    float3 da = f * (a - d) + d;
    float3 dc = f * cb + c;
    float3 abd = (ab - da) * f + da;
    float3 dac = (da - dc) * f + dc;
    return (abd - dac) * f + dac;
}

/// `hero_opaque_twoEmissive_vertanim_pivotMove_Breathe`: each vertex turns
/// about its pivot (the vertex colour ×2−1 over the effect scale, from the
/// vertex) and moves away from the source, by an amount that breathes (a sine
/// staggered by the colour's alpha) and follows texture 97 read around a
/// circle. The turn's axis wanders over the actor's age, the move's direction
/// over time; the alpha (any above 0) gates it all. Last frame's pose takes
/// this frame's clock.
public struct VertexPivotMoveBreathe : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 c = v.color0();
        float t = d4Time();
        float3 axisWander = actorWander((d4AppearanceAge() + c.w) * mat(VertAnimPivotMoveRotationAxisWobbleSpeed));
        float3 spotWander = actorWander(mat(VertAnimPivotMoveLocationWobbleSpeed) * (t + c.w));
        float radius = (sin(mat(VertAnimPivotMoveTextureSpeed) * (t + c.w * 2500.0)) + 1.0) * 0.125 + 0.75;
        float around = (t + mat(VertAnimPivotMoveTimeOffset) * c.w) * mat(VertAnimPivotMoveTextureSpeed);
        float texture = tex97.SampleLevel(d4Sampler0, float2(sin(around) * radius, cos(around) * radius), 0.0).x;
        float breathe = mad(sin((mat(VertAnimPivotMoveTimeOffset) * c.w +
                                 sin((mat(VertAnimPivotMoveBreatheSpeed) * c.w) * (t + c.w * 50.0)) * 0.25) +
                                t * mat(VertAnimPivotMoveBreatheSpeed)),
                            0.5, 0.5);
        float amount = breathe * mat(VertAnimPivotMoveBreatheWeight) + texture * mat(VertAnimPivotMoveTextureWeight);
        float3 offset = mad(c.xyz, 2.0, -1.0) / mat(VertAnimPivotEffectScale);
        float3 axis = normalize(float3(mat(VertAnimPivotMoveRotationAxisX), mat(VertAnimPivotMoveRotationAxisY),
                                       mat(VertAnimPivotMoveRotationAxisZ)));
        D4AxisTurn turn = d4AxisTurn(float3(0.0, 0.0, 0.0),
                                     normalize((mat(VertAnimPivotMoveRotationAxisWobbleAmount) * axisWander + axis) * amount + axis),
                                     mat(VertAnimPivotMoveRotationStrength) * amount);
        float3 source = float3(mat(VertAnimPivotMoveSourceX), mat(VertAnimPivotMoveSourceY), mat(VertAnimPivotMoveSourceZ));
        float3 move = (mat(VertAnimPivotMoveStrength) * amount) *
                      (normalize((p - offset) - source) + (spotWander * amount) * mat(VertAnimPivotMoveLocationWobbleAmount));
        p = (turn.spin(offset) + move) * ceil(c.w) + p;
    }
};
