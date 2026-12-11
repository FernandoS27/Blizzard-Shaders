// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's vertex animations (ID4VertexAnim) and the routings of the
// shaders that carry them (P25): the banners' flutter, the world pivot swing,
// the buoyancy (instanced_vs), the hatred dissolve's wobble and magnet and the
// props' flutter rig (object_vs).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// CBStatic 89 [inferred: the world's wind; only the animations read it].
float3 d4WorldWind() { return gStatic[89].xyz; }

/// CBStatic 11 [inferred: the player's world position, which the hatred's
/// magnet pulls toward].
float3 d4PlayerPosition() { return gStatic[11].xyz; }

/// CBCommon 52..54 as whole rows [inferred: world to object, as
/// d4WorldToObject's rotation with its translation].
float3x4 d4ObjectFromWorld() { return float3x4(gCommon[52], gCommon[53], gCommon[54]); }

float d4EnvLength(float3 d) { return sqrt(d.x * d.x + d.y * d.y + d.z * d.z); }

/// smoothstep(0, 1, x) as the graphs spell it.
float d4EnvSmooth(float x)
{
    float t = saturate(x);
    return (t * t) * (3.0 - t * 2.0);
}

/// The wind in object space, kept off zero along x, and how hard it blows: its
/// length over 12, saturated.
struct D4LocalWind
{
    float3 dir;
    float strength;
};

[ForceInline]
D4LocalWind d4LocalWind(float3 local)
{
    D4LocalWind w;
    w.dir = float3(local.x + 9.99999975e-05, local.y, local.z);
    w.strength = saturate(d4EnvLength(w.dir) * 0.0833333358);
    return w;
}

/// The wind through the instance's normal matrix (TEXCOORD13..15).
[ForceInline]
D4LocalWind d4InstanceWind(D4VertexIn v)
{
    return d4LocalWind(mul(d4WorldWind(), float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz)));
}

/// uv0's transforms @p first.. (of @p count), two to an interpolant from TEXCOORD @p at.
[ForceInline]
void d4EnvUv0Pairs(inout D4Interpolants o, float2 uv0, int first, int count, int at)
{
    for (int k = first; k < count; k += 2)
    {
        float2 second = k + 1 < count ? d4UvTransform(k + 1, uv0) : float2(0.0, 0.0);
        d4SetEnvTexcoord(o, at++, float4(d4UvTransform(k, uv0), second));
    }
}

// ---- banners -------------------------------------------------------------------

/// The banners' flutter (`*_vertanim_banner_alphatest*`): a sine travelling up
/// the cloth, which the wind swells, and the noise (texture 97 through
/// transform 2) scrolling with time, push it along the flutter direction (or
/// each vertex's normal); the vertex colour's alpha masks both.
public struct VertexBanner : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float wind = d4InstanceWind(v).strength;
        float t = (mat(RandomRange) * v.texcoord16().w + p.z) + (mat(VertAnimSpeed) * 0.5) * d4Time();
        float scroll = t * 0.100000001;
        float noise = tex97.SampleLevel(d4Sampler0, d4UvTransform(2, float2(scroll + p.y, scroll + p.z)), 0.0).x - 0.5;
        float wave = sin(mat(VertAnimFlutterWaveLength) * ((p.z + p.y) + t));
        float3 dir = mat(VertexAnimationUseVertNormal) > 0.5 ? v.normal().xyz
                                                              : normalize(mat(VertAnimFlutterWaveDirection).xyz);
        float gust = (mat(VertAnimWindMultiplier) - 1.0) * exp2(log2(wind) * 3.0) + 1.0;
        float a = v.color0().w;
        float amount = (mat(VertAnimNoiseIntensity) * (noise + mat(VertAnimTextureBasedWaveBias))) * a +
                       ((gust * a) * mat(VertAnimWaveAmp)) * (wave + mat(VertAnimWaveBias));
        p = amount * dir + p;
    }
};

/// The banners' sets: uv0 raw, the instance's TEXCOORD16, transforms 0 to 3
/// on uv0, 1 and 3 on uv1, then 4.. on uv0; the glowing permutation's flicker
/// seed (the instance's position summed) at TEXCOORD14.
public struct BannerUvs<let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord10(float4(d4UvTransform(2, uv0), d4UvTransform(3, uv0)));
        o.setTexcoord11(float4(d4UvTransform(1, uv1), d4UvTransform(3, uv1)));
        d4EnvUv0Pairs(o, uv0, 4, kCount, 12);
        o.setTexcoord14(float4(dot(InstanceOrigin.origin(v), float3(1.0, 1.0, 1.0)), 0.0, 0.0, 0.0));
    }
};

