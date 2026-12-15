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
        VertexNoiseDirectionalOn<kNoise100, kNoise99, 0>.displace(v, last, p, n);
    }
};

/// VertexNoiseDirectionalAt, its noises read through sampler kSampler (0 or
/// 1; `hollow_monster_opaque_pbr_vertAnim_noise_directional` shares the
/// wind's, 1).
public struct VertexNoiseDirectionalOn<let kNoise100 : int, let kNoise99 : int, let kSampler : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    [ForceInline]
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 obj = v.position();
        float4 c = v.color0();
        float source = mat(VertAnimNoiseSource);
        float2 uv = mad(v.texcoord1().xy, float(source == 2.0),
                        mad(float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)), float(source == 0.0),
                            v.texcoord0().xy * float(source == 1.0)));
        float a, b;
        if (kSampler == 1)
        {
            a = tex100.SampleLevel(d4Sampler1, d4UvTransform(kNoise100, uv), 0.0).x;
            b = tex99.SampleLevel(d4Sampler1, d4UvTransform(kNoise99, uv), 0.0).x;
        }
        else
        {
            a = tex100.SampleLevel(d4Sampler0, d4UvTransform(kNoise100, uv), 0.0).x;
            b = tex99.SampleLevel(d4Sampler0, d4UvTransform(kNoise99, uv), 0.0).x;
        }
        float noise = saturate((a * mat(VertAnimNoiseContrastFactor)) * b);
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

/// Transform @p k on the UV set a `zSwitch UVsets` value picks, uv2 among them:
/// 0 uv0, 1 uv1, 2 uv2, any other none.
[ForceInline]
float2 windNoiseUvOfThree(D4VertexIn v, float set, int k)
{
    return set == 0.0   ? d4UvTransform(k, v.texcoord0().xy)
           : set == 1.0 ? d4UvTransform(k, v.texcoord1().xy)
           : set == 2.0 ? d4UvTransform(k, v.texcoord2().xy)
                        : float2(0.0, 0.0);
}

