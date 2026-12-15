// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex animations of P30's env_basic shaders (fork E), on the instanced
// and object roots.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The clock a step runs on: last frame's where the root moves last frame's pose.
float d4StepTime(bool last) { return last ? d4LastFrameTime() : d4Time(); }

// ---- the colour-pivot swing ------------------------------------------------------

/// Where a swing takes its wind (in the vertex's space), its phase's seed and its up.
public interface IColorSwingFrame
{
    static float3 wind(D4VertexIn v);
    static float seed(D4VertexIn v);
    static float3 up(D4VertexIn v);
}

/// The scene pieces: the instance's normal matrix, its TEXCOORD16.w, its third row.
public struct ColorSwingInstance : IColorSwingFrame
{
    public static float3 wind(D4VertexIn v)
    {
        return mul(d4WorldWind(), float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz));
    }
    public static float seed(D4VertexIn v) { return v.texcoord16().w; }
    public static float3 up(D4VertexIn v) { return v.texcoord15().xyz; }
};

/// The props: the world into the object's space, the actor's seed.
public struct ColorSwingObject : IColorSwingFrame
{
    public static float3 wind(D4VertexIn v) { return mul(d4WorldToObject(), d4WorldWind()); }
    public static float seed(D4VertexIn v) { return d4VertexAnimSeed(); }
    public static float3 up(D4VertexIn v) { return float3(0.0, 0.0, 1.0); }
};

/// `*_vertanim_pivotswing_*`: the world pivot swing's turn (D4PivotSwing), about
/// a pivot each vertex carries in its colour (rgb to -1..1, over
/// VertAnimPivotEffectScale) and at a phase its alpha adds to the seed. The
/// vertex moves as its pivot does; an alpha of 0 holds it. The banner
/// (kFlutter) then flutters it along the wind, bent toward the up as the wind
/// meets VertAnimLengthVector square, by a second noise along uv1.
public struct VertexColorPivotSwing<F : IColorSwingFrame, let kFlutter : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float t = d4StepTime(last);
        float4 c = v.color0();
        D4LocalWind wind = d4LocalWind(F.wind(v));
        float spin = mat(VertAnimWindNoiseSpeed) * t;
        float gust = pow(wind.strength, mat(VertAnimWindInterpolationCurve));
        float phase = c.w + F.seed(v);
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
        float3 pivot = float3(mad(c.x, 2.0, -1.0), mad(c.y, 2.0, -1.0), mad(c.z, 2.0, -1.0)) /
                       mat(VertAnimPivotEffectScale);

        D4PivotSwing r;
        r.twistC = cos(twist);
        r.twistS = sin(twist);
        float tc = cos(tilt), ts = sin(tilt);
        r.axis = float2(tc * dir.y + ts * dir.x, ts * dir.y - tc * dir.x);
        r.c = cos(angle);
        r.s = sin(angle);
        float3 q = r.twist(pivot);
        float d = dot(q, float3(r.axis, 0.0));
        float3 moved = float3((((p.x - pivot.x) + r.c * q.x) + (r.axis.y * q.z) * r.s) + (d * r.axis.x) * (1.0 - r.c),
                              (((p.y - pivot.y) + r.c * q.y) - (r.axis.x * q.z) * r.s) + (d * r.axis.y) * (1.0 - r.c),
                              ((p.z - pivot.z) + r.c * q.z) + r.s * r.crossZ(q));
        p = c.w > 0.0 ? moved : p;

        if (kFlutter != 0)
        {
            float bend = mat(VertAnimWindFlutterSwitch);
            float facing = abs(dot(dir, normalize(mat(VertAnimLengthVector).xyz)));
            float mix = max(facing - bend, 0.0) * (1.0 / (1.0 - bend));
            float2 base = v.texcoord1().xy * 0.00999999978 + F.seed(v);
            float flutterScroll = mad(gust, 0.5, 0.0);
            float flutterNoise = tex97.SampleLevel(d4Sampler0, float2(mad(flutterScroll * sin(spin), size, base.x),
                                                                      mad(flutterScroll * cos(spin), size, base.y)),
                                                   0.0).x;
            float amount = (flutterNoise * mat(VertAnimWindNoiseStrength)) * sin(v.texcoord1().y * 3.1400001);
            p = mad(mix * (F.up(v) - dir) + dir, amount, p);
        }
    }
};

// ---- the props' wobble -------------------------------------------------------------

/// VertexWobble with its phase from F's seed (the props': the actor's).
public struct VertexWobbleSeeded<F : IColorSwingFrame> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float phase = mat(RandomRange) * F.seed(v);
        float angle = cos(mad(d4Time(), mat(EnvRotationSpeed), phase)) * mat(Rotation);
        float bob = sin(mad(d4Time(), mat(EnvVerticalSpeed), phase)) * mat(EnvVertexOffsetUpMultiplier);
        float s = sin(angle), c = cos(angle);
        float2 xz = float2(dot(p.xz, float2(c, s)), dot(p.xz, float2(-s, c)));
        float2 yz = float2(dot(p.yz, float2(c, -s)), dot(p.yz, float2(s, c)));
        bool worldUp = mat(EnvStaticUseWorldUp) > 0.5;
        p = float3(worldUp ? p.x : p.y, worldUp ? yz.x : xz.x, bob + (worldUp ? yz.y : xz.y));
    }
};

// ---- the turn about z ------------------------------------------------------------------

/// @p x turned about z by (@p s, @p c), as much as @p a says.
[ForceInline]
float3 d4TurnZ(float3 x, float s, float c, float a)
{
    return float3(((-x.x - s * x.y) + c * x.x) * a + x.x, ((s * x.x - x.y) + c * x.y) * a + x.y, x.z);
}

/// CBStatic 90 [inferred: the wind's gust, x its strength and y its phase].
float2 d4WindGust() { return gStatic[90].xy; }

/// `*_vertanim_rotate_z*`: the piece turns about its z at EnvRotationSpeed, as
/// much as the vertex colour's alpha says. The windy one (kWind) is then pushed
/// along its turned normal by a travelling noise, the colour's red to
/// EnvWindNoiseMaskContrast masking it, harder where the gusting wind meets the
/// normal. The tangent turns too (RotateZTangentUvs).
public struct VertexRotateZ<let kWind : int> : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float angle = d4Time() * mat(EnvRotationSpeed);
        float s = sin(angle), c = cos(angle);
        float a = v.color0().w;
        float3 turned = d4TurnZ(p, s, c, a);
        if (kWind == 0)
        {
            p = turned;
            n = d4TurnZ(n, s, c, a);
            return;
        }
        float3 rn = float3(c * n.x - s * n.y, c * n.y + s * n.x, n.z);
        float run = d4Time() * mat(EnvWindNoiseSpeed);
        float noise = (sin(run * 0.4756 + turned.x) * 0.25) * cos(run + p.z) + 0.5;
        float2 gust = d4WindGust();
        float3 wind = mul(d4WorldWind(), float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz)) *
                      (cos(gust.y) * gust.x + 1.0);
        float strength = (mat(EnvWindStrength) * noise) * pow(v.color0().x, mat(EnvWindNoiseMaskContrast));
        float lean = (1.0 - mat(EnvWindDirInfluenceMin)) * saturate(dot(wind, rn)) + mat(EnvWindDirInfluenceMin);
        float push = ((lean * strength - strength) * mat(EnvWindDirInfluence)) + strength;
        p = float3(push * rn.x + turned.x, turned.y + push * rn.y, push * rn.z + p.z);
        n = float3((rn.x - n.x) * a + n.x, (rn.y - n.y) * a + n.y, n.z);
    }
};