/// The blue-noise banners' sets: the instance's TEXCOORD16, transforms 0 to 3
/// on uv0, 3 and 1 on uv1, then 4.. on uv0.
public struct BannerBlueNoiseUvs<let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.texcoord16());
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord9(float4(d4UvTransform(2, uv0), d4UvTransform(3, uv0)));
        o.setTexcoord10(float4(d4UvTransform(3, uv1), d4UvTransform(1, uv1)));
        d4EnvUv0Pairs(o, uv0, 4, kCount, 11);
    }
};

// ---- world pivot swing -----------------------------------------------------------

/// The swing of `_vertAnim_worldpivotswing`: the piece twists about z, then
/// turns about a horizontal axis across the wind (tipped by the noise,
/// texture 97) through its pivot, PivotShiftZ below the origin.
struct D4PivotSwing
{
    float twistC, twistS;
    float2 axis;
    float c, s;
    float shift;

    float3 twist(float3 x) { return float3(twistC * x.x - twistS * x.y, twistC * x.y + twistS * x.x, x.z); }

    /// x and y turned about the axis (it has no z).
    float2 turnXY(float3 q)
    {
        float d = dot(q, float3(axis, 0.0));
        return float2(((axis.y * q.z) * s + c * q.x) + (d * axis.x) * (1.0 - c),
                      (c * q.y - (axis.x * q.z) * s) + (d * axis.y) * (1.0 - c));
    }
    float crossZ(float3 q) { return q.y * axis.x - q.x * axis.y; }

    /// The position about the pivot, turned and set back.
    float3 position(float3 p)
    {
        float3 q = twist(float3(p.xy, shift + p.z));
        return float3(turnXY(q), (c * q.z - shift) + s * crossZ(q));
    }
    float3 normal(float3 n)
    {
        float3 q = twist(n);
        return float3(turnXY(q), s * crossZ(q) + c * q.z);
    }
};

[ForceInline]
D4PivotSwing d4PivotSwing(D4VertexIn v, float3 p)
{
    float t = d4Time();
    D4LocalWind wind = d4InstanceWind(v);
    float shift = mat(VertAnimPivotShiftZ);
    float spin = mat(VertAnimWindNoiseSpeed) * t;
    float gust = pow(wind.strength, mat(VertAnimWindInterpolationCurve));
    float phase = abs(shift + p.z) * mat(VertAnimPivotSwingDistanceLag) + v.texcoord16().w;
    float scroll = mad(gust, 0.800000012, 0.0);
    float size = mat(VertAnimWindNoiseSize);
    float noise = tex97.SampleLevel(d4Sampler0, float2(mad(scroll * sin(spin), size, phase),
                                                       mad(scroll * cos(spin), size, phase)), 0.0).x;
    float twist = (mat(VertAnimPivotSwingTwistStrength) * (gust + 1.0)) * sin(t * mat(VertAnimPivotSwingTwistSpeed));
    float3 dir = normalize(wind.dir);
    float tilt = mat(VertAnimPivotSwingAxisVariation) * noise;
    float swing = mad(t, mat(VertAnimPivotSwingSpeed) * (phase * 0.25 + 1.0), phase);
    float angle = mad(sin(swing), mad(phase, mat(VertAnimPivotSwingAmount) * gust, mat(VertAnimPivotSwingMin)),
                      mat(VertAnimPivotSwingPushMax) * gust) +
                  mat(VertAnimWindNoiseStrength) * noise;

    D4PivotSwing r;
    r.twistC = cos(twist);
    r.twistS = sin(twist);
    float tc = cos(tilt), ts = sin(tilt);
    r.axis = float2(tc * dir.y + ts * dir.x, ts * dir.y - tc * dir.x);
    r.c = cos(angle);
    r.s = sin(angle);
    r.shift = shift;
    return r;
}

public struct VertexWorldPivotSwing : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        D4PivotSwing swing = d4PivotSwing(v, p);
        n = swing.normal(n);
        p = swing.position(p);
    }
};

