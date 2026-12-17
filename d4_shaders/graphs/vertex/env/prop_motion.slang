// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex animations of P30's env_basic shaders (fork E), on the instanced
// and object roots.

#include "prelude.slangh"
__include "graphs/vertex/env/motion";

namespace diablo4::vertex
{
/// The banner flow's triangle bias (taken off, not added), and the fuzzy banner's loop
/// stagger per seed.
static const float kBannerTriangleBias = 0.25;
static const float kFuzzyLoopStagger = 500.0;
/// The flutter's seed per unit of uv1, and its sine's pi (the game's 3.14).
static const float kFlutterSeedScale = 0.01;
static const float kFlutterPi = 3.14;
/// The spinning props' noise: its rate against the turn and its depth.
static const float kSpinNoiseRate = 0.4756;
static const float kSpinNoiseDepth = 0.25;
/// A packed normal: two 5-bit halves of a 10-bit value, mapped to -2..2.
static const float kPackedNormalSteps = 32.0;
static const float kPackedNormalBits = 1024.0;
static const float kPackedNormalUnpack = asfloat(0x3E020821u);
/// The pivot sways' phase per unit of the pivot's hash, and of the axis's.
static const float kPivotHashScale = 5.0;
static const float kAxisHashScale = 10.0;
/// How sharply the triplanar tangent picks its lane.
static const float kTriplanarSharpness = 2.2;
/// Inarius' noise: the alpha's scale, the second and third reads' offsets, and its
/// contrast curve above (base and slope) and below (slope and base) a half.
static const float kInariusAlphaScale = 4.0;
static const float kInariusZOffsetU = 66.95;
static const float kInariusZOffsetV = 93.62;
static const float kInariusYOffsetU = 32.35;
static const float kInariusYOffsetV = 45.66;
static const float kInariusHighBase = asfloat(0x402DB6DAu);
static const float kInariusHighSlope = asfloat(0x3FDB6DB4u);
static const float kInariusLowSlope = asfloat(0x3F6C4EC4u);
static const float kInariusLowBase = asfloat(0x3F09D89Eu);
/// The sway's rate spread per seed, and its gain with height.
static const float kSwayRateSpread = 0.1;
static const float kSwayHeightGain = 10.0;
/// The force sim's push's gain.
static const float kForceSimGain = 200.0;
/// The floating props' bob per unit of distance, and their lean's gain.
static const float kBobPhaseScale = 12.34567;
static const float kLeanGain = 0.01;

/// The clock a step runs on: last frame's where the root moves last frame's pose.
float stepTime(bool last) { return last ? lastFrameTime() : scene::time(); }

[ForceInline]
float noiseHash(float seed) { return frac(sin(seed) * 43758.547); } // formula

// The value noise's lattice: a cell's index is x + 57 y + 113 z.
static const float kNoiseStrideY = 57.0;
static const float kNoiseStrideZ = 113.0;

/// The value noise's cell at @p index: its eight corners' hashes blended by @p fade, along
/// x, then y, then z.
[ForceInline]
float valueNoiseCell(float index, float3 fade)
{
    float y = kNoiseStrideY, z = kNoiseStrideZ, yz = kNoiseStrideY + kNoiseStrideZ;
    float xY1Z1 = (noiseHash(index + (yz + 1.0)) - noiseHash(index + yz)) * fade.x + noiseHash(index + yz);
    float xY0Z1 = (noiseHash(index + (z + 1.0)) - noiseHash(index + z)) * fade.x + noiseHash(index + z);
    float xyZ1 = (xY1Z1 - xY0Z1) * fade.y + xY0Z1;
    float xY1Z0 = (noiseHash(index + (y + 1.0)) - noiseHash(index + y)) * fade.x + noiseHash(index + y);
    float xY0Z0 = (noiseHash(index + 1.0) - noiseHash(index)) * fade.x + noiseHash(index);
    float xyZ0 = (xY1Z0 - xY0Z0) * fade.y + xY0Z0;
    return fade.z * (xyZ1 - xyZ0) + xyZ0;
}

/// A value noise: the corners' hashes blended by a smoothstep.
float valueNoise(float3 at)
{
    float3 cell = floor(at);
    float index = (cell.y * kNoiseStrideY + cell.x) + cell.z * kNoiseStrideZ;
    return valueNoiseCell(index, smoothCurve(frac(at)));
}

/// The props' banners (`prop_*_vertanim_banner_alphatest*`): texture 97 flows up
/// the cloth's span (the appearance's box, row 6 y..z [inferred]) in two
/// phases half a cycle apart, a triangle wave crossfading them; the noise and
/// the wave push along the material's direction (or the normal) and squash
/// the height, and the appearance's wind (row 4: xy now, zw last frame
/// [inferred]) blows the vertex (kWind; the blue-noise one has none); the
/// vertex colour's alpha masks all of it.
struct BannerFlow
{
    float amount;
    float z;
};

/// The flow at @p seed (a quarter of the piece's): how far along its direction
/// the vertex goes, and its height squashed; @p alpha masks both.
[ForceInline]
BannerFlow bannerFlow(float3 position, float alpha, float seed)
{
    float span = appearance::extentEnd() - appearance::extentStart();
    float half_ = span * 0.5;
    float2 at = abs(float2(half_ + position.y, half_ + position.z) / span);
    float2 uv = seed + at;
    float clock = scene::time() * (mat(VertAnimWaveSpeed) + seed);
    float early = frac(clock), late = frac(clock + 0.5);
    float2 far = mat(VertAnimWaveLength) * uv;
    float2 uvLate = late * -uv + far;
    float2 uvEarly = early * -uv + far;
    float tri = abs((early - 0.5) * 2.0);
    float sLate = vertex::noiseMap.SampleLevel(d4Sampler0, uvLate, 0.0).x;
    float sEarly = vertex::noiseMap.SampleLevel(d4Sampler0, uvEarly, 0.0).x;
    float waveA = mat(VertAnimWaveAmp) * alpha;
    float noiseA = mat(VertAnimNoiseIntensity) * alpha;
    float flow = (sLate - sEarly) * tri + sEarly;
    float wave = (tri * 0.5 - kBannerTriangleBias) + mat(VertAnimWaveBias);
    float noise = toSigned(flow);
    float squashA = 1.0 - waveA * kWaveFlatten;
    float squashB = 1.0 - noiseA * kNoiseFlatten;
    BannerFlow banner;
    banner.amount = noise * noiseA + wave * waveA;
    banner.z = (squashA * position.z) * squashB;
    return banner;
}

[ForceInline]
void fuzzyBanner(VertexIn v, float seed, inout float3 position, float3 normal)
{
    BannerFlow banner = bannerFlow(position, v.color0().w, seed * kWaveSeedScale);
    float duration = mat(VertAnimLoopDuration);
    float loop = saturate(fmod(scene::time() + seed * kFuzzyLoopStagger, duration) / duration);
    float top = mat(VertAnimLoopPeak) + mat(VertAnimLoopPeakWidth);
    float down = saturate((loop - top) / (1.0 - top));
    float up = saturate(loop / (mat(VertAnimLoopPeak) - mat(VertAnimLoopPeakWidth)));
    float swell = pow(smoothCurve(up) - smoothCurve(down), mat(VertAnimLoopPeakContrast));
    float3 dir = matOn(VertexAnimationUseVertNormal) ? normal : normalize(toSigned(mat(LocalDirectionXyz).xyz));
    position = dir * (swell * banner.amount) + float3(position.xy, banner.z);
}

/// valueNoise along the diagonal (x = y = z = @p diag): the cell's index is 171 a step.
float valueNoiseDiagonal(float diag)
{
    float fade = smoothCurve(frac(diag));
    return valueNoiseCell(floor(diag) * (1.0 + kNoiseStrideY + kNoiseStrideZ), float3(fade, fade, fade));
}

/// Transform @p transform on the UV set @p set picks (0 uv0, 1 uv1, else none).
[ForceInline]
float2 switchedUv(VertexIn v, float set, int transform)
{
    if (set == UvSet.First)
        return uvTransform(transform, v.texcoord0().xy);
    if (set == UvSet.Second)
        return uvTransform(transform, v.texcoord1().xy);
    return float2(0.0, 0.0);
}

/// @p vec turned about z by (@p sinA, @p cosA), as much as @p amount says.
[ForceInline]
float3 turnZ(float3 vec, float sinA, float cosA, float amount)
{
    return float3(((-vec.x - sinA * vec.y) + cosA * vec.x) * amount + vec.x,
                  ((sinA * vec.x - vec.y) + cosA * vec.y) * amount + vec.y, vec.z);
}
} // namespace diablo4::vertex