/// G's sets, then the tangent turned as VertexRotateZ turns the vertex (the
/// root passes it on unturned): the root's frame, worked again.
public struct RotateZTangentUvs<G : ID4VertexGraph, F : ID4NormalFrame> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float4x4 view = d4View();
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3x3 frame = F.frame(v, float3x3(d4ComposeRow(view[0], w0, w1, w2).xyz, d4ComposeRow(view[1], w0, w1, w2).xyz,
                                             d4ComposeRow(view[2], w0, w1, w2).xyz));
        float angle = d4Time() * mat(EnvRotationSpeed);
        float4 t = v.tangent();
        o.setTexcoord2(d4TangentOut(mul(frame, d4TurnZ(t.xyz, sin(angle), cos(angle), v.color0().w)), t.w));
    }
};

/// A's step, then B's (the BelialFade banner: the flutter, then the collapse).
public struct VertexAnimThen<A : ID4VertexAnim, B : ID4VertexAnim> : ID4VertexAnim
{
    public static bool lastPose() { return A.lastPose() && B.lastPose(); }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        A.displace(v, last, p, n);
        B.displace(v, last, p, n);
    }
};

// ---- breathing -------------------------------------------------------------------------

/// `prop_def_gbuff_basic_vertanim_breathing`: the scene's VertexBreathing, each
/// object's phase and strength from its own world rows (CBCommon 2..4).
public struct VertexPropBreathing : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3x4 world = d4World();
        float3 origin = float3(world[0].w + world[0].z, world[1].w + world[1].z, world[2].w + world[2].z);
        float far = d4EnvLength(d4PlayerPosition() - origin) < mat(EnvPlayerDistance) ? 0.0 : 1.0;
        float seed = dot(origin, float3(0.33, 0.33, 0.33));
        float3 d = p - float3(mat(EnvBreathingCenterX), mat(EnvBreathingCenterY), mat(EnvBreathingCenterZ));
        float speed = (mat(EnvSpeedBase) - mat(EnvSpeedWhenPlayerNear)) * far + mat(EnvSpeedWhenPlayerNear);
        float breath = sin(speed * (d4Time() + seed * 9.45600033)) * 0.5 + 0.5;
        float mask = 1.0 - d4EnvSmooth((sqrt(dot(d, d)) - mat(SphereMaskRadius)) / mat(SphereMaskSoftness));
        float depth = (mat(EnvBreathingStrengthMax) - mat(EnvBreathingStrengthMin)) * saturate(seed) +
                      mat(EnvBreathingStrengthMin);
        p = normalize(d) * (((mask * v.color0().w) * breath) * depth) + p;
    }
};

/// VertexWindNoise on a scene piece: the world comes into the piece through
/// the instance's rows rather than the object's.
public struct VertexWindNoiseInstanced<let kNoise4 : int, let kNoise3 : int, let kMask : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3x3 rows = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == 1.0 ? offset : mul(offset, rows);
        float2 wind = normalize(mul(d4WorldWind(), rows) + 0.00999999978).xy * mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);

        float mode = mat(VertexMoveDirection);
        float3 dir = mode == 0.0   ? n
                     : mode == 1.0 ? v.tangent().xyz
                     : mode == 2.0 ? v.color0().xyz * 2.0 - 1.0
                                   : n;
        float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = mat(VertexNormalClampMinTo0VertexAnim) > 0.5 ? float3(0.0, 0.0, 0.0) : centre - reach;

        float noise = saturate((tex100.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               tex99.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = tex108.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        p = (((centre + reach) - low) * noise + low) * mask + p;
        VertexPulse.displace(v, last, p, n);
    }
};

[ForceInline]
float d4NoiseHash(float n) { return frac(sin(n) * 43758.5453); }

/// A value noise: the corners' hashes blended by a smoothstep.
float d4ValueNoise(float3 x)
{
    float3 i = floor(x);
    float3 f = frac(x);
    float3 u = (f * f) * (3.0 - f * 2.0);
    float c = (i.y * 57.0 + i.x) + i.z * 113.0;
    float a = (d4NoiseHash(c + 171.0) - d4NoiseHash(c + 170.0)) * u.x + d4NoiseHash(c + 170.0);
    float b = (d4NoiseHash(c + 114.0) - d4NoiseHash(c + 113.0)) * u.x + d4NoiseHash(c + 113.0);
    float ab = (a - b) * u.y + b;
    float d = (d4NoiseHash(c + 58.0) - d4NoiseHash(c + 57.0)) * u.x + d4NoiseHash(c + 57.0);
    float e = (d4NoiseHash(c + 1.0) - d4NoiseHash(c)) * u.x + d4NoiseHash(c);
    float de = (d - e) * u.y + e;
    return u.z * (ab - de) + de;
}

/// The `_ws_vertex_noise` graph: VertexWindNoise, or, where IGC_Use_Positional_Offset_Noise
/// is set, a bloat along the normal and a push by three octaves of a value noise drifting
/// through the world (or the object, offset by the seed).
public struct VertexWsNoise<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3x4 world = d4World();
        float3 turned = mul(float3x3(world[0].xyz, world[1].xyz, world[2].xyz), p);
        float3 inWorld = turned + float3(world[0].w, world[1].w, world[2].w);
        float3 local = mul(d4WorldToObject(), turned) + d4VertexAnimSeed();
        float3 drift = mat(Speed) * float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float3 q = (mat(EnvStaticUseLocalPosition) > 0.5 ? local : inWorld) * mat(NoiseScale) + drift * d4Time();
        float3 noise = float3(d4ValueNoise(q), d4ValueNoise(q * mat(NoiseScaleMultiplierY)),
                              d4ValueNoise(q * mat(NoiseScaleMultiplierZ)));
        float bloat = mat(VertexBloatAmount);
        float amount = (bloat * dot(noise, float3(0.33, 0.33, 0.33)) - bloat) * mat(NoiseBloatInfluence) + bloat;
        float3 pushed = (n * amount + p) + mat(VertexOffsetStrength) * (noise * 2.0 - 1.0);
        float3 blown = p;
        VertexWindNoise<F, kNoise4, kNoise3, kMask>.displace(v, last, blown, n);
        p = mat(IGCUsePositionalOffsetNoise) > 0.5 ? pushed : blown;
    }
};

/// The props' banners (`prop_*_vertanim_banner_alphatest*`): texture 97 flows up
/// the cloth's span (the appearance's box, row 6 y..z [inferred]) in two
/// phases half a cycle apart, a triangle wave crossfading them; the noise and
/// the wave push along the material's direction (or the normal) and squash
/// the height, and the appearance's wind (row 4: xy now, zw last frame
/// [inferred]) blows the vertex (kWind; the blue-noise one has none); the
/// vertex colour's alpha masks all of it.
struct D4BannerFlow
{
    float amount;
    float z;
};

/// The flow at @p seed (a quarter of the piece's): how far along its direction
/// the vertex goes, and its height squashed; @p a masks both.
[ForceInline]
D4BannerFlow d4BannerFlow(float3 p, float a, float seed)
{
    float span = gAppearance[6].z - gAppearance[6].y;
    float half_ = span * 0.5;
    float2 at = abs(float2(half_ + p.y, half_ + p.z) / span);
    float2 uv = seed + at;
    float clock = d4Time() * (mat(VertAnimWaveSpeed) + seed);
    float early = frac(clock), late = frac(clock + 0.5);
    float2 far = mat(VertAnimWaveLength) * uv;
    float2 uvLate = late * -uv + far;
    float2 uvEarly = early * -uv + far;
    float tri = abs((early - 0.5) * 2.0);
    float sLate = tex97.SampleLevel(d4Sampler0, uvLate, 0.0).x;
    float sEarly = tex97.SampleLevel(d4Sampler0, uvEarly, 0.0).x;
    float waveA = mat(VertAnimWaveAmp) * a;
    float noiseA = mat(VertAnimNoiseIntensity) * a;
    float flow = (sLate - sEarly) * tri + sEarly;
    float wave = (tri * 0.5 - 0.25) + mat(VertAnimWaveBias);
    float noise = flow * 2.0 - 1.0;
    float squashA = 1.0 - waveA * asfloat(0x3E4CCCCCu);
    float squashB = 1.0 - noiseA * asfloat(0x3E199998u);
    D4BannerFlow f;
    f.amount = noise * noiseA + wave * waveA;
    f.z = (squashA * p.z) * squashB;
    return f;
}