/// Both raw UV sets, the instance's TEXCOORD16, and at TEXCOORD10 the swung
/// height and the pivot's (the pixel half hides what swings below it). The
/// swing is the animation step's own, worked again.
public struct PivotSwingUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        UvSetsRaw.vertex(v, o);
        o.setTexcoord9(v.texcoord16());
        float3 p = v.position().xyz;
        D4PivotSwing swing = d4PivotSwing(v, p);
        o.setTexcoord10(float4(swing.position(p).z, -swing.shift, 0.0, 0.0));
    }
};

// ---- buoyancy --------------------------------------------------------------------

/// The engine's sine past -pi..pi wrapping, its x^7 term spelled as the
/// buoyancy's graph has it.
float4 d4BuoyancySin(float4 a)
{
    float4 x = frac(a * 0.159154937) * 6.28318548 + -3.14159274;
    float4 x2 = x * x;
    float4 x3 = x2 * x;
    return ((x - x3 * 0.166666672) + (x2 * 0.00833333377) * x3) - ((x2 * x2) * 0.000198412701) * x3;
}

/// CBOther 38..40 [inferred: the shore's waves. 38.x the depth over which the
/// open water's swell fades in, 38.y and .z the surge's rate and height (39.z
/// its clock), 39.x and .y two breaker widths, 39.w and 40.xyz four breakers'
/// distances out].
float4 d4ShoreRow(int r) { return gOther[38 + r]; }

/// One breaker at distance @p r, for an object @p d from the shore: its crest
/// (capped by @p cap) less its trough (scaled by @p fall).
[ForceInline]
float d4Breaker(float d, float r, float cap, float fall)
{
    float4 w = d4ShoreRow(1);
    float near = w.x * 0.300000012;
    float crest = (d4EnvSmooth(((near + d) - r) / near) - d4EnvSmooth((d - r) / (w.x * 3.0))) * min(exp2(log2(r) * 0.5), cap);
    float trough = (d4EnvSmooth(((w.y * 6.0 + d) - r) / (w.y * 5.0)) - d4EnvSmooth(((w.y + d) - r) / w.y)) * fall;
    return crest - trough;
}

/// `scene_def_gbuff_basic_vertexAnim_buoyancy`: the piece rocks (Rotation,
/// each instance at its own time) and rides the water: the pass's four waves
/// (CBOther 30..35) at its origin, fading out toward the shore, where the
/// breakers and the surge lift it instead. The vertex colour's alpha, to
/// Power, weighs both. With EnvStaticUseWorldUp it rocks about x and rises
/// along the world's z; else about y, with x taking the position's y.
public struct VertexBuoyancy : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float mask = pow(v.color0().w, mat(Power));
        float angle = (mat(Rotation) * mask) * cos(mad(mat(RandomRange), v.texcoord16().w, d4Time()));
        float s = sin(angle), c = cos(angle);

        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float4x4 view = d4View();
        float4 originView = float4(d4ComposeRow(view[0], w0, w1, w2).w, d4ComposeRow(view[1], w0, w1, w2).w,
                                   d4ComposeRow(view[2], w0, w1, w2).w, d4ComposeRow(view[3], w0, w1, w2).w);
        float2 origin = mul(d4InverseView(), originView).xy;
        D4WaterWaves waves = d4WaterWaves();
        float swell = dot(clamp(waves.steepness, 0.0, 1.0) * waves.amplitude *
                              d4BuoyancySin(waves.phase + 3.14159274 +
                                            (waves.dirX * origin.x + waves.dirY * origin.y) * waves.wavenumber),
                          float4(1.0, 1.0, 1.0, 1.0));

        float d = mat(EnvDistanceToTerrain);
        float4 r0 = d4ShoreRow(0), r1 = d4ShoreRow(1), r2 = d4ShoreRow(2);
        float open = exp2(log2(1.0 - saturate((r0.x * 0.5 - d) / r0.x)) * 8.0);
        float surge = r0.z * sin(r0.y * r1.z) - r0.z;
        float fall = 1.0 - exp2(log2(saturate(d)) * 0.340000004) * 0.5;
        float cap = exp2(log2(saturate(d * 1.5)) * 0.330000013);
        float breakers = ((d4Breaker(d, r1.w, cap, fall) + d4Breaker(d, r2.x, cap, fall)) + d4Breaker(d, r2.y, cap, fall)) +
                         d4Breaker(d, r2.z, cap, fall);
        float shore = breakers * (1.0 - open);
        float lift = dot(float2(swell * mat(WaveMultiplier),
                                (shore < 0.0 ? 0.5 : asfloat(0x3E4CCCCCu)) * shore + (1.0 - open) * surge),
                         float2(open, mat(ShoreWaveMultiplier)));

        if (mat(EnvStaticUseWorldUp) > 0.5)
        {
            float3 q = float3(p.x, dot(p.yz, float2(c, -s)), dot(p.yz, float2(s, c)));
            float3 world = float3(d4ApplyRow(w0, q), d4ApplyRow(w1, q), mad(mask, lift, d4ApplyRow(w2, q)));
            p = mul(world - float3(w0.w, w1.w, w2.w),
                    float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz));
        }
        else
        {
            p = float3(p.y, dot(p.xz, float2(c, s)), mad(mask, lift, dot(p.xz, float2(-s, c))));
        }
    }
};