// ---- the colour-pivot swing ------------------------------------------------------

/// Where a swing takes its wind (in the vertex's space), its phase's seed and its up.
public interface IColorSwingFrame
{
    static float3 wind(VertexIn v);
    static float seed(VertexIn v);
    static float3 up(VertexIn v);
}

/// The scene pieces: the instance's normal matrix, its TEXCOORD16.w, its third row.
public struct ColorSwingInstance : IColorSwingFrame
{
    public static float3 wind(VertexIn v)
    {
        return mul(scene::worldWind(), float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz));
    }
    public static float seed(VertexIn v) { return v.texcoord16().w; }
    public static float3 up(VertexIn v) { return v.texcoord15().xyz; }
};

/// The props: the world into the object's space, the actor's seed.
public struct ColorSwingObject : IColorSwingFrame
{
    public static float3 wind(VertexIn v) { return mul(draw::objectFromWorldRotation(), scene::worldWind()); }
    public static float seed(VertexIn v) { return actor::animSeed(); }
    public static float3 up(VertexIn v) { return float3(0.0, 0.0, 1.0); }
};

/// `*_vertanim_pivotswing_*`: the world pivot swing's turn (vertex::PivotSwing), about
/// a pivot each vertex carries in its colour (rgb to -1..1, over
/// VertAnimPivotEffectScale) and at a phase its alpha adds to the seed. The
/// vertex moves as its pivot does; an alpha of 0 holds it. The banner
/// (kFlutter) then flutters it along the wind, bent toward the up as the wind
/// meets VertAnimLengthVector square, by a second noise along uv1.
public struct VertexColorPivotSwing<F : IColorSwingFrame, let kFlutter : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float now = vertex::stepTime(last);
        float4 color = v.color0();
        vertex::LocalWind wind = vertex::localWind(F.wind(v));
        float spin = mat(VertAnimWindNoiseSpeed) * now;
        float gust = pow(wind.strength, mat(VertAnimWindInterpolationCurve));
        float phase = color.w + F.seed(v);
        float scroll = mad(gust, vertex::kSwingScroll, 0.0);
        float size = mat(VertAnimWindNoiseSize);
        float noise = vertex::noiseMap.SampleLevel(d4Sampler0, float2(mad(scroll * sin(spin), size, phase),
                                                           mad(scroll * cos(spin), size, phase)), 0.0).x;
        float twist = (mat(VertAnimPivotSwingTwistStrength) * (gust + 1.0)) * sin(now * mat(VertAnimPivotSwingTwistSpeed));
        float3 dir = normalize(wind.dir);
        float tilt = mat(VertAnimPivotSwingAxisVariation) * noise;
        float swing = mad(now, mat(VertAnimPivotSwingSpeed) * (phase * vertex::kSwingStaggerSpeed + 1.0), phase);
        float angle = mad(sin(swing), mad(phase, mat(VertAnimPivotSwingAmount) * gust, mat(VertAnimPivotSwingMin)),
                          mat(VertAnimPivotSwingPushMax) * gust) +
                      mat(VertAnimWindNoiseStrength) * noise;
        float3 pivot = float3(mad(color.x, 2.0, -1.0), mad(color.y, 2.0, -1.0), mad(color.z, 2.0, -1.0)) /
                       mat(VertAnimPivotEffectScale);

        vertex::PivotSwing turn;
        turn.twistC = cos(twist);
        turn.twistS = sin(twist);
        float tiltCos = cos(tilt), tiltSin = sin(tilt);
        turn.axis = float2(tiltCos * dir.y + tiltSin * dir.x, tiltSin * dir.y - tiltCos * dir.x);
        turn.c = cos(angle);
        turn.s = sin(angle);
        float3 twisted = turn.twist(pivot);
        float along = dot(twisted, float3(turn.axis, 0.0));
        float3 moved = float3((((position.x - pivot.x) + turn.c * twisted.x) + (turn.axis.y * twisted.z) * turn.s) +
                                  (along * turn.axis.x) * (1.0 - turn.c),
                              (((position.y - pivot.y) + turn.c * twisted.y) - (turn.axis.x * twisted.z) * turn.s) +
                                  (along * turn.axis.y) * (1.0 - turn.c),
                              ((position.z - pivot.z) + turn.c * twisted.z) + turn.s * turn.crossZ(twisted));
        position = color.w > 0.0 ? moved : position;

        if (kFlutter != 0)
        {
            float bend = mat(VertAnimWindFlutterSwitch);
            float facing = abs(dot(dir, normalize(mat(VertAnimLengthVector).xyz)));
            float mix = max(facing - bend, 0.0) * (1.0 / (1.0 - bend));
            float2 base = v.texcoord1().xy * vertex::kFlutterSeedScale + F.seed(v);
            float flutterScroll = mad(gust, 0.5, 0.0);
            float flutterNoise = vertex::noiseMap.SampleLevel(d4Sampler0, float2(mad(flutterScroll * sin(spin), size, base.x),
                                                                      mad(flutterScroll * cos(spin), size, base.y)),
                                                   0.0).x;
            float amount = (flutterNoise * mat(VertAnimWindNoiseStrength)) * sin(v.texcoord1().y * vertex::kFlutterPi);
            position = mad(mix * (F.up(v) - dir) + dir, amount, position);
        }
    }
};

// ---- the props' wobble -------------------------------------------------------------

/// VertexWobble with its phase from F's seed (the props': the actor's).
public struct VertexWobbleSeeded<F : IColorSwingFrame> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float phase = mat(RandomRange) * F.seed(v);
        float angle = cos(mad(scene::time(), mat(EnvRotationSpeed), phase)) * mat(Rotation);
        float bob = sin(mad(scene::time(), mat(EnvVerticalSpeed), phase)) * mat(EnvVertexOffsetUpMultiplier);
        float sinA = sin(angle), cosA = cos(angle);
        float2 xz = float2(dot(position.xz, float2(cosA, sinA)), dot(position.xz, float2(-sinA, cosA)));
        float2 yz = float2(dot(position.yz, float2(cosA, -sinA)), dot(position.yz, float2(sinA, cosA)));
        bool worldUp = matOn(EnvStaticUseWorldUp);
        position = float3(worldUp ? position.x : position.y, worldUp ? yz.x : xz.x, bob + (worldUp ? yz.y : xz.y));
    }
};

// ---- the turn about z ------------------------------------------------------------------

/// `*_vertanim_rotate_z*`: the piece turns about its z at EnvRotationSpeed, as
/// much as the vertex colour's alpha says. The windy one (kWind) is then pushed
/// along its turned normal by a travelling noise, the colour's red to
/// EnvWindNoiseMaskContrast masking it, harder where the gusting wind meets the
/// normal. The tangent turns too (RotateZTangentUvs).
public struct VertexRotateZ<let kWind : int> : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float angle = scene::time() * mat(EnvRotationSpeed);
        float sinA = sin(angle), cosA = cos(angle);
        float amount = v.color0().w;
        float3 turned = vertex::turnZ(position, sinA, cosA, amount);
        if (kWind == 0)
        {
            position = turned;
            normal = vertex::turnZ(normal, sinA, cosA, amount);
            return;
        }
        float3 turnedN = float3(cosA * normal.x - sinA * normal.y, cosA * normal.y + sinA * normal.x, normal.z);
        float run = scene::time() * mat(EnvWindNoiseSpeed);
        float noise = (sin(run * vertex::kSpinNoiseRate + turned.x) * vertex::kSpinNoiseDepth) * cos(run + position.z) + 0.5;
        float2 gust = scene::windGust();
        float3 wind = mul(scene::worldWind(), float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz)) *
                      (cos(gust.y) * gust.x + 1.0);
        float strength = (mat(EnvWindStrength) * noise) * pow(v.color0().x, mat(EnvWindNoiseMaskContrast));
        float lean = (1.0 - mat(EnvWindDirInfluenceMin)) * saturate(dot(wind, turnedN)) + mat(EnvWindDirInfluenceMin);
        float push = ((lean * strength - strength) * mat(EnvWindDirInfluence)) + strength;
        position = float3(push * turnedN.x + turned.x, turned.y + push * turnedN.y, push * turnedN.z + position.z);
        normal = float3((turnedN.x - normal.x) * amount + normal.x, (turnedN.y - normal.y) * amount + normal.y, normal.z);
    }
};

