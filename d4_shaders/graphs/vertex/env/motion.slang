// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's vertex animations (vertex::IAnim) and the routings of the
// shaders that carry them (P25): the banners' flutter, the world pivot swing,
// the buoyancy (instanced_vs), the hatred dissolve's wobble and magnet and the
// props' flutter rig (object_vs).

#include "prelude.slangh"
__include "graphs/vertex/env/scene_uvs";
__include "graphs/vertex/env/uvs";

namespace diablo4::vertex
{
/// The wind's nudge off zero along x, and one over the speed at which it blows its hardest.
static const float kLocalWindNudge = 9.99999975e-05;
static const float kInvWindFullStrength = 0.083333336;
/// The pivot swing's noise scroll per gust, and its stagger on its speed.
static const float kSwingScroll = 0.8;
static const float kSwingStaggerSpeed = 0.25;
/// A breaker's crest (its near reach and its span) and its trough (reach and span),
/// in breaker widths.
static const float kBreakerNear = 0.3;
static const float kBreakerCrestSpan = 3.0;
static const float kTroughReach = 6.0;
static const float kTroughSpan = 5.0;
/// The flicker's two waves, each a quarter deep about a half.
static const float kFlickerWaveDepth = 0.25;
/// The banner's noise scroll per phase, and how sharply the wind's strength gusts.
static const float kBannerScroll = 0.1;
static const float kBannerGustPower = 3.0;
/// The shore's swell: how sharply the open water fades in, how the fall and cap
/// grow with the distance.
static const float kShoreOpenPower = 8.0;
static const float kShoreFallPower = 0.34;
static const float kShoreCapScale = 1.5;
static const float kShoreCapPower = 0.33;
/// The breakers' share of the lift above the water line (a half below it).
static const float kShoreCrestShare = asfloat(0x3E4CCCCCu);
/// The flutter: the bind height's weight in its facing, and the lowest level's share.
static const float kFlutterHeightScale = 3.0;
static const float kFlutterLevel1Share = 0.3;
/// The banners' wave: its seed per instance, its triangle's bias, and how much the
/// wave and the noise flatten the height.
static const float kWaveSeedScale = 0.25;
static const float kWaveTriangleBias = -0.25;
static const float kWaveFlatten = 0.19999999;
static const float kNoiseFlatten = 0.14999998;
/// The breathing: each instance's noise (a third of its rows' sum, as the game
/// rounds it) and its phase per unit of that noise.
static const float kInstanceNoiseWeight = 0.33;
static const float kBreathPhaseScale = 9.456;

/// smoothstep(0, 1, x) as the graphs spell it.
float envSmooth(float x)
{
    float clamped = saturate(x);
    return smoothCurve(clamped);
}

/// The wind in object space, kept off zero along x, and how hard it blows: its
/// length over 12, saturated.
struct LocalWind
{
    float3 dir;
    float strength;
};

[ForceInline]
LocalWind localWind(float3 local)
{
    LocalWind wind;
    wind.dir = float3(local.x + kLocalWindNudge, local.y, local.z);
    wind.strength = saturate(envLength(wind.dir) * kInvWindFullStrength);
    return wind;
}

/// The wind through the instance's normal matrix (TEXCOORD13..15).
[ForceInline]
LocalWind instanceWind(VertexIn v)
{
    return localWind(mul(scene::worldWind(), float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz)));
}

/// uv0's transforms @p first.. (of @p count), two to an interpolant from TEXCOORD @p at.
[ForceInline]
void envUv0Pairs(inout Interpolants o, float2 uv0, int first, int count, int at)
{
    for (int k = first; k < count; k += 2)
    {
        float2 second = k + 1 < count ? uvTransform(k + 1, uv0) : float2(0.0, 0.0);
        setEnvTexcoord(o, at++, float4(uvTransform(k, uv0), second));
    }
}

/// The swing of `_vertAnim_worldpivotswing`: the piece twists about z, then
/// turns about a horizontal axis across the wind (tipped by the noise,
/// texture 97) through its pivot, PivotShiftZ below the origin.
struct PivotSwing
{
    float twistC, twistS;
    float2 axis;
    float c, s;
    float shift;