/// `worldboss_wanderingDeath`: VertexWindNoise along the normal alone, its
/// noises and mask read on any of three UV sets.
public struct VertexWindNoiseNormal<let kNoise4 : int, let kNoise3 : int, let kMask : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3x3 toObject = d4WorldToObject();
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == 1.0 ? offset : mul(toObject, offset);
        float2 wind = normalize(mul(toObject, d4WorldWind()) + 0.00999999978).xy * mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);
        float3 reach = n * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = mat(VertexNormalClampMinTo0VertexAnim) > 0.5 ? float3(0.0, 0.0, 0.0) : centre - reach;
        float noise = saturate((tex100.SampleLevel(d4Sampler1, windNoiseUvOfThree(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               tex99.SampleLevel(d4Sampler1, windNoiseUvOfThree(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = tex108.SampleLevel(d4Sampler0, windNoiseUvOfThree(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        p = (((centre + reach) - low) * noise + low) * mask + p;
    }
};

/// `HollowSwarmerSeed_sdr`'s noise place: the rest vertex's world position
/// from the object's origin raised half a unit, in view space (x, y).
float2 swarmerSeedPlace(D4VertexIn v)
{
    float3x4 world = d4World();
    float4x4 view = d4View();
    float3 at = float3(d4ApplyRow(world[0], v.position().xyz), d4ApplyRow(world[1], v.position().xyz),
                       d4ApplyRow(world[2], v.position().xyz));
    float3 origin = float3(world[0].w, world[1].w, world[2].w + 0.5);
    float2 o = float2(mad(view[0].z, origin.z, mad(view[0].y, origin.y, view[0].x * origin.x)),
                      mad(view[1].z, origin.z, mad(view[1].y, origin.y, view[1].x * origin.x)));
    float2 a = float2(mad(view[0].z, at.z, mad(view[0].y, at.y, view[0].x * at.x)),
                      mad(view[1].z, at.z, mad(view[1].y, at.y, view[1].x * at.x)));
    return float2(((-view[0].w - o.x) + view[0].w) + a.x, ((-view[1].w - o.y) + view[1].w) + a.y);
}

/// The noise's UV: a tenth of the place, drifting with time.
float2 swarmerSeedUv(D4VertexIn v)
{
    float drift = d4Time() * 0.200000003;
    float2 place = swarmerSeedPlace(v);
    return float2(drift + place.x * 0.100000001, drift + place.y * 0.100000001);
}

/// `HollowSwarmerSeed_sdr`, unskinned: the seed swells along its normal by
/// texture 105's noise, weighted by uv1.x (none at 0, the most just above),
/// and the whole grows with Reveal. No last pose of its own.
public struct SwarmerSeedPose : ID4ObjectPose
{
    public static void pose(D4VertexIn v, out float3 p, out float3 n)
    {
        n = v.normal().xyz;
        float u = v.texcoord1().x;
        float noise = tex105.SampleLevel(d4Sampler0, swarmerSeedUv(v), 0.0).x;
        float amount = (((1.0 - u) * 0.5) * ceil(u)) * (noise - 0.5);
        p = (amount * n + v.position().xyz) * mat(Reveal);
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        return d4TangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w);
    }

    public static float3 lastPosition(D4VertexIn v, float3 p) { return p; }
};

// ---- P32 (fork F1) ----

/// VertexPulse's push of the vertex at @p p along @p n (`hero_opaque_colorNoise_emissive_vertanim_pulse`
/// carries it to the pixel half too).
[ForceInline]
float3 d4PulseOffset(D4VertexIn v, float3 p, float3 n)
{
    float4 c = v.color0();
    float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - p;
    float dist = sqrt((d.y * d.y + d.z * d.z) + d.x * d.x);
    float rate = mat(UseVertexColorB) > 0.5 ? min(max(c.z, 0.0), 1.0) * 1.5 + 0.5 : 1.0;
    float t = d4Time() + mat(EnvVertexOffsetMultiplier) * c.x;
    float phase = (mat(VertexAnimationPulseRate) * t) * rate - mat(VertexAnimationPulseDistanceOffsetMultiplier) * dist;
    float amplitude = (mat(UseVertexColorG) > 0.5 ? min(max(c.y, 0.0), 1.0) * 1.75 + 0.25 : 1.0) *
                      mat(VertexAnimationPulseAmplitude);
    float mask = (mat(VertAnimDistanceMask) > 0.5 ? saturate(dist * 0.333333343) : 0.140000001) * c.w;
    float wave = cos(phase) * 0.25 + 0.245000005;
    return float3(((wave * n.x) * amplitude) * mask, ((wave * n.y) * amplitude) * mask, ((wave * n.z) * amplitude) * mask);
}

/// `brambles_monster_opaque_pbr`: each vertex turns about its branch's pivot
/// (uv2.y, uv3) by a gust (texture 98) times the vertex rig's noise (texture
/// 97), about an axis that noise tips off the diagonal. uv1.x (at least 0.01)
/// is the branch's phase. The normal stays; last frame's pose takes last
/// frame's clock.
public struct VertexBrambles : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float t = last ? d4LastFrameTime() : d4Time();
        float speed = mat(VertAnimVRIGNoiseSpeed);
        float seed = d4VertexAnimSeed();
        float phase = max(v.texcoord1().x, 0.00999999978);
        float c = cos(t * 0.100000001), s = sin(t * 0.100000001);
        float scroll = (t * 0.00999999978) * speed + seed;
        float k = (phase + seed) * 0.300000012;
        float gust = tex98.SampleLevel(d4Sampler0, float2((phase + s) + seed, (phase + c) + seed), 0.0).x;
        float noise = tex97.SampleLevel(d4Sampler0, float2(mad(s * speed, k, scroll), mad(c * speed, k, scroll)), 0.0).x;
        float3 dir = normalize(float3(phase, phase, phase));
        float push = noise * 5.0;
        float3 axis = normalize(float3(dir.x + (1.0 - push), dir.y - push, dir.z));
        float angle = (((gust + 1.0) * 0.300000012) * mat(VertAnimVRIGNoiseStrength)) * mad(noise, 2.0, -1.0);
        float3 bind = v.position().xyz;
        float3 pivot = float3(v.texcoord2().y, v.texcoord3().xy);
        float3 q = bind - pivot;
        float ca = cos(angle), sa = sin(angle);
        p = ((((p - bind) + pivot) + ca * q) + sa * cross(axis, q)) + (dot(q, axis) * axis) * (1.0 - ca);
    }
};

/// VertexWindNoise masked by texture 109 through its second mask's UV set
/// (`mount_hair_vertanim`).
public struct VertexWindNoiseMask2<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float3x3 toObject = d4WorldToObject();
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == 1.0 ? offset : mul(toObject, offset);
        float2 wind = normalize(mul(toObject, d4WorldWind()) + 0.00999999978).xy * mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);

        float mode = mat(VertexMoveDirection);
        float3 dir = mode == 0.0   ? n
                     : mode == 1.0 ? F.tangent(v, last)
                     : mode == 2.0 ? v.color0().xyz * 2.0 - 1.0
                                   : n;
        float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = mat(VertexNormalClampMinTo0VertexAnim) > 0.5 ? float3(0.0, 0.0, 0.0) : centre - reach;

        float noise = saturate((tex100.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               tex99.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = worldDyeMask.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask2), kMask), 0.0).x;
        p = (((centre + reach) - low) * noise + low) * mask + p;
    }
};