/// G's sets, then the tangent turned as VertexRotateZ turns the vertex (the
/// root passes it on unturned): the root's frame, worked again.
public struct RotateZTangentUvs<G : vertex::IGraph, F : vertex::INormalFrame> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float4x4 view = scene::view();
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float3x3 frame = F.frame(v, float3x3(vertex::composeRow(view[0], row0, row1, row2).xyz,
                                             vertex::composeRow(view[1], row0, row1, row2).xyz,
                                             vertex::composeRow(view[2], row0, row1, row2).xyz));
        float angle = scene::time() * mat(EnvRotationSpeed);
        float4 t = v.tangent();
        o.setTexcoord2(vertex::tangentOut(mul(frame, vertex::turnZ(t.xyz, sin(angle), cos(angle), v.color0().w)), t.w));
    }
};

/// A's step, then B's (the BelialFade banner: the flutter, then the collapse).
public struct VertexAnimThen<A : vertex::IAnim, B : vertex::IAnim> : vertex::IAnim
{
    public override static bool lastPose() { return A.lastPose() && B.lastPose(); }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        A.displace(v, last, position, normal);
        B.displace(v, last, position, normal);
    }
};

// ---- breathing -------------------------------------------------------------------------

/// `prop_def_gbuff_basic_vertanim_breathing`: the scene's VertexBreathing, each
/// object's phase and strength from its own world rows (CBCommon 2..4).
public struct VertexPropBreathing : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x4 world = draw::world();
        float3 origin = float3(world[0].w + world[0].z, world[1].w + world[1].z, world[2].w + world[2].z);
        float far = vertex::envLength(scene::playerPosition() - origin) < mat(EnvPlayerDistance) ? 0.0 : 1.0;
        float seed = dot(origin, float3(vertex::kInstanceNoiseWeight, vertex::kInstanceNoiseWeight, vertex::kInstanceNoiseWeight));
        float3 fromCentre = position - float3(mat(EnvBreathingCenterX), mat(EnvBreathingCenterY), mat(EnvBreathingCenterZ));
        float speed = (mat(EnvSpeedBase) - mat(EnvSpeedWhenPlayerNear)) * far + mat(EnvSpeedWhenPlayerNear);
        float breath = sin(speed * (scene::time() + seed * vertex::kBreathPhaseScale)) * 0.5 + 0.5;
        float mask = 1.0 - vertex::envSmooth((sqrt(dot(fromCentre, fromCentre)) - mat(SphereMaskRadius)) / mat(SphereMaskSoftness));
        float depth = (mat(EnvBreathingStrengthMax) - mat(EnvBreathingStrengthMin)) * saturate(seed) +
                      mat(EnvBreathingStrengthMin);
        position = normalize(fromCentre) * (((mask * v.color0().w) * breath) * depth) + position;
    }
};

/// VertexWindNoise on a scene piece: the world comes into the piece through
/// the instance's rows rather than the object's.
public struct VertexWindNoiseInstanced<let kNoise4 : int, let kNoise3 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x3 rows = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == OffsetSpace.Object ? offset : mul(offset, rows);
        float2 wind = normalize(mul(scene::worldWind(), rows) + vertex::kWindNudge).xy * mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);

        float mode = mat(VertexMoveDirection);
        float3 dir = mode == MoveDirection.Normal ? normal
                   : mode == MoveDirection.Tangent ? v.tangent().xyz
                   : mode == MoveDirection.VertexColor ? v.color0().xyz * 2.0 - 1.0
                   : normal;
        float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = matOn(VertexNormalClampMinTo0VertexAnim) ? float3(0.0, 0.0, 0.0) : centre - reach;

        float noise = saturate((vertex::noise4Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               vertex::noise3Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = vertex::maskMap.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        position = (((centre + reach) - low) * noise + low) * mask + position;
        VertexPulse.displace(v, last, position, normal);
    }
};

/// The `_ws_vertex_noise` graph: VertexWindNoise, or, where IGC_Use_Positional_Offset_Noise
/// is set, a bloat along the normal and a push by three octaves of a value noise drifting
/// through the world (or the object, offset by the seed).
public struct VertexWsNoise<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x4 world = draw::world();
        float3 turned = mul(float3x3(world[0].xyz, world[1].xyz, world[2].xyz), position);
        float3 inWorld = turned + float3(world[0].w, world[1].w, world[2].w);
        float3 local = mul(draw::objectFromWorldRotation(), turned) + actor::animSeed();
        float3 drift = mat(Speed) * float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float3 noiseAt = (matOn(EnvStaticUseLocalPosition) ? local : inWorld) * mat(NoiseScale) + drift * scene::time();
        float3 noise = float3(vertex::valueNoise(noiseAt), vertex::valueNoise(noiseAt * mat(NoiseScaleMultiplierY)),
                              vertex::valueNoise(noiseAt * mat(NoiseScaleMultiplierZ)));
        float bloat = mat(VertexBloatAmount);
        float amount = (bloat * dot(noise, float3(vertex::kInstanceNoiseWeight, vertex::kInstanceNoiseWeight, vertex::kInstanceNoiseWeight)) - bloat) * mat(NoiseBloatInfluence) + bloat;
        float3 pushed = (normal * amount + position) + mat(VertexOffsetStrength) * toSigned(noise);
        float3 blown = position;
        VertexWindNoise<F, kNoise4, kNoise3, kMask>.displace(v, last, blown, normal);
        position = matOn(IGCUsePositionalOffsetNoise) ? pushed : blown;
    }
};

public struct VertexPropBannerAt<let kWind : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float alpha = v.color0().w;
        vertex::BannerFlow banner = vertex::bannerFlow(position, alpha, actor::animSeed() * vertex::kWaveSeedScale);
        float amount = banner.amount, z = banner.z;
        float3 dir = matOn(VertexAnimationUseVertNormal) ? normal : normalize(toSigned(mat(LocalDirectionXyz).xyz));
        if (kWind == 0)
        {
            position = amount * dir + float3(position.xy, z);
            return;
        }
        float2 wind = last ? appearance::lastWind() : appearance::wind();
        float3x3 toObject = draw::objectFromWorldRotation();
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        position = (amount * dir + float3(position.xy, z)) + blow * alpha;
    }
};

public struct VertexPropBanner : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        VertexPropBannerAt<1>.displace(v, last, position, normal);
    }
};

/// The `_va_sub` props: SubObjectPose's pieces with the turn conjugated, the
/// turn read from texture 13 and the move from texture 11, the boxes scalars;
/// last frame's row is CBAppearance 7.x [inferred].
public struct SubObjectScalarPose : vertex::IObjectPose
{
    static float2 uv(VertexIn v, bool last)
    {
        return float2(v.texcoord1().x, (last ? appearance::lastAnimTime() : appearance::animTime()) + v.texcoord1().y);
    }

    static float4 turn(VertexIn v, bool last)
    {
        float4 quat = normalize(toSigned(vertex::subTurnMap.SampleLevel(d4Sampler0, uv(v, last), 0.0)));
        return float4(-quat.y, -quat.x, -quat.z, quat.w);
    }

