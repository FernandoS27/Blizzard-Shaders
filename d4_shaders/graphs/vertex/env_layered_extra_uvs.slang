// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the layered blends in graphs/env_layered_hatred.slang and
// graphs/env_layered_extra.slang (P30): their UV routings, the hatred's noise
// sway and the one-layer flutter.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `_worldPositionBlend`: uv0 raw, then transforms 0 and 1 on both sets.
public struct Layered2WorldBlendUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(0, uv1)));
        o.setTexcoord9(float4(d4UvTransform(1, uv0), d4UvTransform(1, uv1)));
    }
};

/// The two-layer hatred blends: uv0 raw, the instance's TEXCOORD16, then
/// Layered2SoftBlendUvs's maps one interpolant up; the emissive permutation
/// carries the glow mask's transform 3 in the last lanes.
public struct Layered2HatredUvs<let kGlow : bool> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(0, uv1)));
        o.setTexcoord10(float4(d4UvTransform(1, uv0), d4UvTransform(2, uv0)));
        o.setTexcoord11(float4(d4UvTransform(1, uv1), kGlow ? d4UvTransform(3, uv0) : float2(0.0, 0.0)));
    }
};

/// The one-layer animated blends: both raw sets, the instance's TEXCOORD16,
/// and kFirst's transform 0 on uv0 where the program carries it.
public struct Layered1VertAnimUvs<let kFirst : bool> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        UvSetsRaw.vertex(v, o);
        o.setTexcoord9(v.texcoord16());
        if (kFirst)
            o.setTexcoord10(float4(d4UvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// The hatred's sway (`*_vertAnim_hatred*`): three sines of the position, each
/// at its own rate, square into a noise that pushes the vertex along its
/// normal (the colour's alpha masks it); its amplitude runs from the near to
/// the distanced one over the proximity distance from the player. The pushed
/// vertex then turns about z and bobs, the colour's x weighing both.
public struct VertexHatredNoise : ID4VertexAnim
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
        float offset = mat(Variety) * v.texcoord16().w + dot(p, p);
        float spin = cos(t * mat(EnvRotationSpeed) + offset) * mat(RotationMul);
        float3 q = (n * v.color0().w) * (ampl * (noise + mat(VertAnimNoiseBias))) + p;
        float c = cos(spin), sn = sin(spin);
        float wave = sin(t * mat(EnvVerticalSpeed) + offset) * mat(VerticalWaveMotionMul);
        float rx = dot(float2(q.x, q.z), float2(c, sn));
        float rz = dot(float2(q.x, q.z), float2(-sn, c));
        p = float3(q.y - q.x, rx - q.y, (rz - q.z) + wave) * v.color0().x + q;
    }
};

/// VertexBanner with its noise through transform kNoise (the one-layer
/// `_vertAnim` blend reads it through 0).
public struct VertexBannerAt<let kNoise : int> : ID4VertexAnim
{
    public static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float wind = d4InstanceWind(v).strength;
        float t = (mat(RandomRange) * v.texcoord16().w + p.z) + (mat(VertAnimSpeed) * 0.5) * d4Time();
        float scroll = t * 0.100000001;
        float noise = tex97.SampleLevel(d4Sampler0, d4UvTransform(kNoise, float2(scroll + p.y, scroll + p.z)), 0.0).x - 0.5;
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

/// `scene_def_gbuff_layered_2_directional_blend_alphatest_vertAnim`: uv0 raw,
/// the instance's TEXCOORD16, then the alpha-tested blend's maps one interpolant up.
public struct Layered2AlphaTestVertAnimUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord10(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord11(float4(d4UvTransform(3, uv0), d4UvTransform(2, uv1)));
    }
};

/// The worms: uv0 raw, the instance's TEXCOORD16, transform 0 on uv0.
public struct Uv0InstanceFirstUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(float4(d4UvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// Two reads of the noise (texture 97) a half period apart along @p at, the
/// second faded in as the first wraps (the pixel side's flow blend).
[ForceInline]
float d4FlowNoise(float2 at, float run)
{
    float phase0 = frac(run), phase1 = frac(run + 0.5);
    float a = tex97.SampleLevel(d4Sampler0, phase1 * -at, 0.0).x;
    float b = tex97.SampleLevel(d4Sampler0, phase0 * -at, 0.0).x;
    return (a - b) * abs((phase0 - 0.5) * 2.0) + b;
}

/// The alpha-tested `_vertAnim` blends' wave: the flow noise over the
/// position's YZ in the appearance's extent, each instance offset by its
/// random, pushes the vertex along LocalDirectionXyz (or its normal), and the
/// wave and noise weights (the colour's alpha in) flatten its height.
public struct VertexFlowWave : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        // CBAppearance 6.y and .z [inferred: the appearance's extent along the wave].
        float extent = gAppearance[6].z - gAppearance[6].y;
        float half = extent * 0.5;
        float seed = v.texcoord16().w * 0.25;
        float2 at = float2(abs((half + p.y) / extent), abs((half + p.z) / extent)) + seed;
        float run = d4Time() * (mat(VertAnimWaveSpeed) + seed);
        float phase0 = frac(run), phase1 = frac(run + 0.5);
        float2 wave = mat(VertAnimWaveLength) * at;
        float a = tex97.SampleLevel(d4Sampler0, phase1 * -at + wave, 0.0).x;
        float b = tex97.SampleLevel(d4Sampler0, phase0 * -at + wave, 0.0).x;
        float w = abs((phase0 - 0.5) * 2.0);
        float noise = (a - b) * w + b;
        float ampW = mat(VertAnimWaveAmp) * v.color0().w;
        float noiseW = mat(VertAnimNoiseIntensity) * v.color0().w;
        float amount = (noise * 2.0 + -1.0) * noiseW + ((w * 0.5 + -0.25) + mat(VertAnimWaveBias)) * ampW;
        float3 dir = mat(VertexAnimationUseVertNormal) > 0.5 ? n : normalize(mat(LocalDirectionXyz).xyz * 2.0 + -1.0);
        float z = (p.z * (1.0 - ampW * 0.199999988)) * (1.0 - noiseW * 0.149999976);
        p = float3(amount * dir.x + p.x, amount * dir.y + p.y, amount * dir.z + z);
    }
};