/// `hatred_monster_opaque_pbr`'s dissolve swipe (its material's, plus the
/// vertex colour's green) against the edge's width: the two smoothsteps either
/// side of the edge, as the game multiplies them out: (3 - 2 s1), (3 - 2 s2)
/// and (s1 s2)^2.
struct HatredSwipe
{
    float swipe;
    float a, b, ab2;
};

[ForceInline]
HatredSwipe hatredSwipe(float4 c)
{
    HatredSwipe h;
    h.swipe = mat(HatredPorcgenDissolveSwipe) + c.y;
    float w = mat(AlphaDissolveEdgeWidth);
    float s1 = saturate((h.swipe - w) / (w * -0.5));
    float s2 = saturate(h.swipe / (w * 0.5));
    h.a = 3.0 - s1 * 2.0;
    h.b = 3.0 - s2 * 2.0;
    float s = s1 * s2;
    h.ab2 = s * s;
    return h;
}

/// `hatred_monster_opaque_pbr`: where the hatred add-on is on, the swipe's edge
/// pushes the vertex out along its normal; then the hatred dissolve's sines
/// (seeded by the actor's own offset, CBActor 58.w) move it along the normal,
/// louder away from the player, masked by the vertex colour's alpha. The edge
/// is the swipe's band times the colour's green and its alpha contribution.
/// Last frame's pose takes this frame's clock.
public struct VertexHatredMonster : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 c = v.color0();
        HatredSwipe h = hatredSwipe(c);
        float edge = saturate((((h.a * c.y) * h.b) * mat(DissolveEdgeMaskAlphaContribution)) * h.ab2);
        float3 push = mat(EnableHatredAddonLerpFunction) > 0.5
                          ? (mat(VertexNormalOffsetIntensityVertexAnimation) * n) * edge
                          : float3(0.0, 0.0, 0.0);
        float3 q = push + p;

        float t = d4Time();
        float variety = mat(VertAnimVariety);
        float3 rate = variety * float3(0.993103981, 0.960434973, 0.0464029908) +
                      float3(0.00689599989, 0.0395650007, 0.953597009);
        float3 phase = ((rate * t) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 s = sin(mat(VertAnimNoiseFrequency) * (d4VertexAnimSeed() * variety + q) + phase);
        float3 s2 = sin(s * float3(0.206890807, 1.18696213, 2.86079097));
        float3x4 w = d4World();
        float3 player = d4PlayerPosition();
        float3 d = float3((w[0].w - player.x) + mad(w[0].z, p.z, mad(w[0].y, p.y, w[0].x * p.x)),
                          (w[1].w - player.y) + mad(w[1].z, p.z, mad(w[1].y, p.y, w[1].x * p.x)),
                          (w[2].w - player.z) + mad(w[2].z, p.z, mad(w[2].y, p.y, w[2].x * p.x)));
        float near = saturate(d4EnvLength(d) / mat(VertAnimNoiseAmplProximityDistance));
        float noise = (dot(s2, s2) * 0.166666999 + dot(s, s) * 0.333332986) + mat(VertAnimNoiseBias);
        float amplitude = mat(VertAnimNoiseAmplProximity) > 0.5
                              ? (mat(VertAnimNoiseAmplDistanced) - mat(VertAnimNoiseAmpl)) * near + mat(VertAnimNoiseAmpl)
                              : mat(VertAnimNoiseAmpl);
        p = ((n * c.w) * (amplitude * noise)) + q;
    }
};