    static float3 delta(float4 quat, float3 vec) { return cross(quat.xyz, cross(quat.xyz, vec) + quat.w * vec) * 2.0; }

    static float3 at(VertexIn v, bool last)
    {
        float3 pos = v.position().xyz;
        float3 local = (pos - mat(BBOXMin)) - (mat(BBOXMax) - mat(BBOXMin)) * v.color0().yxz;
        float3 move = vertex::subMoveMap.SampleLevel(d4Sampler0, uv(v, last), 0.0).yxz * (mat(BBOXMax1) - mat(BBOXMin1));
        return ((mat(BBOXMin1) + pos) + move) + delta(turn(v, last), local);
    }

    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        position = at(v, false);
        float3 restNormal = v.normal().xyz;
        normal = normalize(delta(turn(v, false), restNormal) + restNormal);
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        float3 t = v.tangent().xyz;
        return vertex::tangentOut(mul(normalMatrix, normalize(delta(turn(v, false), t) + t)), v.tangent().w);
    }

    public override static float3 lastPosition(VertexIn v, float3 position) { return at(v, true); }
};

/// `prop_def_gbuff_multimat_va_sub`: SubObjectScalarPose's pieces with the turn
/// and the move as the textures hold them (xyz), both boxes one corner
/// (vertAnim_min) and one size (vertAnim_scale); last frame is this frame's.
public struct SubObjectUnitPose : vertex::IObjectPose
{
    static float2 uv(VertexIn v) { return float2(v.texcoord1().x, appearance::animTime() + v.texcoord1().y); }

    static float4 turn(VertexIn v) { return normalize(toSigned(vertex::subTurnMap.SampleLevel(d4Sampler0, uv(v), 0.0))); }

    static float3 delta(float4 quat, float3 vec) { return cross(quat.xyz, cross(quat.xyz, vec) + quat.w * vec) * 2.0; }

    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        float4 quat = turn(v);
        float3 pos = v.position().xyz;
        float3 local = (pos - mat(VertAnimMin)) - mat(VertAnimScale) * v.color0().yxz;
        float3 move = vertex::subMoveMap.SampleLevel(d4Sampler0, uv(v), 0.0).xyz * mat(VertAnimScale);
        position = ((mat(VertAnimMin) + pos) + move) + delta(quat, local);
        float3 restNormal = v.normal().xyz;
        normal = normalize(delta(quat, restNormal) + restNormal);
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        float3 t = v.tangent().xyz;
        return vertex::tangentOut(mul(normalMatrix, normalize(delta(turn(v), t) + t)), v.tangent().w);
    }

};

/// `prop_def_gbuff_basic_blendshape`: texture 149 holds the shape's offsets and
/// texture 150 its normals (zxy), read at uv1, both blended in by the factor.
public struct VertexBlendshape : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 uv = v.texcoord1().xy;
        float weight = mat(BlendshapeBlendFactor);
        float3 bent = weight * (vertex::shapeNormalMap.SampleLevel(d4Sampler0, uv, 0.0).zxy - normal) + normal;
        normal = matOn(EnableBlendshapeNormalFromHoudini) ? normalize(bent) : normal;
        position = vertex::shapeOffsetMap.SampleLevel(d4Sampler1, uv, 0.0).xyz * weight + position;
    }
};

/// `IGC_actor_blood_mbVAT`: VfxSimulationPose without its step texture, so last
/// frame's position is this frame's.
public struct SimulationPoseHeld : vertex::IObjectPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal) { VfxSimulationPose.pose(v, position, normal); }
    public static float4 tangent(VertexIn v, float3x3 normalMatrix) { return VfxSimulationPose.tangent(v, normalMatrix); }
};

/// `IGC_actor_blood_mbVAT3`: a Houdini VAT read through a lookup. Texture 97,
/// at the vertex's texel (uv0 in the frame's band, one frame, no frame skip),
/// holds where in texture 149 the vertex sits (two lanes a coordinate);
/// texture 149 holds the position ×100 and the normal (two 5-bit halves), both
/// yxz, the normal brought into the world first. Last frame's is this frame's.
public struct VatLookupPose : vertex::IObjectPose
{
    /// Where in texture 149 the vertex sits.
    public static float2 lookup(VertexIn v)
    {
        vat::Layout layout = vat::layout();
        float rate = vat::kFramesPerSecond / (layout.frames - vat::kFrameMargin);
        float at = min((appearance::age() * rate) * mat(VertAnimVATPlaybackSpeed) + mat(VertAnimVATStartFrame) / layout.frames,
                       mat(VertAnimVATEndFrame) / layout.frames);
        float played = matOn(VertAnimVATUseLoopingPlayback) ? at : min(max(at, vat::kPlayheadFirst), vat::kPlayheadLast);
        float frame = matOn(VertAnimVATUseAutoPlayback) ? floor(frac(played) * layout.frames)
                                                             : floor(min(mat(VertAnimVATStartFrame), layout.frames));
        float2 uv0 = v.texcoord0().xy;
        float2 uv = float2(layout.width * uv0.x,
                           (((1.0 / layout.frames) * layout.frames) * fmod(frame / layout.frames, 1.0) + uv0.y) * layout.height);
        float4 where = vertex::lookupMap.SampleLevel(d4Sampler1, uv, 0.0);
        return float2(where.y * kByteStep + where.x, where.w * kByteStep + where.z);
    }

    static float4 texel(VertexIn v) { return vertex::vatPositionMap.SampleLevel(d4Sampler0, lookup(v), 0.0); }

    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        float4 stored = texel(v);
        position = float3(stored.y * vat::kToMetres, stored.x * vat::kToMetres, stored.z * vat::kToMetres);
        float high = floor(stored.w * vertex::kPackedNormalSteps);
        float2 disc = float2(high, stored.w * vertex::kPackedNormalBits - high * vertex::kPackedNormalSteps) *
                      vertex::kPackedNormalUnpack - 2.0;
        float lenSq = dot(disc, disc);
        float scale = sqrt(1.0 - lenSq * vertex::kEqualAreaQuarter);
        float3 packed = clamp(float3(scale * disc.x, disc.y * scale, 1.0 - lenSq * 0.5), -1.0, 1.0);
        float3x4 world = draw::world();
        normal = normalize(mul(float3x3(world[0].xyz, world[1].xyz, world[2].xyz), packed)).yxz;
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix) { return VfxSimulationPose.tangent(v, normalMatrix); }
};

/// `scene_def_gbuff_basic_vertexAnim_multipivot_flutter`: each piece swings
/// about its pivot (the material's centre, its axes rolled where
/// vertexAnim_AXE_pivot is set, plus the vertex colour by the pivot scale,
/// zxy) and its axis (uv2.x, uv1.x, uv1.y) by the sine of a phase its pivot
/// hashes, then flutters about x by the phase's cosine.
public struct VertexMultipivotFlutter : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 colorOffset = toSigned(v.color0().xyz);
        bool axe = matOn(VertexAnimAXEPivot);
        float3 centre = axe ? float3(mat(VertexAnimCenterY), mat(VertexAnimCenterZ), mat(VertexAnimCenterX))
                            : float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = (centre + mat(VertAnimPivotScale) * colorOffset).zxy;
        float seed = mat(RandomRange) * v.texcoord16().w;
        float jitter = hash(pivot.xy) * vertex::kPivotHashScale;
        float phase = scene::time() * mat(VertAnimSpeed) + ((((pivot.y + seed) + pivot.x) + pivot.z) + jitter);
        float angle = sin(phase) * mat(VertAnimWaveAmp);
        float3 fromPivot = position - pivot;
        float3 axis = float3(v.texcoord2().x, v.texcoord1().x, v.texcoord1().y);
        float cosA = cos(angle), sinA = sin(angle);
        float along = dot(fromPivot, axis);
        float3 across = cross(axis, fromPivot);
        float oneMinusCos = 1.0 - cosA;
        float x = ((cosA * fromPivot.x + pivot.x) + sinA * across.x) + (along * axis.x) * oneMinusCos;
        float y = (sinA * across.y + cosA * fromPivot.y) + (along * axis.y) * oneMinusCos;
        float z = (sinA * across.z + cosA * fromPivot.z) + (along * axis.z) * oneMinusCos;
        float flutter = cos(phase) * mat(FlutterMultiplier);
        float flutterSin = sin(flutter), flutterCos = cos(flutter);
        position = float3(x, dot(float2(y, z), float2(flutterCos, -flutterSin)) + pivot.y,
                   dot(float2(y, z), float2(flutterSin, flutterCos)) + pivot.z);
    }
};