    float3 twist(float3 x) { return float3(twistC * x.x - twistS * x.y, twistC * x.y + twistS * x.x, x.z); }

    /// x and y turned about the axis (it has no z).
    float2 turnXY(float3 twisted)
    {
        float along = dot(twisted, float3(axis, 0.0));
        return float2(((axis.y * twisted.z) * s + c * twisted.x) + (along * axis.x) * (1.0 - c),
                      (c * twisted.y - (axis.x * twisted.z) * s) + (along * axis.y) * (1.0 - c));
    }
    float crossZ(float3 twisted) { return twisted.y * axis.x - twisted.x * axis.y; }

    /// The position about the pivot, turned and set back.
    float3 position(float3 objectPos)
    {
        float3 twisted = twist(float3(objectPos.xy, shift + objectPos.z));
        return float3(turnXY(twisted), (c * twisted.z - shift) + s * crossZ(twisted));
    }
    float3 normal(float3 objectNormal)
    {
        float3 twisted = twist(objectNormal);
        return float3(turnXY(twisted), s * crossZ(twisted) + c * twisted.z);
    }
};

[ForceInline]
PivotSwing pivotSwing(VertexIn v, float3 position)
{
    float now = scene::time();
    LocalWind wind = instanceWind(v);
    float shift = mat(VertAnimPivotShiftZ);
    float spin = mat(VertAnimWindNoiseSpeed) * now;
    float gust = pow(wind.strength, mat(VertAnimWindInterpolationCurve));
    float phase = abs(shift + position.z) * mat(VertAnimPivotSwingDistanceLag) + v.texcoord16().w;
    float scroll = mad(gust, kSwingScroll, 0.0);
    float size = mat(VertAnimWindNoiseSize);
    float noise = vertex::noiseMap.SampleLevel(d4Sampler0, float2(mad(scroll * sin(spin), size, phase),
                                                       mad(scroll * cos(spin), size, phase)), 0.0).x;
    float twist = (mat(VertAnimPivotSwingTwistStrength) * (gust + 1.0)) * sin(now * mat(VertAnimPivotSwingTwistSpeed));
    float3 dir = normalize(wind.dir);
    float tilt = mat(VertAnimPivotSwingAxisVariation) * noise;
    float swing = mad(now, mat(VertAnimPivotSwingSpeed) * (phase * kSwingStaggerSpeed + 1.0), phase);
    float angle = mad(sin(swing), mad(phase, mat(VertAnimPivotSwingAmount) * gust, mat(VertAnimPivotSwingMin)),
                      mat(VertAnimPivotSwingPushMax) * gust) +
                  mat(VertAnimWindNoiseStrength) * noise;

    PivotSwing turn;
    turn.twistC = cos(twist);
    turn.twistS = sin(twist);
    float tiltCos = cos(tilt), tiltSin = sin(tilt);
    turn.axis = float2(tiltCos * dir.y + tiltSin * dir.x, tiltSin * dir.y - tiltCos * dir.x);
    turn.c = cos(angle);
    turn.s = sin(angle);
    turn.shift = shift;
    return turn;
}

/// The engine's sine past -pi..pi wrapping, its x^7 term spelled as the
/// buoyancy's graph has it.
float4 buoyancySin(float4 angle)
{
    float4 x = frac(angle * kInvTwoPi) * kTwoPi + -kPi;
    float4 x2 = x * x;
    float4 x3 = x2 * x;
    return ((x - x3 * 0.16666667) + (x2 * 0.008333334) * x3) - ((x2 * x2) * 0.0001984127) * x3; // formula
}

/// CBOther 38..40 [inferred: the shore's waves. 38.x the depth over which the
/// open water's swell fades in, 38.y and .z the surge's rate and height (39.z
/// its clock), 39.x and .y two breaker widths, 39.w and 40.xyz four breakers'
/// distances out].
float4 shoreRow(int row) { return gOther[38 + row]; }