/// The worms' crawl: the flow noise over uv0 (uv1 with EnvUseSecondUVSet, or
/// the world's XY scaled with EnvUseWorldNoise), offset by the instance's
/// random and stretched along v by the wave length, pushes the vertex along
/// its normal; the colour's alpha weighs it and flattens the height.
public struct VertexWormCrawl : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 w0 = v.texcoord5(), w1 = v.texcoord6();
        float2 world = float2(mad(w0.z, p.z, mad(w0.y, p.y, w0.x * p.x)) + w0.w,
                              mad(w1.z, p.z, mad(w1.y, p.y, w1.x * p.x)) + w1.w);
        float2 uv = mat(EnvUseSecondUVSet) > 0.5 ? v.texcoord1().xy : v.texcoord0().xy;
        float2 src = mat(EnvUseWorldNoise) > 0.5 ? mat(EnvWorldNoiseMult) * world : uv;
        float seed = mat(RandomRange) * v.texcoord16().w;
        float2 at = float2((abs(src.x) + seed) + 1.0, ((seed + 1.0) + abs(src.y)) / mat(VertAnimWaveLength));
        float noise = d4FlowNoise(at, d4Time() * mat(VertAnimWaveSpeed));
        float a = v.color0().w;
        float flatten = (1.0 - (a * 0.199999988) * mat(VertAnimWaveAmp)) * p.z;
        float amount = (noise * mat(VertAnimWaveAmp) + mat(VertAnimWaveBias)) * a;
        p = float3(amount * n.x + p.x, amount * n.y + p.y,
                   amount * n.z + flatten * (1.0 - (a * 0.149999976) * mat(VertAnimNoiseIntensity)));
    }
};

/// `_vertanim_breathing`: the surface swells out from EnvBreathingCenter and
/// back on a sine, outside the sphere mask (soft by its softness); each
/// instance (its world rows' sum [inferred: a per-instance noise]) breathes at
/// its own phase and strength, faster or slower once the player is within
/// EnvPlayerDistance. The colour's alpha weighs it.
public struct VertexBreathing : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3 inst = float3(w0.w + w0.z, w1.w + w1.z, w2.w + w2.z);
        float noise = dot(inst, float3(0.330000013, 0.330000013, 0.330000013));
        float away = d4EnvLength(d4PlayerPosition() - inst) < mat(EnvPlayerDistance) ? 0.0 : 1.0;
        float speed = (mat(EnvSpeedBase) - mat(EnvSpeedWhenPlayerNear)) * away + mat(EnvSpeedWhenPlayerNear);
        float3 q = p - float3(mat(EnvBreathingCenterX), mat(EnvBreathingCenterY), mat(EnvBreathingCenterZ));
        float qq = dot(q, q);
        float outside = d4EnvSmooth((sqrt(qq) - mat(SphereMaskRadius)) / mat(SphereMaskSoftness));
        float pulse = sin(speed * (d4Time() + noise * 9.45600033)) * 0.5 + 0.5;
        float strength = (mat(EnvBreathingStrengthMax) - mat(EnvBreathingStrengthMin)) * saturate(noise) +
                         mat(EnvBreathingStrengthMin);
        p = (rsqrt(qq) * q) * ((((1.0 - outside) * v.color0().w) * pulse) * strength) + p;
    }
};

/// `scene_def_gbuff_tree_8_*_pbr` (the scene's SpeedTree 8 stand-ins): the
/// object-space position, uv0 raw and through transform 0.
public struct PositionUv0FirstUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(uv0, 0.0, 0.0));
        o.setTexcoord9(float4(d4UvTransform(0, uv0), 0.0, 0.0));
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_dissolve`: PropDissolveUvs's
/// position and box, uv0 raw, then the alpha-tested blend's maps from TEXCOORD10.
public struct PropLayered2DissolveUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float3x4 world = d4World();
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(d4BoxInWorld(world[0], world[1], world[2]));
        o.setTexcoord9(float4(uv0, 0.0, 0.0));
        o.setTexcoord10(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord11(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord12(float4(d4UvTransform(3, uv0), d4UvTransform(2, uv1)));
    }
};

/// The VAT one-layer blend: the four UV sets as they are, then transform 0 on uv0.
public struct VatLayered1Uvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord11(float4(d4UvTransform(0, uv0), 0.0, 0.0));
    }
};

/// The VAT one-layer blend that dissolves: PropDissolveUvs's position and box,
/// the four UV sets as they are, then transforms 0 and 1 on uv0.
public struct VatLayered1DissolveUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float3x4 world = d4World();
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(d4BoxInWorld(world[0], world[1], world[2]));
        o.setTexcoord9(float4(uv0, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord11(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord12(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord13(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
    }
};