public struct VertexPropBannerAt<let kWind : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float a = v.color0().w;
        D4BannerFlow f = d4BannerFlow(p, a, d4VertexAnimSeed() * 0.25);
        float amount = f.amount, z = f.z;
        float3 dir = mat(VertexAnimationUseVertNormal) > 0.5 ? n : normalize(mat(LocalDirectionXyz).xyz * 2.0 - 1.0);
        if (kWind == 0)
        {
            p = amount * dir + float3(p.xy, z);
            return;
        }
        float2 wind = last ? gAppearance[4].zw : gAppearance[4].xy;
        float3x3 toObject = d4WorldToObject();
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        p = (amount * dir + float3(p.xy, z)) + blow * a;
    }
};

public struct VertexPropBanner : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        VertexPropBannerAt<1>.displace(v, last, p, n);
    }
};

/// The `_va_sub` props: SubObjectPose's pieces with the turn conjugated, the
/// turn read from texture 13 and the move from texture 11, the boxes scalars;
/// last frame's row is CBAppearance 7.x [inferred].
public struct SubObjectScalarPose : ID4ObjectPose
{
    static float2 uv(D4VertexIn v, bool last)
    {
        return float2(v.texcoord1().x, (last ? gAppearance[7].x : gAppearance[6].x) + v.texcoord1().y);
    }

    static float4 turn(D4VertexIn v, bool last)
    {
        float4 q = normalize(tex13.SampleLevel(d4Sampler0, uv(v, last), 0.0) * 2.0 - 1.0);
        return float4(-q.y, -q.x, -q.z, q.w);
    }

    static float3 delta(float4 q, float3 x) { return cross(q.xyz, cross(q.xyz, x) + q.w * x) * 2.0; }

    static float3 at(D4VertexIn v, bool last)
    {
        float3 pos = v.position().xyz;
        float3 local = (pos - mat(BBOXMin)) - (mat(BBOXMax) - mat(BBOXMin)) * v.color0().yxz;
        float3 move = tex11.SampleLevel(d4Sampler0, uv(v, last), 0.0).yxz * (mat(BBOXMax1) - mat(BBOXMin1));
        return ((mat(BBOXMin1) + pos) + move) + delta(turn(v, last), local);
    }

    public static void pose(D4VertexIn v, out float3 p, out float3 n)
    {
        p = at(v, false);
        float3 normal = v.normal().xyz;
        n = normalize(delta(turn(v, false), normal) + normal);
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        float3 t = v.tangent().xyz;
        return d4TangentOut(mul(normalMatrix, normalize(delta(turn(v, false), t) + t)), v.tangent().w);
    }

    public static float3 lastPosition(D4VertexIn v, float3 p) { return at(v, true); }
};

/// `prop_def_gbuff_multimat_va_sub`: SubObjectScalarPose's pieces with the turn
/// and the move as the textures hold them (xyz), both boxes one corner
/// (vertAnim_min) and one size (vertAnim_scale); last frame is this frame's.
public struct SubObjectUnitPose : ID4ObjectPose
{
    static float2 uv(D4VertexIn v) { return float2(v.texcoord1().x, gAppearance[6].x + v.texcoord1().y); }

    static float4 turn(D4VertexIn v) { return normalize(tex13.SampleLevel(d4Sampler0, uv(v), 0.0) * 2.0 - 1.0); }

    static float3 delta(float4 q, float3 x) { return cross(q.xyz, cross(q.xyz, x) + q.w * x) * 2.0; }

    public static void pose(D4VertexIn v, out float3 p, out float3 n)
    {
        float4 q = turn(v);
        float3 pos = v.position().xyz;
        float3 local = (pos - mat(VertAnimMin)) - mat(VertAnimScale) * v.color0().yxz;
        float3 move = tex11.SampleLevel(d4Sampler0, uv(v), 0.0).xyz * mat(VertAnimScale);
        p = ((mat(VertAnimMin) + pos) + move) + delta(q, local);
        float3 normal = v.normal().xyz;
        n = normalize(delta(q, normal) + normal);
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        float3 t = v.tangent().xyz;
        return d4TangentOut(mul(normalMatrix, normalize(delta(turn(v), t) + t)), v.tangent().w);
    }

    public static float3 lastPosition(D4VertexIn v, float3 p) { return p; }
};

/// `prop_def_gbuff_basic_blendshape`: texture 149 holds the shape's offsets and
/// texture 150 its normals (zxy), read at uv1, both blended in by the factor.
public struct VertexBlendshape : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float2 uv = v.texcoord1().xy;
        float k = mat(BlendshapeBlendFactor);
        float3 bent = k * (tex150.SampleLevel(d4Sampler0, uv, 0.0).zxy - n) + n;
        n = mat(EnableBlendshapeNormalFromHoudini) > 0.5 ? normalize(bent) : n;
        p = tex149.SampleLevel(d4Sampler1, uv, 0.0).xyz * k + p;
    }
};

/// `IGC_actor_blood_mbVAT`: VfxSimulationPose without its step texture, so last
/// frame's position is this frame's.
public struct SimulationPoseHeld : ID4ObjectPose
{
    public static void pose(D4VertexIn v, out float3 p, out float3 n) { VfxSimulationPose.pose(v, p, n); }
    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix) { return VfxSimulationPose.tangent(v, normalMatrix); }
    public static float3 lastPosition(D4VertexIn v, float3 p) { return p; }
};

/// `IGC_actor_blood_mbVAT3`: a Houdini VAT read through a lookup. Texture 97,
/// at the vertex's texel (uv0 in the frame's band, one frame, no frame skip),
/// holds where in texture 149 the vertex sits (two lanes a coordinate);
/// texture 149 holds the position ×100 and the normal (two 5-bit halves), both
/// yxz, the normal brought into the world first. Last frame's is this frame's.
public struct VatLookupPose : ID4ObjectPose
{
    /// Where in texture 149 the vertex sits.
    public static float2 lookup(D4VertexIn v)
    {
        D4VatLayout l = d4VatLayout();
        float rate = 30.0 / (l.frames - 0.00999999978);
        float at = min((d4AppearanceAge() * rate) * mat(VertAnimVATPlaybackSpeed) + mat(VertAnimVATStartFrame) / l.frames,
                       mat(VertAnimVATEndFrame) / l.frames);
        float played = mat(VertAnimVATUseLoopingPlayback) > 0.5 ? at : min(max(at, 0.00100000005), 0.999899983);
        float frame = mat(VertAnimVATUseAutoPlayback) > 0.5 ? floor(frac(played) * l.frames)
                                                             : floor(min(mat(VertAnimVATStartFrame), l.frames));
        float2 uv0 = v.texcoord0().xy;
        float2 uv = float2(l.width * uv0.x, (((1.0 / l.frames) * l.frames) * fmod(frame / l.frames, 1.0) + uv0.y) * l.height);
        float4 where = tex97.SampleLevel(d4Sampler1, uv, 0.0);
        return float2(where.y * 0.00392156886 + where.x, where.w * 0.00392156886 + where.z);
    }