/// The instance's TEXCOORD16, then BasicUvs' sets.
public struct BuoyancyUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.texcoord16());
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord9(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
    }
};

// ---- hatred dissolve ---------------------------------------------------------------

/// `prop_def_gbuff_hatred_dissolve`: three sines of the position (each at a
/// rate VertAnimVariety spreads) and their sines again push the surface along
/// its normal, its amplitude blending toward the distanced one by the vertex's
/// distance from the player; then a magnet pulls the vertex toward the player,
/// wobbling, and less as it nears its reach. The vertex colour masks the push
/// (alpha) and the pull (green), and offsets the wobble (blue).
public struct VertexHatredDissolve : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 c = v.color0();
        float t = d4Time();
        float variety = mat(VertAnimVariety);
        float3 rate = variety * float3(0.993103981, 0.960434973, 0.0464029908) +
                      float3(0.00689599989, 0.0395650007, 0.953597009);
        float3 phase = ((rate * t) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 s = sin(mat(VertAnimNoiseFrequency) * (d4VertexAnimSeed() * variety + p) + phase);
        float3 s2 = sin(s * float3(0.206890807, 1.18696213, 2.86079097));
        float3x4 world = d4World();
        float3 fromPlayer = (float3(world[0].w, world[1].w, world[2].w) - d4PlayerPosition()) + mul((float3x3)world, p);
        float near = saturate(d4EnvLength(fromPlayer) / mat(VertAnimNoiseAmplProximityDistance));
        float amplitude = mat(VertAnimNoiseAmplProximity) > 0.5 ?
            lerp(mat(VertAnimNoiseAmpl), mat(VertAnimNoiseAmplDistanced), near) : mat(VertAnimNoiseAmpl);
        float noise = (dot(s2, s2) * 0.166666999 + dot(s, s) * 0.333332986) + mat(VertAnimNoiseBias);
        p = ((n * c.w) * (amplitude * noise)) + p;

        float wobbleVariety = mat(MagnetWobbleVariety);
        float wobble = (dot(p, float3(1.0, 1.0, 1.0)) * wobbleVariety + c.z) + d4VertexAnimSeed() * wobbleVariety;
        float pause = pow(abs(sin(mat(MagnetWobbleNoiseFrequency) * wobble + t * mat(MagnetWobbleSpeed))),
                          mat(MagnetWobbleNoisePause));
        float3 target = d4PlayerPosition() + float3(mat(MagnetPlayerPosOffsetX), mat(MagnetPlayerPosOffsetY),
                                                    mat(MagnetPlayerPosOffsetZ));
        float3x4 toObject = d4ObjectFromWorld();
        float3 pull = float3(d4ApplyRow(toObject[0], target), d4ApplyRow(toObject[1], target),
                             d4ApplyRow(toObject[2], target)) - p;
        float reach = d4EnvSmooth(d4EnvLength(pull) / mat(MagnetMaxDistance));
        float3 move = pull * ((mat(MagnetWobbleContribution) * c.y) * pause);
        p = (move + p) - reach * move;
    }
};

/// The hatred dissolve's emissive multiplier and flicker, worked per object:
/// each blends from its near value to its far one by the object's distance
/// from the player, the flicker running at the distanced speed far away.
float2 d4HatredFlicker()
{
    float t = d4Time();
    float3x4 world = d4World();
    float3 origin = float3(world[0].w, world[1].w, world[2].w);
    float far = t * mat(EnvFlickerDistancedSpeedFinalMult);
    float near = t * mat(EnvFlickerSpeedFinalMult);
    float offset = dot(origin, float3(1.0, 1.0, 1.0)) * mat(EnvFlickerPositionalOffsetMult);
    float farWaves = (sin(mat(EnvFlickerSpeed) * far) + sin(offset + mat(EnvFlickerSpeed2) * far)) * 0.25 + 0.5;
    float nearWaves = (sin(mat(EnvFlickerSpeed) * near) + sin(mat(EnvFlickerSpeed2) * near + offset)) * 0.25 + 0.5;
    float distance = saturate(d4EnvLength(origin - d4PlayerPosition()) / mat(EnvEmissiveMultiplier2Distance));
    return float2(lerp(mat(EnvEmissiveMultiplier), mat(EnvEmissiveMultiplier2), distance),
                  lerp(nearWaves, farWaves, distance));
}