/// One breaker at distance @p breakAt, for an object @p dist from the shore: its crest
/// (capped by @p cap) and its trough (scaled by @p fall), apart.
[ForceInline]
float2 breakerParts(float dist, float breakAt, float cap, float fall)
{
    float4 shore = shoreRow(1);
    float near = shore.x * kBreakerNear;
    float crest = (envSmooth(((near + dist) - breakAt) / near) - envSmooth((dist - breakAt) / (shore.x * kBreakerCrestSpan))) *
                  min(powExp2(breakAt, 0.5), cap);
    float trough = (envSmooth(((shore.y * kTroughReach + dist) - breakAt) / (shore.y * kTroughSpan)) -
                    envSmooth(((shore.y + dist) - breakAt) / shore.y)) * fall;
    return float2(crest, trough);
}

/// The breaker's crest less its trough.
[ForceInline]
float breaker(float dist, float breakAt, float cap, float fall)
{
    float2 parts = breakerParts(dist, breakAt, cap, fall);
    return parts.x - parts.y;
}

/// The hatred dissolve's emissive multiplier and flicker, worked per object:
/// each blends from its near value to its far one by the object's distance
/// from the player, the flicker running at the distanced speed far away.
float2 hatredFlicker()
{
    float now = scene::time();
    float3x4 world = draw::world();
    float3 origin = float3(world[0].w, world[1].w, world[2].w);
    float far = now * mat(EnvFlickerDistancedSpeedFinalMult);
    float near = now * mat(EnvFlickerSpeedFinalMult);
    float offset = dot(origin, float3(1.0, 1.0, 1.0)) * mat(EnvFlickerPositionalOffsetMult);
    float farWaves = (sin(mat(EnvFlickerSpeed) * far) + sin(offset + mat(EnvFlickerSpeed2) * far)) * kFlickerWaveDepth + 0.5;
    float nearWaves = (sin(mat(EnvFlickerSpeed) * near) + sin(mat(EnvFlickerSpeed2) * near + offset)) * kFlickerWaveDepth + 0.5;
    float distance = saturate(envLength(origin - scene::playerPosition()) / mat(EnvEmissiveMultiplier2Distance));
    return float2(lerp(mat(EnvEmissiveMultiplier), mat(EnvEmissiveMultiplier2), distance),
                  lerp(nearWaves, farWaves, distance));
}

/// The flutter's noise (texture 97) at a level's @p phase, scrolled by the gust.
[ForceInline]
float flutterNoise(float2 scroll, float size, float phase)
{
    return vertex::noiseMap.SampleLevel(d4Sampler0, float2(mad(scroll.x, size, phase), mad(scroll.y, size, phase)), 0.0).x;
}
} // namespace diablo4::vertex

// ---- banners -------------------------------------------------------------------

/// The banners' flutter (`*_vertanim_banner_alphatest*`): a sine travelling up
/// the cloth, which the wind swells, and the noise (texture 97 through
/// transform 2) scrolling with time, push it along the flutter direction (or
/// each vertex's normal); the vertex colour's alpha masks both.
public struct VertexBanner : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float wind = vertex::instanceWind(v).strength;
        float phase = (mat(RandomRange) * v.texcoord16().w + position.z) + (mat(VertAnimSpeed) * 0.5) * scene::time();
        float scroll = phase * vertex::kBannerScroll;
        float noise = vertex::noiseMap.SampleLevel(d4Sampler0, uvTransform(2, float2(scroll + position.y, scroll + position.z)), 0.0).x - 0.5;
        float wave = sin(mat(VertAnimFlutterWaveLength) * ((position.z + position.y) + phase));
        float3 dir = matOn(VertexAnimationUseVertNormal) ? v.normal().xyz
                                                              : normalize(mat(VertAnimFlutterWaveDirection).xyz);
        float gust = (mat(VertAnimWindMultiplier) - 1.0) * powExp2(wind, vertex::kBannerGustPower) + 1.0;
        float alpha = v.color0().w;
        float amount = (mat(VertAnimNoiseIntensity) * (noise + mat(VertAnimTextureBasedWaveBias))) * alpha +
                       ((gust * alpha) * mat(VertAnimWaveAmp)) * (wave + mat(VertAnimWaveBias));
        position = amount * dir + position;
    }
};