    static float4 texel(D4VertexIn v) { return tex149.SampleLevel(d4Sampler0, lookup(v), 0.0); }

    public static void pose(D4VertexIn v, out float3 p, out float3 n)
    {
        float4 s = texel(v);
        p = float3(s.y * 0.00999999978, s.x * 0.00999999978, s.z * 0.00999999978);
        float high = floor(s.w * 32.0);
        float2 f = float2(high, s.w * 1024.0 - high * 32.0) * asfloat(0x3E020821u) - 2.0;
        float d = dot(f, f);
        float k = sqrt(1.0 - d * 0.25);
        float3 packed = clamp(float3(k * f.x, f.y * k, 1.0 - d * 0.5), -1.0, 1.0);
        float3x4 world = d4World();
        n = normalize(mul(float3x3(world[0].xyz, world[1].xyz, world[2].xyz), packed)).yxz;
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix) { return VfxSimulationPose.tangent(v, normalMatrix); }
    public static float3 lastPosition(D4VertexIn v, float3 p) { return p; }
};

/// `scene_def_gbuff_basic_vertexAnim_multipivot_flutter`: each piece swings
/// about its pivot (the material's centre, its axes rolled where
/// vertexAnim_AXE_pivot is set, plus the vertex colour by the pivot scale,
/// zxy) and its axis (uv2.x, uv1.x, uv1.y) by the sine of a phase its pivot
/// hashes, then flutters about x by the phase's cosine.
public struct VertexMultipivotFlutter : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3 c = v.color0().xyz * 2.0 - 1.0;
        bool axe = mat(VertexAnimAXEPivot) > 0.5;
        float3 centre = axe ? float3(mat(VertexAnimCenterY), mat(VertexAnimCenterZ), mat(VertexAnimCenterX))
                            : float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = (centre + mat(VertAnimPivotScale) * c).zxy;
        float seed = mat(RandomRange) * v.texcoord16().w;
        float period = dot(pivot.xy, float2(23.1406918, 2.66514421)) * 256.0 + 1.00000001e-07;
        float hash = frac(cos(fmod(123456792.0, period))) * 5.0;
        float phase = d4Time() * mat(VertAnimSpeed) + ((((pivot.y + seed) + pivot.x) + pivot.z) + hash);
        float angle = sin(phase) * mat(VertAnimWaveAmp);
        float3 d = p - pivot;
        float3 axis = float3(v.texcoord2().x, v.texcoord1().x, v.texcoord1().y);
        float co = cos(angle), si = sin(angle);
        float along = dot(d, axis);
        float3 across = cross(axis, d);
        float k = 1.0 - co;
        float x = ((co * d.x + pivot.x) + si * across.x) + (along * axis.x) * k;
        float y = (si * across.y + co * d.y) + (along * axis.y) * k;
        float z = (si * across.z + co * d.z) + (along * axis.z) * k;
        float flutter = cos(phase) * mat(FlutterMultiplier);
        float fs = sin(flutter), fc = cos(flutter);
        p = float3(x, dot(float2(y, z), float2(fc, -fs)) + pivot.y, dot(float2(y, z), float2(fs, fc)) + pivot.z);
    }
};

// ---- P31 (fork E) -----------------------------------------------------------------------

/// A's VAT with last frame's position this frame's (the emissive and blenddir
/// rigid bodies read no last pose).
public struct VatNoLast<A : ID4VatAnim> : ID4VatAnim
{
    public static bool readsLastPose() { return false; }
    public static void displace(D4VertexIn v, inout float3 p, inout float3 n, inout float3 t) { A.displace(v, p, n, t); }
    public static float3 last(D4VertexIn v, float3 p, float3 lastPose) { return p; }
};

/// `scene_def_gbuff_basic_fuzzy_vertanim_banner`: the props' banner flow on a
/// scene piece (its seed the instance's TEXCOORD16.w), swelling once a loop:
/// the loop's phase (offset by the seed) between two smoothsteps, up to the
/// peak less its width and down from the peak plus it, to the contrast's power.
public struct VertexFuzzyBanner : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        d4FuzzyBanner(v, v.texcoord16().w, p, n);
    }
};

/// VertexFuzzyBanner on a prop (`prop_def_gbuff_basic_fuzzy_vertanim_banner`):
/// the actor's seed, and the step run on last frame's pose too.
public struct VertexPropFuzzyBanner : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        d4FuzzyBanner(v, d4VertexAnimSeed(), p, n);
    }
};

[ForceInline]
void d4FuzzyBanner(D4VertexIn v, float seed, inout float3 p, float3 n)
{
    D4BannerFlow f = d4BannerFlow(p, v.color0().w, seed * 0.25);
    float duration = mat(VertAnimLoopDuration);
    float loop = saturate(fmod(d4Time() + seed * 500.0, duration) / duration);
    float top = mat(VertAnimLoopPeak) + mat(VertAnimLoopPeakWidth);
    float down = saturate((loop - top) / (1.0 - top));
    float up = saturate(loop / (mat(VertAnimLoopPeak) - mat(VertAnimLoopPeakWidth)));
    float swell = pow((up * up) * (3.0 - up * 2.0) - (down * down) * (3.0 - down * 2.0), mat(VertAnimLoopPeakContrast));
    float3 dir = mat(VertexAnimationUseVertNormal) > 0.5 ? n : normalize(mat(LocalDirectionXyz).xyz * 2.0 - 1.0);
    p = dir * (swell * f.amount) + float3(p.xy, f.z);
}

/// `prop_def_gbuff_blenddir_vertanim_banner_*`: VertexBannerAt on a prop: the
/// wind brought into the object, the actor's seed, its terms summed the other
/// way round, and the step run on last frame's pose too.
public struct VertexPropFlutter<let kNoise : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float wind = d4LocalWind(mul(d4WorldToObject(), d4WorldWind())).strength;
        float t = ((mat(VertAnimSpeed) * 0.5) * d4Time() + p.z) + mat(RandomRange) * d4VertexAnimSeed();
        float scroll = t * 0.100000001;
        float noise = tex97.SampleLevel(d4Sampler0, d4UvTransform(kNoise, float2(scroll + p.y, scroll + p.z)), 0.0).x - 0.5;
        float wave = sin(mat(VertAnimFlutterWaveLength) * ((p.z + p.y) + t));
        float3 dir = mat(VertexAnimationUseVertNormal) > 0.5 ? n : normalize(mat(VertAnimFlutterWaveDirection).xyz);
        float gust = (mat(VertAnimWindMultiplier) - 1.0) * exp2(log2(wind) * 3.0) + 1.0;
        float a = v.color0().w;
        float amount = (mat(VertAnimNoiseIntensity) * (noise + mat(VertAnimTextureBasedWaveBias))) * a +
                       ((gust * a) * mat(VertAnimWaveAmp)) * (wave + mat(VertAnimWaveBias));
        p = amount * dir + p;
    }
};