/// The malignant tube's throb (`malignant_tube_vertex_offset_opaque_pbr`, before
/// the wind): a wave along the normal, the vertex colour's red its strength,
/// its blue (inverted) slowing it and its green offsetting its phase.
public struct VertexMalignantPulse : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 c = v.color0();
        float k = min(max(1.0 - c.z, 0.0), 1.0);
        float phase = ((d4Time() * (k + 0.5)) * mat(VertexAnimationPulseRate)) + (k * 20.0 + 5.0) * c.y;
        float wave = cos(phase) * 0.25 + 0.245000005;
        p = (n * c.x) * (wave * mat(VertexAnimationPulseAmplitude)) + p;
    }
};

// ---- P32 (fork F2) ----

/// `boss_duriel_abdomen`: the hurt actor's belly heaves along its normal. Its
/// damage (CBActor 59.x [inferred: its health, the damage rising as it falls
/// below two thirds]) sets the noise's speed between its bounds: texture 99,
/// through transform 7 and turned about by a tenth of the clock, -1..1 at the
/// intensity, masked by texture 108 through transform 11. Last frame's pose
/// takes last frame's clock.
public struct VertexDurielAbdomen : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float damage = saturate(1.5 - gActor[59].x * 1.5);
        float angle = (last ? d4LastFrameTime() : d4Time()) * 0.100000001;
        float speed = (mat(DamageVertAnimSpeedMax) - mat(DamageVertAnimSpeedMin)) * damage + mat(DamageVertAnimSpeedMin);
        float2 uv = d4UvTransform(7, v.texcoord0().xy);
        float noise = tex99.SampleLevel(d4Sampler1, float2(speed * sin(angle) + uv.x, speed * cos(angle) + uv.y), 0.0).x;
        noise = noise * 2.0 + -1.0;
        float mask = tex108.SampleLevel(d4Sampler0, d4UvTransform(11, v.texcoord0().xy), 0.0).x;
        p = (((damage * n) * noise) * mat(VertAnimIntensity)) * mask + p;
    }
};

/// `vines_monster_opaque_pbr`: each vine sways along its normal by texture 99
/// read at a row its colour's alpha picks, scrolling with time, between the
/// noise's bounds, weighted by the colour's red times green. Last frame's pose
/// takes last frame's clock.
public struct VertexVines : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 c = v.color0();
        float t = last ? d4LastFrameTime() : d4Time();
        float row = c.w * 1000.0;
        float noise = tex99.SampleLevel(d4Sampler0, float2(row, (mat(VertAnimWindNoiseSpeed) * c.w) * t + row), 0.0).x;
        float amount = noise * (mat(VertAnimNoiseMax) - mat(VertAnimNoiseMin)) + mat(VertAnimNoiseMin);
        p = (n * exp2(log2(c.y * c.x))) * amount + p;
    }
};