// ---- P31 (fork E) -----------------------------------------------------------------------

/// A's VAT with last frame's position this frame's (the emissive and blenddir
/// rigid bodies read no last pose).
public struct VatNoLast<A : vat::IAnim> : vat::IAnim
{
    public static bool readsLastPose() { return false; }
    public static void displace(VertexIn v, inout float3 position, inout float3 normal, inout float3 tangent)
    {
        A.displace(v, position, normal, tangent);
    }
    public static float3 last(VertexIn v, float3 position, float3 lastPose) { return position; }
};

/// `scene_def_gbuff_basic_fuzzy_vertanim_banner`: the props' banner flow on a
/// scene piece (its seed the instance's TEXCOORD16.w), swelling once a loop:
/// the loop's phase (offset by the seed) between two smoothsteps, up to the
/// peak less its width and down from the peak plus it, to the contrast's power.
public struct VertexFuzzyBanner : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        vertex::fuzzyBanner(v, v.texcoord16().w, position, normal);
    }
};

/// VertexFuzzyBanner on a prop (`prop_def_gbuff_basic_fuzzy_vertanim_banner`):
/// the actor's seed, and the step run on last frame's pose too.
public struct VertexPropFuzzyBanner : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        vertex::fuzzyBanner(v, actor::animSeed(), position, normal);
    }
};

/// `prop_def_gbuff_blenddir_vertanim_banner_*`: VertexBannerAt on a prop: the
/// wind brought into the object, the actor's seed, its terms summed the other
/// way round, and the step run on last frame's pose too.
public struct VertexPropFlutter<let kNoise : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float wind = vertex::localWind(mul(draw::objectFromWorldRotation(), scene::worldWind())).strength;
        float phase = ((mat(VertAnimSpeed) * 0.5) * scene::time() + position.z) + mat(RandomRange) * actor::animSeed();
        float scroll = phase * vertex::kBannerScroll;
        float noise = vertex::noiseMap.SampleLevel(d4Sampler0, uvTransform(kNoise, float2(scroll + position.y, scroll + position.z)), 0.0).x - 0.5;
        float wave = sin(mat(VertAnimFlutterWaveLength) * ((position.z + position.y) + phase));
        float3 dir = matOn(VertexAnimationUseVertNormal) ? normal : normalize(mat(VertAnimFlutterWaveDirection).xyz);
        float gust = (mat(VertAnimWindMultiplier) - 1.0) * powExp2(wind, vertex::kBannerGustPower) + 1.0;
        float alpha = v.color0().w;
        float amount = (mat(VertAnimNoiseIntensity) * (noise + mat(VertAnimTextureBasedWaveBias))) * alpha +
                       ((gust * alpha) * mat(VertAnimWaveAmp)) * (wave + mat(VertAnimWaveBias));
        position = amount * dir + position;
    }
};

/// `scene_def_gbuff_hatred`: VertexHatredNoise's push along the normal, then a
/// magnet: the vertex is drawn toward the player (offset by the material, into
/// the piece's space) by its green and a wobble (a sine of its position summed,
/// its blue and its seed, to the pause's power), less near the magnet's reach.
public struct VertexHatredMagnet : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float variety = mat(VertAnimVariety);
        float now = scene::time();
        float3 rate = (variety * vertex::kWindRateSpread + vertex::kWindRateBase) * now;
        float3 phase = (rate * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 waves = sin(mat(VertAnimNoiseFrequency) * (variety * v.texcoord16().w + position) + phase);
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float3 player = scene::playerPosition();
        float3 fromPlayer = float3((row0.w - player.x) + mad(row0.z, position.z, mad(row0.y, position.y, row0.x * position.x)),
                                   (row1.w - player.y) + mad(row1.z, position.z, mad(row1.y, position.y, row1.x * position.x)),
                                   (row2.w - player.z) + mad(row2.z, position.z, mad(row2.y, position.y, row2.x * position.x)));
        float3 waves2 = sin(waves * vertex::kWindHarmonics);
        float near = saturate(vertex::envLength(fromPlayer) / mat(VertAnimNoiseAmplProximityDistance));
        float noise = vertex::windNoise(waves, waves2);
        float ampl = vertex::windAmplitude(near);
        float4 color = v.color0();
        float3 pushed = (normal * color.w) * (ampl * (noise + mat(VertAnimNoiseBias))) + position;

        float wobbleVariety = mat(MagnetWobbleVariety);
        float wobble = mat(MagnetWobbleNoiseFrequency) *
                           ((dot(pushed, float3(1.0, 1.0, 1.0)) * wobbleVariety + color.z) + wobbleVariety * v.texcoord16().w) +
                       now * mat(MagnetWobbleSpeed);
        float pull = (mat(MagnetWobbleContribution) * color.y) * pow(abs(sin(wobble)), mat(MagnetWobbleNoisePause));
        float3 target = float3((mat(MagnetPlayerPosOffsetX) - row0.w) + player.x,
                               (mat(MagnetPlayerPosOffsetY) - row1.w) + player.y,
                               (mat(MagnetPlayerPosOffsetZ) - row2.w) + player.z);
        float3 toward = mul(target, float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz)) - pushed;
        float reach = vertex::envSmooth(vertex::envLength(toward) / mat(MagnetMaxDistance));
        float3 move = toward * pull;
        position = (move + pushed) - reach * move;
    }
};

/// `prop_def_gbuff_gem_chargeable`: the gem grown out of EnvStartPosition by
/// CBActor 59.x [inferred: its charge].
public struct VertexGemCharge : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 start = float3(mat(EnvStartPositionX), mat(EnvStartPositionY), mat(EnvStartPositionZ));
        position = actor::motionBlend() * (position - start) + start;
    }
};

/// `scene_def_gbuff_triplanar_noAlbedo_dirShrink`: the piece shrunk toward its
/// origin where its world normal faces away from EnvShrinkDir (the facing to
/// shrink_directional_power, plus the bias).
public struct VertexDirShrink : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 up = mul(float3x3(v.texcoord5().xyz, v.texcoord6().xyz, v.texcoord7().xyz), normal);
        float facing = dot(up, float3(mat(EnvShrinkDirX), mat(EnvShrinkDirY), mat(EnvShrinkDirZ)));
        position = saturate(pow(facing, mat(ShrinkDirectionalPower)) + mat(ShrinkDirectionalBias)) * position;
    }
};

/// The triplanar's tangent (the root's left unread): from the world normal's
/// lanes raised to 2.2, the normal matrix's first two rows blended, and its
/// sign; through the root's frame.
public struct TriplanarTangentUvs<G : vertex::IGraph, F : vertex::INormalFrame> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float3 up = mul(float3x3(row0.xyz, row1.xyz, row2.xyz), v.normal().xyz);
        float laneY = pow(dot(up, float3(0.0, 1.0, 0.0)), vertex::kTriplanarSharpness),
              laneX = pow(dot(up, float3(1.0, 0.0, 0.0)), vertex::kTriplanarSharpness),
              laneZ = pow(dot(up, float3(0.0, 0.0, 1.0)), vertex::kTriplanarSharpness);
        float satY = saturate(laneY), satZ = saturate(laneZ);
        float signY = laneY < 0.0 ? -1.0 : 1.0, signX = laneX < 0.0 ? 1.0 : -1.0, signZ = laneZ < 0.0 ? -1.0 : 1.0;
        float signMix = satY * (signY - signX) + signX;
        float weight0 = satY - satZ * satY, weight1 = satZ * satY + (1.0 - satY);
        float3 t = normalize(mad(v.texcoord14().xyz, weight1, weight0 * v.texcoord13().xyz));
        float4x4 view = scene::view();
        float3x3 frame = F.frame(v, float3x3(vertex::composeRow(view[0], row0, row1, row2).xyz,
                                             vertex::composeRow(view[1], row0, row1, row2).xyz,
                                             vertex::composeRow(view[2], row0, row1, row2).xyz));
        o.setTexcoord2(vertex::tangentOut(mul(frame, t), (signZ - signMix) * satZ + signMix));
    }
};