/// `scene_def_gbuff_hatred`: VertexHatredNoise's push along the normal, then a
/// magnet: the vertex is drawn toward the player (offset by the material, into
/// the piece's space) by its green and a wobble (a sine of its position summed,
/// its blue and its seed, to the pause's power), less near the magnet's reach.
public struct VertexHatredMagnet : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float variety = mat(VertAnimVariety);
        float t = d4Time();
        float3 rate = (variety * float3(0.993103981, 0.960434973, 0.0464029908) +
                       float3(0.00689599989, 0.0395650007, 0.953597009)) * t;
        float3 phase = (rate * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 s = sin(mat(VertAnimNoiseFrequency) * (variety * v.texcoord16().w + p) + phase);
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3 player = d4PlayerPosition();
        float3 d = float3((w0.w - player.x) + mad(w0.z, p.z, mad(w0.y, p.y, w0.x * p.x)),
                          (w1.w - player.y) + mad(w1.z, p.z, mad(w1.y, p.y, w1.x * p.x)),
                          (w2.w - player.z) + mad(w2.z, p.z, mad(w2.y, p.y, w2.x * p.x)));
        float3 s2 = sin(s * float3(0.206890807, 1.18696213, 2.86079097));
        float near = saturate(d4EnvLength(d) / mat(VertAnimNoiseAmplProximityDistance));
        float noise = dot(s, s) * 0.333332986 + dot(s2, s2) * 0.166666999;
        float ampl = mat(VertAnimNoiseAmplProximity) > 0.5
                         ? (mat(VertAnimNoiseAmplDistanced) - mat(VertAnimNoiseAmpl)) * near + mat(VertAnimNoiseAmpl)
                         : mat(VertAnimNoiseAmpl);
        float4 c = v.color0();
        float3 q = (n * c.w) * (ampl * (noise + mat(VertAnimNoiseBias))) + p;

        float k = mat(MagnetWobbleVariety);
        float wobble = mat(MagnetWobbleNoiseFrequency) * ((dot(q, float3(1.0, 1.0, 1.0)) * k + c.z) + k * v.texcoord16().w) +
                       t * mat(MagnetWobbleSpeed);
        float pull = (mat(MagnetWobbleContribution) * c.y) * pow(abs(sin(wobble)), mat(MagnetWobbleNoisePause));
        float3 target = float3((mat(MagnetPlayerPosOffsetX) - w0.w) + player.x, (mat(MagnetPlayerPosOffsetY) - w1.w) + player.y,
                               (mat(MagnetPlayerPosOffsetZ) - w2.w) + player.z);
        float3 toward = mul(target, float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz)) - q;
        float reach = d4EnvSmooth(d4EnvLength(toward) / mat(MagnetMaxDistance));
        float3 m = toward * pull;
        p = (m + q) - reach * m;
    }
};

/// `prop_def_gbuff_gem_chargeable`: the gem grown out of EnvStartPosition by
/// CBActor 59.x [inferred: its charge].
public struct VertexGemCharge : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3 start = float3(mat(EnvStartPositionX), mat(EnvStartPositionY), mat(EnvStartPositionZ));
        p = gActor[59].x * (p - start) + start;
    }
};

/// `scene_def_gbuff_triplanar_noAlbedo_dirShrink`: the piece shrunk toward its
/// origin where its world normal faces away from EnvShrinkDir (the facing to
/// shrink_directional_power, plus the bias).
public struct VertexDirShrink : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3 up = mul(float3x3(v.texcoord5().xyz, v.texcoord6().xyz, v.texcoord7().xyz), n);
        float facing = dot(up, float3(mat(EnvShrinkDirX), mat(EnvShrinkDirY), mat(EnvShrinkDirZ)));
        p = saturate(pow(facing, mat(ShrinkDirectionalPower)) + mat(ShrinkDirectionalBias)) * p;
    }
};

/// The triplanar's tangent (the root's left unread): from the world normal's
/// lanes raised to 2.2, the normal matrix's first two rows blended, and its
/// sign; through the root's frame.
public struct TriplanarTangentUvs<G : ID4VertexGraph, F : ID4NormalFrame> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3 up = mul(float3x3(w0.xyz, w1.xyz, w2.xyz), v.normal().xyz);
        float a = pow(dot(up, float3(0.0, 1.0, 0.0)), 2.2), b = pow(dot(up, float3(1.0, 0.0, 0.0)), 2.2),
              c = pow(dot(up, float3(0.0, 0.0, 1.0)), 2.2);
        float sa = saturate(a), sc = saturate(c);
        float signA = a < 0.0 ? -1.0 : 1.0, signB = b < 0.0 ? 1.0 : -1.0, signC = c < 0.0 ? -1.0 : 1.0;
        float e = sa * (signA - signB) + signB;
        float tx = sa - sc * sa, ty = sc * sa + (1.0 - sa);
        float3 t = normalize(mad(v.texcoord14().xyz, ty, tx * v.texcoord13().xyz));
        float4x4 view = d4View();
        float3x3 frame = F.frame(v, float3x3(d4ComposeRow(view[0], w0, w1, w2).xyz, d4ComposeRow(view[1], w0, w1, w2).xyz,
                                             d4ComposeRow(view[2], w0, w1, w2).xyz));
        o.setTexcoord2(d4TangentOut(mul(frame, t), (signC - e) * sc + e));
    }
};

/// `IGC_genericMote`: texture 100 at uv0's transform 0 pushes the mote across
/// y and z by its colour's red and green (to -1..1), by IGC Normal Intensity.
public struct VertexMote : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float s = tex100.SampleLevel(d4Sampler0, d4UvTransform(0, v.texcoord0().xy), 0.0).x;
        float2 push = (s * (v.color0().xy * 2.0 - 1.0)) * mat(IGCNormalIntensity);
        p = float3(p.x, push.x + p.y, push.y + p.z);
    }
};

/// `vfx_actor_unique_gBuffer_vertexOffset_growth_hellPortal`: the vertex grows
/// out of its pivot (the centre, its axes turned by VertexAnimAXEPivot, moved by
/// the vertex colour) as uv0's v sweeps past growthVertexAnimPosition, by an
/// amount texture 108 blends between the offset's min and max.
public struct VertexGrowthPivot : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float g = saturate((v.texcoord0().y + -1.0) + mat(GrowthVertexAnimPosition) * 2.0);
        float3 c = v.color0().xyz * 2.0 - 1.0;
        float3 center = float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = ((mat(VertexAnimAXEPivot) > 0.5 ? center.yzx : center) + mat(VertAnimPivotScale) * c).zxy;
        float map = tex108.SampleLevel(d4Sampler0, d4UvTransform(2, v.texcoord0().xy), 0.0).x;
        float s = saturate((g - mat(AlphaSwipeFalloffMin)) / (mat(AlphaSwipeFalloffMax) - mat(AlphaSwipeFalloffMin)));
        float amount = (mat(DruidVineCreeperVertexOffsetMax) - mat(DruidVineCreeperVertexOffsetMin)) * map +
                       mat(DruidVineCreeperVertexOffsetMin);
        p = (amount * saturate(s * s * (3.0 - s * 2.0))) * (p - pivot) + pivot;
    }
};

// ---- P32 (fork E1) ----------------------------------------------------------------------

/// d4ValueNoise along the diagonal (x = y = z = @p s): the corners' offsets fold to 171.
float d4ValueNoiseDiagonal(float s)
{
    float i = floor(s);
    float f = frac(s);
    float u = (f * f) * (3.0 - f * 2.0);
    float c = i * 171.0;
    float a = (d4NoiseHash(c + 171.0) - d4NoiseHash(c + 170.0)) * u + d4NoiseHash(c + 170.0);
    float b = (d4NoiseHash(c + 114.0) - d4NoiseHash(c + 113.0)) * u + d4NoiseHash(c + 113.0);
    float ab = (a - b) * u + b;
    float d = (d4NoiseHash(c + 58.0) - d4NoiseHash(c + 57.0)) * u + d4NoiseHash(c + 57.0);
    float e = (d4NoiseHash(c + 1.0) - d4NoiseHash(c)) * u + d4NoiseHash(c);
    float de = (d - e) * u + e;
    return u * (ab - de) + de;
}

