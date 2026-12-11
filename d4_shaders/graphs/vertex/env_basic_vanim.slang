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
/// [inferred]) blows the vertex; the vertex colour's alpha masks all of it.
public struct VertexPropBanner : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float span = gAppearance[6].z - gAppearance[6].y;
        float half_ = span * 0.5;
        float2 at = abs(float2(half_ + p.y, half_ + p.z) / span);
        float seed = d4VertexAnimSeed() * 0.25;
        float2 uv = seed + at;
        float clock = d4Time() * (mat(VertAnimWaveSpeed) + seed);
        float early = frac(clock), late = frac(clock + 0.5);
        float2 far = mat(VertAnimWaveLength) * uv;
        float2 uvLate = late * -uv + far;
        float2 uvEarly = early * -uv + far;
        float tri = abs((early - 0.5) * 2.0);
        float sLate = tex97.SampleLevel(d4Sampler0, uvLate, 0.0).x;
        float sEarly = tex97.SampleLevel(d4Sampler0, uvEarly, 0.0).x;
        float a = v.color0().w;
        float waveA = mat(VertAnimWaveAmp) * a;
        float noiseA = mat(VertAnimNoiseIntensity) * a;
        float flow = (sLate - sEarly) * tri + sEarly;
        float wave = (tri * 0.5 - 0.25) + mat(VertAnimWaveBias);
        float noise = flow * 2.0 - 1.0;
        float squashA = 1.0 - waveA * asfloat(0x3E4CCCCCu);
        float squashB = 1.0 - noiseA * asfloat(0x3E199998u);
        float3 along = normalize(mat(LocalDirectionXyz).xyz * 2.0 - 1.0);
        float amount = noise * noiseA + wave * waveA;
        float z = (squashA * p.z) * squashB;
        float3 dir = mat(VertexAnimationUseVertNormal) > 0.5 ? n : along;
        float2 wind = last ? gAppearance[4].zw : gAppearance[4].xy;
        float3x3 toObject = d4WorldToObject();
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        p = (amount * dir + float3(p.xy, z)) + blow * a;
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
    static float4 texel(D4VertexIn v)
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
        return tex149.SampleLevel(d4Sampler0, float2(where.y * 0.00392156886 + where.x, where.w * 0.00392156886 + where.z), 0.0);
    }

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