/// `IGC_genericMote`: texture 100 at uv0's transform 0 pushes the mote across
/// y and z by its colour's red and green (to -1..1), by IGC Normal Intensity.
public struct VertexMote : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float noise = vertex::noise4Map.SampleLevel(d4Sampler0, uvTransform(0, v.texcoord0().xy), 0.0).x;
        float2 push = (noise * toSigned(v.color0().xy)) * mat(IGCNormalIntensity);
        position = float3(position.x, push.x + position.y, push.y + position.z);
    }
};

/// `vfx_actor_unique_gBuffer_vertexOffset_growth_hellPortal`: the vertex grows
/// out of its pivot (the centre, its axes turned by VertexAnimAXEPivot, moved by
/// the vertex colour) as uv0's v sweeps past growthVertexAnimPosition, by an
/// amount texture 108 blends between the offset's min and max.
public struct VertexGrowthPivot : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float growth = saturate((v.texcoord0().y + -1.0) + mat(GrowthVertexAnimPosition) * 2.0);
        float3 colorOffset = toSigned(v.color0().xyz);
        float3 center = float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = ((matOn(VertexAnimAXEPivot) ? center.yzx : center) + mat(VertAnimPivotScale) * colorOffset).zxy;
        float map = vertex::maskMap.SampleLevel(d4Sampler0, uvTransform(2, v.texcoord0().xy), 0.0).x;
        float ramp = saturate((growth - mat(AlphaSwipeFalloffMin)) / (mat(AlphaSwipeFalloffMax) - mat(AlphaSwipeFalloffMin)));
        float amount = (mat(DruidVineCreeperVertexOffsetMax) - mat(DruidVineCreeperVertexOffsetMin)) * map +
                       mat(DruidVineCreeperVertexOffsetMin);
        position = (amount * saturate(smoothCurve(ramp))) * (position - pivot) + pivot;
    }
};

// ---- P32 (fork E1) ----------------------------------------------------------------------

/// `IGC_inarius_debug_pbr`: texture 99 (through transform 0) sets a push's size,
/// a curve either side of its middle; its direction is three reads of texture 100
/// (transform 1, offset) and a value noise of the position drifting in time, each
/// centred. The vertex colour's red and blue offset the reads. The push goes along
/// that direction, or the material's scale of the normal, masked by how far the
/// direction lies across the normal.
public struct VertexInariusNoise : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float alpha = (color.x * vertex::kInariusAlphaScale) * color.z;
        float offU = (alpha * mat(Alpha1UMultOffset)) * mat(Alpha1UOffset);
        float offV = (alpha * mat(Alpha1VMultOffset)) * mat(Alpha1VOffset);
        float2 scale = float2(mat(UvScaleGlobalU), mat(UvScaleGlobalV));
        float2 at3 = vertex::switchedUv(v, mat(ZSwitchUVsetsNoise3), 0) * scale;
        float dirOffset = mat(VertAnimInariusNoise3DirOffset);
        float size = vertex::noise3Map.SampleLevel(d4Sampler0, float2((at3.x + offU) + dirOffset, (at3.y + offV) + dirOffset), 0.0).x;
        float2 at4 = vertex::switchedUv(v, mat(ZSwitchUVsetsNoise4), 1) * scale;
        float mag = mat(VertAnimInariusNoise4MagOffset);
        float3 noiseAt = (mat(VertAnimInarius3dNoiseScaleFreq) * position + (mat(VertAnimSpeed) * 0.5) * scene::time()) +
                         mat(VertAnimInarius3dNoiseOffset);
        float noiseZ = vertex::noise4Map.SampleLevel(d4Sampler0,
                                          float2(((at4.x + vertex::kInariusZOffsetU) + mag) + offU, ((at4.y + vertex::kInariusZOffsetV) + offV) + mag), 0.0).x;
        float noiseY = vertex::noise4Map.SampleLevel(d4Sampler0,
                                          float2(((at4.x + vertex::kInariusYOffsetU) + mag) + offU, ((at4.y + vertex::kInariusYOffsetV) + offV) + mag), 0.0).x;
        float noiseX = vertex::noise4Map.SampleLevel(d4Sampler0, float2((mag + at4.x) + offU, (offV + at4.y) + mag), 0.0).x;
        float twice = size * 2.0;
        float high = ((twice + -1.0) / (vertex::kInariusHighBase - size * vertex::kInariusHighSlope)) * 0.5 + 0.5;
        float low = (twice / (size * vertex::kInariusLowSlope + vertex::kInariusLowBase)) * 0.5;
        float amount = mat(VertAnimNoiseIntensity) * ((size >= 0.5 ? high : low) + -0.5);
        float3 texDir = normalize(float3(noiseX, noiseY, noiseZ)) + -0.5;
        float3 noiseDir = normalize(float3(vertex::valueNoiseDiagonal(noiseAt.x), vertex::valueNoiseDiagonal(noiseAt.y),
                                           vertex::valueNoiseDiagonal(noiseAt.z))) + -0.5;
        float3 blended = (noiseDir * mat(VertAnimNoiseIntensity23dMult) + mat(VertAnimNoiseIntensity2TextureMult) * texDir) * 2.0;
        float strength = mat(VertAnimNoiseIntensity2);
        float3 push = float3((strength * amount) * blended.x, (strength * blended.y) * amount, (strength * blended.z) * amount);
        float3 unitN = normalize(v.normal().xyz);
        float across = dot(normalize(push), float3(unitN.y * unitN.x, -(unitN.z * unitN.z) - unitN.x * unitN.x,
                                                   unitN.z * unitN.y));
        float mask = saturate(pow(abs(across), mat(VertexAnimDotMaskPower)) - mat(VertexAnimDotMask));
        float method = mat(VertexAnimationPushNoiseOrPushNormal);
        float3 along = method == PushDirection.Noise ? push
                     : method == PushDirection.Normal ? float3((unitN.x * amount) * mat(VertexAnimModelSpaceNormalMultX),
                                              (unitN.y * amount) * mat(VertexAnimModelSpaceNormalMultY),
                                              (unitN.z * amount) * mat(VertexAnimModelSpaceNormalMultZ))
                                     : float3(0.0, 0.0, 0.0);
        position = along * mask + position;
    }
};