/// Transform @p k on the UV set @p set picks (0 uv0, 1 uv1, else none).
[ForceInline]
float2 d4SwitchedUv(D4VertexIn v, float set, int k)
{
    if (set == 0.0)
        return d4UvTransform(k, v.texcoord0().xy);
    if (set == 1.0)
        return d4UvTransform(k, v.texcoord1().xy);
    return float2(0.0, 0.0);
}

/// `IGC_inarius_debug_pbr`: texture 99 (through transform 0) sets a push's size,
/// a curve either side of its middle; its direction is three reads of texture 100
/// (transform 1, offset) and a value noise of the position drifting in time, each
/// centred. The vertex colour's red and blue offset the reads. The push goes along
/// that direction, or the material's scale of the normal, masked by how far the
/// direction lies across the normal.
public struct VertexInariusNoise : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 col = v.color0();
        float alpha = (col.x * 4.0) * col.z;
        float offU = (alpha * mat(Alpha1UMultOffset)) * mat(Alpha1UOffset);
        float offV = (alpha * mat(Alpha1VMultOffset)) * mat(Alpha1VOffset);
        float2 scale = float2(mat(UvScaleGlobalU), mat(UvScaleGlobalV));
        float2 at3 = d4SwitchedUv(v, mat(ZSwitchUVsetsNoise3), 0) * scale;
        float dirOffset = mat(VertAnimInariusNoise3DirOffset);
        float size = tex99.SampleLevel(d4Sampler0, float2((at3.x + offU) + dirOffset, (at3.y + offV) + dirOffset), 0.0).x;
        float2 at4 = d4SwitchedUv(v, mat(ZSwitchUVsetsNoise4), 1) * scale;
        float mag = mat(VertAnimInariusNoise4MagOffset);
        float3 q = (mat(VertAnimInarius3dNoiseScaleFreq) * p + (mat(VertAnimSpeed) * 0.5) * d4Time()) +
                   mat(VertAnimInarius3dNoiseOffset);
        float a = tex100.SampleLevel(d4Sampler0, float2(((at4.x + 66.95) + mag) + offU, ((at4.y + 93.62) + offV) + mag), 0.0).x;
        float b = tex100.SampleLevel(d4Sampler0, float2(((at4.x + 32.35) + mag) + offU, ((at4.y + 45.66) + offV) + mag), 0.0).x;
        float c = tex100.SampleLevel(d4Sampler0, float2((mag + at4.x) + offU, (offV + at4.y) + mag), 0.0).x;
        float twice = size * 2.0;
        float high = ((twice + -1.0) / (asfloat(0x402DB6DAu) - size * asfloat(0x3FDB6DB4u))) * 0.5 + 0.5;
        float low = (twice / (size * asfloat(0x3F6C4EC4u) + asfloat(0x3F09D89Eu))) * 0.5;
        float amount = mat(VertAnimNoiseIntensity) * ((size >= 0.5 ? high : low) + -0.5);
        float3 texDir = normalize(float3(c, b, a)) + -0.5;
        float3 noiseDir = normalize(float3(d4ValueNoiseDiagonal(q.x), d4ValueNoiseDiagonal(q.y), d4ValueNoiseDiagonal(q.z))) + -0.5;
        float3 s = (noiseDir * mat(VertAnimNoiseIntensity23dMult) + mat(VertAnimNoiseIntensity2TextureMult) * texDir) * 2.0;
        float strength = mat(VertAnimNoiseIntensity2);
        float3 push = float3((strength * amount) * s.x, (strength * s.y) * amount, (strength * s.z) * amount);
        float3 nn = normalize(v.normal().xyz);
        float across = dot(normalize(push), float3(nn.y * nn.x, -(nn.z * nn.z) - nn.x * nn.x, nn.z * nn.y));
        float mask = saturate(pow(abs(across), mat(VertexAnimDotMaskPower)) - mat(VertexAnimDotMask));
        float method = mat(VertexAnimationPushNoiseOrPushNormal);
        float3 along = method == 0.0 ? push
                     : method == 1.0 ? float3((nn.x * amount) * mat(VertexAnimModelSpaceNormalMultX),
                                              (nn.y * amount) * mat(VertexAnimModelSpaceNormalMultY),
                                              (nn.z * amount) * mat(VertexAnimModelSpaceNormalMultZ))
                                     : float3(0.0, 0.0, 0.0);
        p = along * mask + p;
    }
};

/// VertexHatredDissolve on a scene piece (`scene_def_gbuff_hatred_dissolve_world`):
/// the instance's seed (TEXCOORD16.w) and world rows, the magnet's target brought
/// into the piece through the instance's normal matrix.
public struct VertexHatredDissolveInstanced : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 c = v.color0();
        float t = d4Time();
        float seed = v.texcoord16().w;
        float variety = mat(VertAnimVariety);
        float3 rate = variety * float3(0.993103981, 0.960434973, 0.0464029908) +
                      float3(0.00689599989, 0.0395650007, 0.953597009);
        float3 phase = ((rate * t) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 s = sin(mat(VertAnimNoiseFrequency) * (seed * variety + p) + phase);
        float3 s2 = sin(s * float3(0.206890807, 1.18696213, 2.86079097));
        float3x3 rows = float3x3(v.texcoord5().xyz, v.texcoord6().xyz, v.texcoord7().xyz);
        float3 origin = InstanceOrigin.origin(v);
        float3 fromPlayer = (origin - d4PlayerPosition()) + mul(rows, p);
        float near = saturate(d4EnvLength(fromPlayer) / mat(VertAnimNoiseAmplProximityDistance));
        float amplitude = mat(VertAnimNoiseAmplProximity) > 0.5 ?
            lerp(mat(VertAnimNoiseAmpl), mat(VertAnimNoiseAmplDistanced), near) : mat(VertAnimNoiseAmpl);
        float noise = (dot(s2, s2) * 0.166666999 + dot(s, s) * 0.333332986) + mat(VertAnimNoiseBias);
        p = ((n * c.w) * (amplitude * noise)) + p;

        float wobbleVariety = mat(MagnetWobbleVariety);
        float wobble = (dot(p, float3(1.0, 1.0, 1.0)) * wobbleVariety + c.z) + seed * wobbleVariety;
        float pause = pow(abs(sin(mat(MagnetWobbleNoiseFrequency) * wobble + t * mat(MagnetWobbleSpeed))),
                          mat(MagnetWobbleNoisePause));
        float3 offset = float3(mat(MagnetPlayerPosOffsetX), mat(MagnetPlayerPosOffsetY), mat(MagnetPlayerPosOffsetZ));
        float3 toTarget = (offset - origin) + d4PlayerPosition();
        float3x3 normalMatrix = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        float3 pull = mul(toTarget, normalMatrix) - p;
        float reach = d4EnvSmooth(d4EnvLength(pull) / mat(MagnetMaxDistance));
        float3 move = pull * ((mat(MagnetWobbleContribution) * c.y) * pause);
        p = (move + p) - reach * move;
    }
};

/// `scene_def_gbuff_basic_vertAnim_sway`: the piece turns about its x axis by a
/// swing of the clock (offset by the instance's seed, TEXCOORD16.w) times the
/// wind's intensity, growing over the first tenth of y either side of the root.
public struct VertexSway : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float seed = v.texcoord16().w;
        float t = d4Time() + seed;
        float swing = cos(t * (seed * 0.1 + 2.0) + sin(t));
        float angle = (swing * mat(VertAnimWindIntensity)) * saturate(abs(p.y * 10.0));
        float c = cos(angle), s = sin(angle);
        p = float3(dot(p, float3(1.0, 0.0, 0.0)) * (1.0 - c) + c * p.x, c * p.y - s * p.z, s * p.y + c * p.z);
    }
};