/// The banners' sets: uv0 raw, the instance's TEXCOORD16, transforms 0 to 3
/// on uv0, 1 and 3 on uv1, then 4.. on uv0; the glowing permutation's flicker
/// seed (the instance's position summed) at TEXCOORD14.
public struct BannerUvs<let kCount : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(vertex::uvPair(0, 1, uv0));
        o.setTexcoord10(vertex::uvPair(2, 3, uv0));
        o.setTexcoord11(vertex::uvPair(1, 3, uv1));
        vertex::envUv0Pairs(o, uv0, 4, kCount, 12);
        o.setTexcoord14(float4(dot(InstanceOrigin.origin(v), float3(1.0, 1.0, 1.0)), 0.0, 0.0, 0.0));
    }
};

/// The blue-noise banners' sets: the instance's TEXCOORD16, transforms 0 to 3
/// on uv0, 3 and 1 on uv1, then 4.. on uv0.
public struct BannerBlueNoiseUvs<let kCount : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.texcoord16());
        o.setTexcoord8(vertex::uvPair(0, 1, uv0));
        o.setTexcoord9(vertex::uvPair(2, 3, uv0));
        o.setTexcoord10(vertex::uvPair(3, 1, uv1));
        vertex::envUv0Pairs(o, uv0, 4, kCount, 11);
    }
};

// ---- world pivot swing -----------------------------------------------------------

public struct VertexWorldPivotSwing : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        vertex::PivotSwing swing = vertex::pivotSwing(v, position);
        normal = swing.normal(normal);
        position = swing.position(position);
    }
};

/// Both raw UV sets, the instance's TEXCOORD16, and at TEXCOORD10 the swung
/// height and the pivot's (the pixel half hides what swings below it). The
/// swing is the animation step's own, worked again.
public struct PivotSwingUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        UvSetsRaw.vertex(v, o);
        o.setTexcoord9(v.texcoord16());
        float3 p = v.position().xyz;
        vertex::PivotSwing swing = vertex::pivotSwing(v, p);
        o.setTexcoord10(float4(swing.position(p).z, -swing.shift, 0.0, 0.0));
    }
};

// ---- buoyancy --------------------------------------------------------------------

/// `scene_def_gbuff_basic_vertexAnim_buoyancy`: the piece rocks (Rotation,
/// each instance at its own time) and rides the water: the pass's four waves
/// (CBOther 30..35) at its origin, fading out toward the shore, where the
/// breakers and the surge lift it instead. The vertex colour's alpha, to
/// Power, weighs both. With EnvStaticUseWorldUp it rocks about x and rises
/// along the world's z; else about y, with x taking the position's y.
public struct VertexBuoyancy : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float mask = pow(v.color0().w, mat(Power));
        float angle = (mat(Rotation) * mask) * cos(mad(mat(RandomRange), v.texcoord16().w, scene::time()));
        float sinA = sin(angle), cosA = cos(angle);

        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float4x4 view = scene::view();
        float4 originView = float4(vertex::composeRow(view[0], row0, row1, row2).w, vertex::composeRow(view[1], row0, row1, row2).w,
                                   vertex::composeRow(view[2], row0, row1, row2).w, vertex::composeRow(view[3], row0, row1, row2).w);
        float2 origin = mul(scene::inverseView(), originView).xy;
        env::WaterWaves waves = env::waterWaves();
        float swell = dot(clamp(waves.steepness, 0.0, 1.0) * waves.amplitude *
                              vertex::buoyancySin(waves.phase + kPi +
                                            (waves.dirX * origin.x + waves.dirY * origin.y) * waves.wavenumber),
                          float4(1.0, 1.0, 1.0, 1.0));

        float dist = mat(EnvDistanceToTerrain);
        float4 shore0 = vertex::shoreRow(0), shore1 = vertex::shoreRow(1), shore2 = vertex::shoreRow(2);
        float open = powExp2(1.0 - saturate((shore0.x * 0.5 - dist) / shore0.x), vertex::kShoreOpenPower);
        float surge = shore0.z * sin(shore0.y * shore1.z) - shore0.z;
        float fall = 1.0 - powExp2(saturate(dist), vertex::kShoreFallPower) * 0.5;
        float cap = powExp2(saturate(dist * vertex::kShoreCapScale), vertex::kShoreCapPower);
        float breakers = ((vertex::breaker(dist, shore1.w, cap, fall) + vertex::breaker(dist, shore2.x, cap, fall)) +
                          vertex::breaker(dist, shore2.y, cap, fall)) +
                         vertex::breaker(dist, shore2.z, cap, fall);
        float shore = breakers * (1.0 - open);
        float lift = dot(float2(swell * mat(WaveMultiplier),
                                (shore < 0.0 ? 0.5 : vertex::kShoreCrestShare) * shore + (1.0 - open) * surge),
                         float2(open, mat(ShoreWaveMultiplier)));

        if (matOn(EnvStaticUseWorldUp))
        {
            float3 turned = float3(position.x, dot(position.yz, float2(cosA, -sinA)), dot(position.yz, float2(sinA, cosA)));
            float3 world = float3(vertex::applyRow(row0, turned), vertex::applyRow(row1, turned), mad(mask, lift, vertex::applyRow(row2, turned)));
            position = mul(world - float3(row0.w, row1.w, row2.w),
                    float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz));
        }
        else
        {
            position = float3(position.y, dot(position.xz, float2(cosA, sinA)), mad(mask, lift, dot(position.xz, float2(-sinA, cosA))));
        }
    }
};