/// VertexHatredDissolve on a scene piece (`scene_def_gbuff_hatred_dissolve_world`):
/// the instance's seed (TEXCOORD16.w) and world rows, the magnet's target brought
/// into the piece through the instance's normal matrix.
public struct VertexHatredDissolveInstanced : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float now = scene::time();
        float seed = v.texcoord16().w;
        float variety = mat(VertAnimVariety);
        float3 rate = variety * vertex::kWindRateSpread + vertex::kWindRateBase;
        float3 phase = ((rate * now) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 waves = sin(mat(VertAnimNoiseFrequency) * (seed * variety + position) + phase);
        float3 waves2 = sin(waves * vertex::kWindHarmonics);
        float3x3 rows = float3x3(v.texcoord5().xyz, v.texcoord6().xyz, v.texcoord7().xyz);
        float3 origin = InstanceOrigin.origin(v);
        float3 fromPlayer = (origin - scene::playerPosition()) + mul(rows, position);
        float near = saturate(vertex::envLength(fromPlayer) / mat(VertAnimNoiseAmplProximityDistance));
        float amplitude = matOn(VertAnimNoiseAmplProximity) ?
            lerp(mat(VertAnimNoiseAmpl), mat(VertAnimNoiseAmplDistanced), near) : mat(VertAnimNoiseAmpl);
        float noise = vertex::windNoise(waves, waves2) + mat(VertAnimNoiseBias);
        position = ((normal * color.w) * (amplitude * noise)) + position;

        float wobbleVariety = mat(MagnetWobbleVariety);
        float wobble = (dot(position, float3(1.0, 1.0, 1.0)) * wobbleVariety + color.z) + seed * wobbleVariety;
        float pause = pow(abs(sin(mat(MagnetWobbleNoiseFrequency) * wobble + now * mat(MagnetWobbleSpeed))),
                          mat(MagnetWobbleNoisePause));
        float3 offset = float3(mat(MagnetPlayerPosOffsetX), mat(MagnetPlayerPosOffsetY), mat(MagnetPlayerPosOffsetZ));
        float3 toTarget = (offset - origin) + scene::playerPosition();
        float3x3 normalMatrix = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        float3 pull = mul(toTarget, normalMatrix) - position;
        float reach = vertex::envSmooth(vertex::envLength(pull) / mat(MagnetMaxDistance));
        float3 move = pull * ((mat(MagnetWobbleContribution) * color.y) * pause);
        position = (move + position) - reach * move;
    }
};

/// `scene_def_gbuff_basic_vertAnim_sway`: the piece turns about its x axis by a
/// swing of the clock (offset by the instance's seed, TEXCOORD16.w) times the
/// wind's intensity, growing over the first tenth of y either side of the root.
public struct VertexSway : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float seed = v.texcoord16().w;
        float clock = scene::time() + seed;
        float swing = cos(clock * (seed * vertex::kSwayRateSpread + 2.0) + sin(clock));
        float angle = (swing * mat(VertAnimWindIntensity)) * saturate(abs(position.y * vertex::kSwayHeightGain));
        float cosA = cos(angle), sinA = sin(angle);
        position = float3(dot(position, float3(1.0, 0.0, 0.0)) * (1.0 - cosA) + cosA * position.x,
                          cosA * position.y - sinA * position.z,
                          sinA * position.y + cosA * position.z);
    }
};

/// `scene_def_global_vertanim_flutter_proximity_wellOfOblivion`: the hatred
/// dissolve's sines (seeded by TEXCOORD16.w) plus the force sim's push where the
/// instance stands (texture 191 as CBOther 46, 47 and 49 project it, faded over
/// the map's outer tenth) move the vertex along its normal, scaled per axis; the
/// vertex colour's alpha masks it.
public struct VertexFlutterProximity : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float variety = mat(VertAnimVariety);
        float3 rate = variety * vertex::kWindRateSpread + vertex::kWindRateBase;
        float3 phase = ((rate * scene::time()) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 waves = sin(mat(VertAnimNoiseFrequency) * (v.texcoord16().w * variety + position) + phase);
        float3 waves2 = sin(waves * vertex::kWindHarmonics);
        float noise = vertex::windNoise(waves, waves2) + mat(VertAnimNoiseBias);

        float3 origin = InstanceOrigin.origin(v);
        float2 uv = vertex::forceSimUv(origin);
        float fade = forceSimFade(uv);
        float2 push = forceSimMap.SampleLevel(d4Sampler0, uv, 1.0).xy;
        float force = saturate(((abs(push.x * fade) + abs(-(fade * push.y))) * vertex::kForceSimGain) * mat(VertAnimForceSimMultiplier));
        float amount = force + mat(VertAnimNoiseAmpl) * noise;
        float3 dirMul = float3(mat(VertAnimGlobalDirMulX), mat(VertAnimGlobalDirMulY), mat(VertAnimGlobalDirMulZ));
        position = (((normal * v.color0().w) * dirMul) * mat(VertAnimFlutterMul)) * amount + position;
    }
};

/// `scene_def_gbuff_basic_vertanim_banner_forcesim_alphatest`: the prop banner's
/// flow and wind, less the force sim's push (texture 191, read with the point
/// sampler, under the vertex drawn toward the origin by EnvForceSimRigidity).
public struct VertexBannerForceSim : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float alpha = v.color0().w;
        vertex::BannerFlow banner = vertex::bannerFlow(position, alpha, actor::animSeed() * vertex::kWaveSeedScale);
        float3 dir = matOn(VertexAnimationUseVertNormal) ? normal : normalize(toSigned(mat(LocalDirectionXyz).xyz));

        float3 pulledIn = position - mat(EnvForceSimRigidity) * position;
        float3x4 world = draw::world();
        float3 at = float3(vertex::applyRow(world[0], pulledIn), vertex::applyRow(world[1], pulledIn), vertex::applyRow(world[2], pulledIn));
        float2 uv = vertex::forceSimUv(at);
        float2 push = forceSimMap.SampleLevel(d4Sampler1, uv, 1.0).xy * forceSimFade(uv);
        float force = sqrt(push.x * push.x + push.y * push.y) * mat(EnvForceSimStrength);

        float2 wind = last ? appearance::lastWind() : appearance::wind();
        float3x3 toObject = draw::objectFromWorldRotation();
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        float3 moved = float3((position.xy - force) + dir.xy * banner.amount,
                              (banner.amount * dir.z + banner.z) - mat(EnvForceSimZMovement) * force);
        position = moved + blow * alpha;
    }
};

/// `prop_def_gbuff_basic_vertexAnim_buoyancy`: VertexBuoyancy's waves and shore
/// at the object's origin lift the vertex (Offset above it, by its colour's
/// alpha) along the world's z; then it rocks about y, at a rate set by
/// EnvDistanceToTerrain, leans down the world's wind, and takes the object's.
public struct VertexPropBuoyancy : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4x4 worldView = draw::worldView();
        float4 originView = float4(worldView[0].w, worldView[1].w, worldView[2].w, worldView[3].w);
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
        float2 wave0 = vertex::breakerParts(dist, shore1.w, cap, fall), wave1 = vertex::breakerParts(dist, shore2.x, cap, fall);
        float2 wave2 = vertex::breakerParts(dist, shore2.y, cap, fall), wave3 = vertex::breakerParts(dist, shore2.z, cap, fall);
        float breakers = ((((((wave0.x - wave0.y) + wave1.x) - wave1.y) + wave2.x) - wave2.y) + wave3.x) - wave3.y;
        float shore = breakers * (1.0 - open);
        float lift = (swell * open) * mat(WaveMultiplier) +
                     mat(ShoreWaveMultiplier) * ((shore < 0.0 ? 0.5 : vertex::kShoreCrestShare) * shore + (1.0 - open) * surge);

        float3 raised = float3(position.xy, mat(Offset) + position.z);
        float3x4 world = draw::world();
        float3 at = float3(vertex::applyRow(world[0], raised), vertex::applyRow(world[1], raised),
                           (world[2].w + lift * v.color0().w) +
                               mad(world[2].z, raised.z, mad(world[2].y, raised.y, world[2].x * raised.x)));

        float angle = cos(scene::time() + dist * vertex::kBobPhaseScale) * mat(Rotation);
        float sinA = sin(angle), cosA = cos(angle);
        float3x4 toObject = draw::objectFromWorld();
        float3 local = float3(vertex::applyRow(toObject[0], at), vertex::applyRow(toObject[1], at), vertex::applyRow(toObject[2], at));
        float3 gust = scene::worldWind();
        float3 lean = float3(mad(toObject[0].z, gust.z, mad(toObject[0].y, gust.y, toObject[0].x * gust.x)),
                             mad(toObject[1].z, gust.z, mad(toObject[1].y, gust.y, toObject[1].x * gust.x)),
                             mad(toObject[2].z, gust.z, mad(toObject[2].y, gust.y, toObject[2].x * gust.x)));
        float leanGain = (angle + lift) * vertex::kLeanGain;
        float2 wind = last ? appearance::lastWind() : appearance::wind();
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        position = float3(local.y + leanGain * lean.x, dot(local.xz, float2(cosA, sinA)) + leanGain * lean.y,
                   leanGain * lean.z + dot(local.xz, float2(-sinA, cosA))) + blow;
    }
};