/// `scene_def_global_vertanim_flutter_proximity_wellOfOblivion`: the hatred
/// dissolve's sines (seeded by TEXCOORD16.w) plus the force sim's push where the
/// instance stands (texture 191 as CBOther 46, 47 and 49 project it, faded over
/// the map's outer tenth) move the vertex along its normal, scaled per axis; the
/// vertex colour's alpha masks it.
public struct VertexFlutterProximity : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float variety = mat(VertAnimVariety);
        float3 rate = variety * float3(0.993103981, 0.960434973, 0.0464029908) +
                      float3(0.00689599989, 0.0395650007, 0.953597009);
        float3 phase = ((rate * d4Time()) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 s = sin(mat(VertAnimNoiseFrequency) * (v.texcoord16().w * variety + p) + phase);
        float3 s2 = sin(s * float3(0.206890807, 1.18696213, 2.86079097));
        float noise = (dot(s2, s2) * 0.166666999 + dot(s, s) * 0.333332986) + mat(VertAnimNoiseBias);

        float3 origin = InstanceOrigin.origin(v);
        float2 uv = float2(d4ApplyRow(gOther[46], origin), d4ApplyRow(gOther[47], origin)) / d4ApplyRow(gOther[49], origin);
        float2 edge = saturate((abs(uv * 2.0 - 1.0) - 0.899999976) * asfloat(0x411FFFFEu));
        float fade = (1.0 - edge.y) * (1.0 - edge.x);
        float2 push = tex191.SampleLevel(d4Sampler0, uv, 1.0).xy;
        float force = saturate(((abs(push.x * fade) + abs(-(fade * push.y))) * 200.0) * mat(VertAnimForceSimMultiplier));
        float amount = force + mat(VertAnimNoiseAmpl) * noise;
        float3 dirMul = float3(mat(VertAnimGlobalDirMulX), mat(VertAnimGlobalDirMulY), mat(VertAnimGlobalDirMulZ));
        p = (((n * v.color0().w) * dirMul) * mat(VertAnimFlutterMul)) * amount + p;
    }
};

/// `scene_def_gbuff_basic_vertanim_banner_forcesim_alphatest`: the prop banner's
/// flow and wind, less the force sim's push (texture 191, read with the point
/// sampler, under the vertex drawn toward the origin by EnvForceSimRigidity).
public struct VertexBannerForceSim : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float a = v.color0().w;
        D4BannerFlow f = d4BannerFlow(p, a, d4VertexAnimSeed() * 0.25);
        float3 dir = mat(VertexAnimationUseVertNormal) > 0.5 ? n : normalize(mat(LocalDirectionXyz).xyz * 2.0 - 1.0);

        float3 q = p - mat(EnvForceSimRigidity) * p;
        float3x4 world = d4World();
        float3 at = float3(d4ApplyRow(world[0], q), d4ApplyRow(world[1], q), d4ApplyRow(world[2], q));
        float2 uv = float2(d4ApplyRow(gOther[46], at), d4ApplyRow(gOther[47], at)) / d4ApplyRow(gOther[49], at);
        float2 edge = saturate((abs(uv * 2.0 - 1.0) - 0.899999976) * asfloat(0x411FFFFEu));
        float2 push = tex191.SampleLevel(d4Sampler1, uv, 1.0).xy * ((1.0 - edge.y) * (1.0 - edge.x));
        float force = sqrt(push.x * push.x + push.y * push.y) * mat(EnvForceSimStrength);

        float2 wind = last ? gAppearance[4].zw : gAppearance[4].xy;
        float3x3 toObject = d4WorldToObject();
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        float3 moved = float3((p.xy - force) + dir.xy * f.amount,
                              (f.amount * dir.z + f.z) - mat(EnvForceSimZMovement) * force);
        p = moved + blow * a;
    }
};

/// d4Breaker's crest and trough apart: the prop's sum takes each in turn.
[ForceInline]
float2 d4BreakerParts(float d, float r, float cap, float fall)
{
    float4 w = d4ShoreRow(1);
    float near = w.x * 0.300000012;
    float crest = (d4EnvSmooth(((near + d) - r) / near) - d4EnvSmooth((d - r) / (w.x * 3.0))) * min(exp2(log2(r) * 0.5), cap);
    float trough = (d4EnvSmooth(((w.y * 6.0 + d) - r) / (w.y * 5.0)) - d4EnvSmooth(((w.y + d) - r) / w.y)) * fall;
    return float2(crest, trough);
}

/// `prop_def_gbuff_basic_vertexAnim_buoyancy`: VertexBuoyancy's waves and shore
/// at the object's origin lift the vertex (Offset above it, by its colour's
/// alpha) along the world's z; then it rocks about y, at a rate set by
/// EnvDistanceToTerrain, leans down the world's wind, and takes the object's.
public struct VertexPropBuoyancy : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4x4 worldView = d4WorldView();
        float4 originView = float4(worldView[0].w, worldView[1].w, worldView[2].w, worldView[3].w);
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
        float2 b0 = d4BreakerParts(d, r1.w, cap, fall), b1 = d4BreakerParts(d, r2.x, cap, fall);
        float2 b2 = d4BreakerParts(d, r2.y, cap, fall), b3 = d4BreakerParts(d, r2.z, cap, fall);
        float breakers = ((((((b0.x - b0.y) + b1.x) - b1.y) + b2.x) - b2.y) + b3.x) - b3.y;
        float shore = breakers * (1.0 - open);
        float lift = (swell * open) * mat(WaveMultiplier) +
                     mat(ShoreWaveMultiplier) * ((shore < 0.0 ? 0.5 : asfloat(0x3E4CCCCCu)) * shore + (1.0 - open) * surge);

        float3 q = float3(p.xy, mat(Offset) + p.z);
        float3x4 world = d4World();
        float3 at = float3(d4ApplyRow(world[0], q), d4ApplyRow(world[1], q),
                           (world[2].w + lift * v.color0().w) + mad(world[2].z, q.z, mad(world[2].y, q.y, world[2].x * q.x)));

        float angle = cos(d4Time() + d * 12.3456697) * mat(Rotation);
        float s = sin(angle), c = cos(angle);
        float3x4 toObject = d4ObjectFromWorld();
        float3 local = float3(d4ApplyRow(toObject[0], at), d4ApplyRow(toObject[1], at), d4ApplyRow(toObject[2], at));
        float3 gust = d4WorldWind();
        float3 lean = float3(mad(toObject[0].z, gust.z, mad(toObject[0].y, gust.y, toObject[0].x * gust.x)),
                             mad(toObject[1].z, gust.z, mad(toObject[1].y, gust.y, toObject[1].x * gust.x)),
                             mad(toObject[2].z, gust.z, mad(toObject[2].y, gust.y, toObject[2].x * gust.x)));
        float k = (angle + lift) * 0.00999999978;
        float2 wind = last ? gAppearance[4].zw : gAppearance[4].xy;
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        p = float3(local.y + k * lean.x, dot(local.xz, float2(c, s)) + k * lean.y,
                   k * lean.z + dot(local.xz, float2(-s, c))) + blow;
    }
};

// ---- P32 (fork E2) ----------------------------------------------------------------------