/// The object-space position, uv0 raw where the flow permutation reads it
/// (kFlow), transforms 0 on uv1 and 1 on uv0, 0 on uv0, then the flicker.
public struct HatredDissolveUvs<let kFlow : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.position());
        if (kFlow != 0)
            o.setTexcoord8(float4(uv0, 0.0, 0.0));
        int at = kFlow != 0 ? 10 : 9;
        d4SetEnvTexcoord(o, at, float4(d4UvTransform(0, uv1), d4UvTransform(1, uv0)));
        d4SetEnvTexcoord(o, at + 1, float4(d4UvTransform(0, uv0), 0.0, 0.0));
        d4SetEnvTexcoord(o, at + 2, float4(d4HatredFlicker(), 0.0, 0.0));
    }
};

// ---- the props' vertex rigs ----------------------------------------------------------

/// The flutter's noise (texture 97) at a level's @p phase, scrolled by the gust.
[ForceInline]
float d4FlutterNoise(float2 scroll, float size, float phase)
{
    return tex97.SampleLevel(d4Sampler0, float2(mad(scroll.x, size, phase), mad(scroll.y, size, phase)), 0.0).x;
}

/// `prop_def_gbuff_basic_vertanim_vrig_flutter`: the rig's three levels
/// (texture 149, as d4VrigMove's) turn about one axis across the wind and the
/// top level's pivot, each by the noise (texture 97, scrolled by the gust
/// round its phase) times how squarely the wind meets the bind position (z
/// counted thrice), the lower levels by a half and 0.3 of it. The bind pose
/// moves alone: the skinning reaches the normal only.
public struct VertexRigFlutter : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3 bind = v.position().xyz;
        D4LocalWind wind = d4LocalWind(mul(d4WorldToObject(), d4WorldWind()));
        float rows = d4VrigRows();
        float u = v.texcoord1().x;
        float spin = mat(VertAnimWindNoiseSpeed) * d4Time();
        float gust = mad(pow(wind.strength, mat(VertAnimWindInterpolationCurve)), 2.0, 0.0);
        float2 scroll = float2(gust * sin(spin), gust * cos(spin));
        float size = mat(VertAnimWindNoiseSize);
        float strength = mat(VertAnimWindNoiseStrength);
        float3 dir = normalize(wind.dir);
        float facing = 1.0 - abs(dot(dir, normalize(float3(bind.x, bind.y, bind.z * 3.0))));

        float4 pivotA = d4VrigPivot(u, 2.5, rows), pivotB = d4VrigPivot(u, 1.5, rows), pivotC = d4VrigPivot(u, 0.5, rows);
        float3 axis = normalize(cross(dir, normalize(pivotA.xyz)));
        D4AxisTurn a = d4AxisTurn(pivotA.xyz, axis, (d4FlutterNoise(scroll, size, pivotA.w) * strength) * facing);
        D4AxisTurn b = d4AxisTurn(pivotB.xyz, axis, ((facing * 0.5) * strength) * d4FlutterNoise(scroll, size, pivotB.w));
        D4AxisTurn c = d4AxisTurn(pivotC.xyz, axis,
                                  ((facing * 0.300000012) * strength) * d4FlutterNoise(scroll, size, pivotC.w));

        float uv1y = v.texcoord1().y;
        float maskA = min(max(uv1y - 2.0, 0.0), 1.0);
        float maskB = min(max(uv1y - 1.0, 0.0), 1.0);
        float maskC = min(max(uv1y, 0.0), 1.0);
        p = c.move(b.move(a.move(bind, maskA), maskB), maskC);
        n = c.turn(b.turn(a.turn(n, maskA), maskB), maskC);
    }
};

/// The object-space position and uv1, then BlendDirUvs' sets from TEXCOORD9.
public struct RigFlutterUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(uv1, 0.0, 0.0));
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord10(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord11(float4(d4UvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The object-space position, then both raw UV sets.
public struct PositionUvSetsRaw : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};