/// The instance's TEXCOORD16, then BasicUvs' sets.
public struct BuoyancyUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.texcoord16());
        o.setTexcoord8(vertex::uvPair(0, uv0, 1, uv1));
        o.setTexcoord9(vertex::uvPair(0, uv1, 2, uv0));
    }
};

// ---- hatred dissolve ---------------------------------------------------------------

/// `prop_def_gbuff_hatred_dissolve`: three sines of the position (each at a
/// rate VertAnimVariety spreads) and their sines again push the surface along
/// its normal, its amplitude blending toward the distanced one by the vertex's
/// distance from the player; then a magnet pulls the vertex toward the player,
/// wobbling, and less as it nears its reach. The vertex colour masks the push
/// (alpha) and the pull (green), and offsets the wobble (blue).
public struct VertexHatredDissolve : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float now = scene::time();
        float variety = mat(VertAnimVariety);
        float3 rate = variety * vertex::kWindRateSpread + vertex::kWindRateBase;
        float3 phase = ((rate * now) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 waves = sin(mat(VertAnimNoiseFrequency) * (actor::animSeed() * variety + position) + phase);
        float3 waves2 = sin(waves * vertex::kWindHarmonics);
        float3x4 world = draw::world();
        float3 fromPlayer = (float3(world[0].w, world[1].w, world[2].w) - scene::playerPosition()) + mul((float3x3)world, position);
        float near = saturate(vertex::envLength(fromPlayer) / mat(VertAnimNoiseAmplProximityDistance));
        float amplitude = matOn(VertAnimNoiseAmplProximity) ?
            lerp(mat(VertAnimNoiseAmpl), mat(VertAnimNoiseAmplDistanced), near) : mat(VertAnimNoiseAmpl);
        float noise = vertex::windNoise(waves, waves2) + mat(VertAnimNoiseBias);
        position = ((normal * color.w) * (amplitude * noise)) + position;

        float wobbleVariety = mat(MagnetWobbleVariety);
        float wobble = (dot(position, float3(1.0, 1.0, 1.0)) * wobbleVariety + color.z) + actor::animSeed() * wobbleVariety;
        float pause = pow(abs(sin(mat(MagnetWobbleNoiseFrequency) * wobble + now * mat(MagnetWobbleSpeed))),
                          mat(MagnetWobbleNoisePause));
        float3 target = scene::playerPosition() + float3(mat(MagnetPlayerPosOffsetX), mat(MagnetPlayerPosOffsetY),
                                                    mat(MagnetPlayerPosOffsetZ));
        float3x4 toObject = draw::objectFromWorld();
        float3 pull = float3(vertex::applyRow(toObject[0], target), vertex::applyRow(toObject[1], target),
                             vertex::applyRow(toObject[2], target)) - position;
        float reach = vertex::envSmooth(vertex::envLength(pull) / mat(MagnetMaxDistance));
        float3 move = pull * ((mat(MagnetWobbleContribution) * color.y) * pause);
        position = (move + position) - reach * move;
    }
};