// ---- P32 (fork E2) ----------------------------------------------------------------------

/// `prop_def_gbuff_va_soft_doublesided`: VfxSimulationPose's frames read at uv1
/// from texture 45 as offsets from the rest position, across BBOX Min..Max (z
/// negated where Flip Z); the normal made unit before the object's frame takes
/// it. Last frame's is this frame's.
public struct VaSoftPose : vertex::IObjectPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        float2 uv1 = v.texcoord1().xy;
        float row = floor(appearance::animFrames() * appearance::animTime()) / (appearance::animFrames() + kFloatEpsilon) + uv1.y;
        float4 stored = vertex::softOffsetMap.SampleLevel(d4Sampler0, float2(uv1.x, row), 0.0);
        float high = floor(stored.w * vertex::kPackedNormalSteps);
        float2 disc = float2(high, stored.w * vertex::kPackedNormalBits - high * vertex::kPackedNormalSteps) *
                      vertex::kPackedNormalUnpack - 2.0;
        float lenSq = dot(disc, disc);
        float scale = sqrt(1.0 - lenSq * vertex::kEqualAreaQuarter);
        normal = normalize(clamp(float3(scale * disc.x, disc.y * scale, 1.0 - lenSq * 0.5), -1.0, 1.0).yxz);
        float range = mat(BBOXMax) - mat(BBOXMin);
        float z = matOn(FlipZ) ? -stored.z : stored.z;
        position = (mat(BBOXMin) + v.position().xyz) + float3(range * stored.y, range * stored.x, range * z);
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix) { return VfxSimulationPose.tangent(v, normalMatrix); }
};

/// `prop_def_gbuff_basic_vertexAnim_multipivot_flutter`: VertexMultipivotFlutter
/// on a prop. Its phase hashes the axis (×10, not 5) plus the actor's seed and
/// the wind's gust; the swing holds at vertAnim_wave_bias and moves by the
/// pivot alone, and the flutter runs on the clock at Flutter Multiplier.
public struct VertexPropMultipivotFlutter : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 colorOffset = toSigned(v.color0().xyz);
        bool axe = matOn(VertexAnimAXEPivot);
        float3 centre = axe ? float3(mat(VertexAnimCenterY), mat(VertexAnimCenterZ), mat(VertexAnimCenterX))
                            : float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = (centre + mat(VertAnimPivotScale) * colorOffset).zxy;
        float seed = mat(RandomRange) * actor::animSeed();
        float3 axis = float3(v.texcoord2().x, v.texcoord1().x, v.texcoord1().y);
        float phase = hash(axis.xy) * vertex::kAxisHashScale + seed;
        float2 gust = scene::windGust();
        float base = (phase + 1.0) + cos(gust.y + phase) * gust.x;
        float angle = mat(VertAnimWaveBias) + sin(((pivot.x + pivot.y) + pivot.z) + base) * mat(VertAnimWaveAmp);
        float3 fromPivot = position - pivot;
        float cosA = cos(angle), sinA = sin(angle);
        float along = dot(fromPivot, axis);
        float3 across = cross(axis, fromPivot);
        float oneMinusCos = 1.0 - cosA;
        float x = ((cosA * fromPivot.x + pivot.x) + sinA * across.x) + (along * axis.x) * oneMinusCos;
        float y = (sinA * across.y + cosA * fromPivot.y) + (along * axis.y) * oneMinusCos;
        float z = (sinA * across.z + cosA * fromPivot.z) + (along * axis.z) * oneMinusCos;
        float flutter = cos(scene::time() * mat(FlutterMultiplier) + base) * mat(VertAnimWaveAmp);
        float flutterSin = sin(flutter), flutterCos = cos(flutter);
        position = float3(x, dot(float2(y, z), float2(flutterCos, -flutterSin)) + pivot.y,
                   dot(float2(y, z), float2(flutterSin, flutterCos)) + pivot.z);
    }
};

/// `prop_def_gbuff_basic_vertexAnim_multipivot`: VertexPropMultipivotFlutter's
/// pivot and hash (its axis without uv2, so x 0), no clock: the phase adds the
/// wind's strength. Each piece swings about the axis turned flat in the world
/// (its y, -x), as far as that axis stays from the force sim's push at the pivot
/// (texture 191, faded at the projection's edge); the push moves it too, as
/// the world has it.
public struct VertexPropMultipivotForce : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 colorOffset = toSigned(v.color0().xyz);
        bool axe = matOn(VertexAnimAXEPivot);
        float3 centre = axe ? float3(mat(VertexAnimCenterY), mat(VertexAnimCenterZ), mat(VertexAnimCenterX))
                            : float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = (centre + mat(VertAnimPivotScale) * colorOffset).zxy;
        float3x3 toObject = draw::objectFromWorldRotation();
        float3 wind = mul(toObject, scene::worldWind());
        float seed = mat(RandomRange) * actor::animSeed();
        float2 uv1 = v.texcoord1().xy;
        float jitter = hash(float2(0.0, uv1.x)) * vertex::kAxisHashScale;
        float strength = sqrt((wind.y * wind.y + wind.x * wind.x) + wind.z * wind.z);

        float3x4 world = draw::world();
        float3 at = float3(vertex::applyRow(world[0], pivot), vertex::applyRow(world[1], pivot), vertex::applyRow(world[2], pivot));
        float2 uv = vertex::forceSimUv(at);
        float fade = forceSimFade(uv);
        float2 push = forceSimMap.SampleLevel(d4Sampler0, uv, 1.0).xy;
        float pushX = push.x * fade, pushY = push.y * fade;

        float3 flat = float3(mad(world[1].z, uv1.y, mad(world[1].y, uv1.x, 0.0)),
                             -mad(world[0].z, uv1.y, mad(world[0].y, uv1.x, 0.0)), 0.0);
        float invLen = rsqrt(dot(flat, flat));
        float axisX = invLen * flat.x, axisY = invLen * flat.y;
        float swing = sin(((((pivot.x + pivot.y) + pivot.z) + seed) + jitter) + strength) * mat(VertAnimWaveAmp);
        float3 pushed = float3(mad(toObject[0].y, -pushY, toObject[0].x * pushX),
                               mad(toObject[1].y, -pushY, toObject[1].x * pushX),
                               mad(toObject[2].y, -pushY, toObject[2].x * pushX));
        float gapX = axisX - pushed.x, gapY = axisY - pushed.y;
        float gap = sqrt((gapY * gapY + pushed.z * pushed.z) + gapX * gapX);
        float angle = saturate(gap) * (mat(VertAnimWaveBias) + swing);

        float3 fromPivot = position - pivot;
        float cosA = cos(angle), sinA = sin(angle);
        float along = dot(fromPivot, float3(axisX, axisY, 0.0));
        float oneMinusCos = 1.0 - cosA;
        position = float3((((pushX + pivot.x) + cosA * fromPivot.x) + (axisY * fromPivot.z) * sinA) + (along * axisX) * oneMinusCos,
                   (((pivot.y - pushY) + cosA * fromPivot.y) - (axisX * fromPivot.z) * sinA) + (along * axisY) * oneMinusCos,
                   (cosA * fromPivot.z + pivot.z) + sinA * (axisX * fromPivot.y - axisY * fromPivot.x));
    }
};

/// `prop_opaque_scale_vertAnim`: the vertex scaled about its pivot (the vertex
/// colour ×2−1, zxy, by `value`) by texture 87's red, read at uv1 back by
/// `offset` and on by the age at `flow speed`. Last frame's is this frame's.
public struct VertexScaleFlow : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 pivot = mat(Value) * toSigned(v.color0().zxy);
        float2 uv1 = v.texcoord1().xy;
        float row = (uv1.y - mat(Offset)) + appearance::age() * mat(FlowSpeed);
        float scale = vertex::scaleFlowMap.SampleLevel(d4Sampler0, float2(uv1.x, row), 0.0).x;
        position = scale * (position - pivot) + pivot;
    }
};