/// `prop_def_gbuff_va_soft_doublesided`: VfxSimulationPose's frames read at uv1
/// from texture 45 as offsets from the rest position, across BBOX Min..Max (z
/// negated where Flip Z); the normal made unit before the object's frame takes
/// it. Last frame's is this frame's.
public struct VaSoftPose : ID4ObjectPose
{
    public static void pose(D4VertexIn v, out float3 p, out float3 n)
    {
        float2 uv1 = v.texcoord1().xy;
        float row = floor(gAppearance[6].w * gAppearance[6].x) / (gAppearance[6].w + 1.1920929e-07) + uv1.y;
        float4 s = tex45.SampleLevel(d4Sampler0, float2(uv1.x, row), 0.0);
        float high = floor(s.w * 32.0);
        float2 f = float2(high, s.w * 1024.0 - high * 32.0) * asfloat(0x3E020821u) - 2.0;
        float d = dot(f, f);
        float k = sqrt(1.0 - d * 0.25);
        n = normalize(clamp(float3(k * f.x, f.y * k, 1.0 - d * 0.5), -1.0, 1.0).yxz);
        float range = mat(BBOXMax) - mat(BBOXMin);
        float z = mat(FlipZ) > 0.5 ? -s.z : s.z;
        p = (mat(BBOXMin) + v.position().xyz) + float3(range * s.y, range * s.x, range * z);
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix) { return VfxSimulationPose.tangent(v, normalMatrix); }
    public static float3 lastPosition(D4VertexIn v, float3 p) { return p; }
};

/// `prop_def_gbuff_basic_vertexAnim_multipivot_flutter`: VertexMultipivotFlutter
/// on a prop. Its phase hashes the axis (×10, not 5) plus the actor's seed and
/// the wind's gust; the swing holds at vertAnim_wave_bias and moves by the
/// pivot alone, and the flutter runs on the clock at Flutter Multiplier.
public struct VertexPropMultipivotFlutter : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3 c = v.color0().xyz * 2.0 - 1.0;
        bool axe = mat(VertexAnimAXEPivot) > 0.5;
        float3 centre = axe ? float3(mat(VertexAnimCenterY), mat(VertexAnimCenterZ), mat(VertexAnimCenterX))
                            : float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = (centre + mat(VertAnimPivotScale) * c).zxy;
        float seed = mat(RandomRange) * d4VertexAnimSeed();
        float3 axis = float3(v.texcoord2().x, v.texcoord1().x, v.texcoord1().y);
        float period = dot(axis.xy, float2(23.1406918, 2.66514421)) * 256.0 + 1.00000001e-07;
        float phase = frac(cos(fmod(123456792.0, period))) * 10.0 + seed;
        float2 gust = d4WindGust();
        float base = (phase + 1.0) + cos(gust.y + phase) * gust.x;
        float angle = mat(VertAnimWaveBias) + sin(((pivot.x + pivot.y) + pivot.z) + base) * mat(VertAnimWaveAmp);
        float3 d = p - pivot;
        float co = cos(angle), si = sin(angle);
        float along = dot(d, axis);
        float3 across = cross(axis, d);
        float k = 1.0 - co;
        float x = ((co * d.x + pivot.x) + si * across.x) + (along * axis.x) * k;
        float y = (si * across.y + co * d.y) + (along * axis.y) * k;
        float z = (si * across.z + co * d.z) + (along * axis.z) * k;
        float flutter = cos(d4Time() * mat(FlutterMultiplier) + base) * mat(VertAnimWaveAmp);
        float fs = sin(flutter), fc = cos(flutter);
        p = float3(x, dot(float2(y, z), float2(fc, -fs)) + pivot.y, dot(float2(y, z), float2(fs, fc)) + pivot.z);
    }
};

/// `prop_def_gbuff_basic_vertexAnim_multipivot`: VertexPropMultipivotFlutter's
/// pivot and hash (its axis without uv2, so x 0), no clock: the phase adds the
/// wind's strength. Each piece swings about the axis turned flat in the world
/// (its y, -x), as far as that axis stays from the force sim's push at the pivot
/// (texture 191, faded at the projection's edge); the push moves it too, as
/// the world has it.
public struct VertexPropMultipivotForce : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3 c = v.color0().xyz * 2.0 - 1.0;
        bool axe = mat(VertexAnimAXEPivot) > 0.5;
        float3 centre = axe ? float3(mat(VertexAnimCenterY), mat(VertexAnimCenterZ), mat(VertexAnimCenterX))
                            : float3(mat(VertexAnimCenterX), mat(VertexAnimCenterY), mat(VertexAnimCenterZ));
        float3 pivot = (centre + mat(VertAnimPivotScale) * c).zxy;
        float3x3 toObject = d4WorldToObject();
        float3 wind = mul(toObject, d4WorldWind());
        float seed = mat(RandomRange) * d4VertexAnimSeed();
        float2 uv1 = v.texcoord1().xy;
        float period = dot(float2(0.0, uv1.x), float2(23.1406918, 2.66514421)) * 256.0 + 1.00000001e-07;
        float hash = frac(cos(fmod(123456792.0, period))) * 10.0;
        float strength = sqrt((wind.y * wind.y + wind.x * wind.x) + wind.z * wind.z);

        float3x4 world = d4World();
        float3 at = float3(d4ApplyRow(world[0], pivot), d4ApplyRow(world[1], pivot), d4ApplyRow(world[2], pivot));
        float2 uv = float2(d4ApplyRow(gOther[46], at), d4ApplyRow(gOther[47], at)) / d4ApplyRow(gOther[49], at);
        float2 edge = saturate((abs(uv * 2.0 - 1.0) - 0.899999976) * asfloat(0x411FFFFEu));
        float fade = (1.0 - edge.y) * (1.0 - edge.x);
        float2 push = tex191.SampleLevel(d4Sampler0, uv, 1.0).xy;
        float px = push.x * fade, py = push.y * fade;

        float3 flat = float3(mad(world[1].z, uv1.y, mad(world[1].y, uv1.x, 0.0)),
                             -mad(world[0].z, uv1.y, mad(world[0].y, uv1.x, 0.0)), 0.0);
        float r = rsqrt(dot(flat, flat));
        float ax = r * flat.x, ay = r * flat.y;
        float swing = sin(((((pivot.x + pivot.y) + pivot.z) + seed) + hash) + strength) * mat(VertAnimWaveAmp);
        float3 pushed = float3(mad(toObject[0].y, -py, toObject[0].x * px), mad(toObject[1].y, -py, toObject[1].x * px),
                               mad(toObject[2].y, -py, toObject[2].x * px));
        float gx = ax - pushed.x, gy = ay - pushed.y;
        float gap = sqrt((gy * gy + pushed.z * pushed.z) + gx * gx);
        float angle = saturate(gap) * (mat(VertAnimWaveBias) + swing);

        float3 d = p - pivot;
        float co = cos(angle), si = sin(angle);
        float along = dot(d, float3(ax, ay, 0.0));
        float k = 1.0 - co;
        p = float3((((px + pivot.x) + co * d.x) + (ay * d.z) * si) + (along * ax) * k,
                   (((pivot.y - py) + co * d.y) - (ax * d.z) * si) + (along * ay) * k,
                   (co * d.z + pivot.z) + si * (ax * d.y - ay * d.x));
    }
};

/// `prop_opaque_scale_vertAnim`: the vertex scaled about its pivot (the vertex
/// colour ×2−1, zxy, by `value`) by texture 87's red, read at uv1 back by
/// `offset` and on by the age at `flow speed`. Last frame's is this frame's.
public struct VertexScaleFlow : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3 pivot = mat(Value) * (v.color0().zxy * 2.0 - 1.0);
        float2 uv1 = v.texcoord1().xy;
        float row = (uv1.y - mat(Offset)) + d4AppearanceAge() * mat(FlowSpeed);
        float k = tex87.SampleLevel(d4Sampler0, float2(uv1.x, row), 0.0).x;
        p = k * (p - pivot) + pivot;
    }
};