/// The object-space position, uv0 raw where the flow permutation reads it
/// (kFlow), transforms 0 on uv1 and 1 on uv0, 0 on uv0, then the flicker.
public struct HatredDissolveUvs<let kFlow : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.position());
        if (kFlow != 0)
            o.setTexcoord8(float4(uv0, 0.0, 0.0));
        int at = kFlow != 0 ? 10 : 9;
        o.setTexcoord(at, vertex::uvPair(0, uv1, 1, uv0));
        o.setTexcoord(at + 1, float4(uvTransform(0, uv0), 0.0, 0.0));
        o.setTexcoord(at + 2, float4(vertex::hatredFlicker(), 0.0, 0.0));
    }
};

// ---- the props' vertex rigs ----------------------------------------------------------

/// `prop_def_gbuff_basic_vertanim_vrig_flutter`: the rig's three levels
/// (texture 149, as vertex::vrigMove's) turn about one axis across the wind and the
/// top level's pivot, each by the noise (texture 97, scrolled by the gust
/// round its phase) times how squarely the wind meets the bind position (z
/// counted thrice), the lower levels by a half and 0.3 of it. The bind pose
/// moves alone: the skinning reaches the normal only.
public struct VertexRigFlutter : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 bind = v.position().xyz;
        vertex::LocalWind wind = vertex::localWind(mul(draw::objectFromWorldRotation(), scene::worldWind()));
        float rows = vertex::vrigRows();
        float rigU = v.texcoord1().x;
        float spin = mat(VertAnimWindNoiseSpeed) * scene::time();
        float gust = mad(pow(wind.strength, mat(VertAnimWindInterpolationCurve)), 2.0, 0.0);
        float2 scroll = float2(gust * sin(spin), gust * cos(spin));
        float size = mat(VertAnimWindNoiseSize);
        float strength = mat(VertAnimWindNoiseStrength);
        float3 dir = normalize(wind.dir);
        float facing = 1.0 - abs(dot(dir, normalize(float3(bind.x, bind.y, bind.z * vertex::kFlutterHeightScale))));

        float4 pivotA = vertex::vrigPivot(rigU, vertex::kRigLevel3Row, rows);
        float4 pivotB = vertex::vrigPivot(rigU, vertex::kRigLevel2Row, rows);
        float4 pivotC = vertex::vrigPivot(rigU, vertex::kRigLevel1Row, rows);
        float3 axis = normalize(cross(dir, normalize(pivotA.xyz)));
        vertex::AxisTurn turnA = vertex::axisTurn(pivotA.xyz, axis, (vertex::flutterNoise(scroll, size, pivotA.w) * strength) * facing);
        vertex::AxisTurn turnB = vertex::axisTurn(pivotB.xyz, axis, ((facing * 0.5) * strength) * vertex::flutterNoise(scroll, size, pivotB.w));
        vertex::AxisTurn turnC = vertex::axisTurn(pivotC.xyz, axis,
                                      ((facing * vertex::kFlutterLevel1Share) * strength) * vertex::flutterNoise(scroll, size, pivotC.w));

        float uv1y = v.texcoord1().y;
        float maskA = min(max(uv1y - 2.0, 0.0), 1.0);
        float maskB = min(max(uv1y - 1.0, 0.0), 1.0);
        float maskC = min(max(uv1y, 0.0), 1.0);
        position = turnC.move(turnB.move(turnA.move(bind, maskA), maskB), maskC);
        normal = turnC.turn(turnB.turn(turnA.turn(normal, maskA), maskB), maskC);
    }
};

/// The object-space position and uv1, then BlendDirUvs' sets from TEXCOORD9.
public struct RigFlutterUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(uv1, 0.0, 0.0));
        o.setTexcoord9(vertex::uvPair(0, uv0, 1, uv1));
        o.setTexcoord10(vertex::uvPair(0, uv1, 2, uv0));
        o.setTexcoord11(float4(uvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The object-space position, then both raw UV sets.
public struct PositionUvSetsRaw : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};
