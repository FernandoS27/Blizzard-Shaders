// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex animations of P30's actor shaders (fork F), on the object root's
// vertex::IAnim step; their parameters by name.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// VertexNoiseDirectional with its noises through transforms of the
/// material's own: texture 100 through kNoise100, 99 through kNoise99
/// (`hero_opaque_vfxLayer`: 4 and 3).
public struct VertexNoiseDirectionalAt<let kNoise100 : int, let kNoise99 : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        VertexNoiseDirectionalOn<kNoise100, kNoise99, 0>.displace(v, last, position, normal);
    }
};

/// VertexNoiseDirectionalAt, its noises read through sampler kSampler (0 or
/// 1; `hollow_monster_opaque_pbr_vertAnim_noise_directional` shares the
/// wind's, 1).
public struct VertexNoiseDirectionalOn<let kNoise100 : int, let kNoise99 : int, let kSampler : int> : vertex::IAnim
{
    [ForceInline]
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 objectPos = v.position();
        float4 color = v.color0();
        float source = mat(VertAnimNoiseSource);
        float2 uv = mad(v.texcoord1().xy, float(source == 2.0),
                        mad(actor::boundsCylinderUv(objectPos), float(source == 0.0),
                            v.texcoord0().xy * float(source == 1.0)));
        float noise100, noise99;
        if (kSampler == 1)
        {
            noise100 = tex100.SampleLevel(d4Sampler1, uvTransform(kNoise100, uv), 0.0).x;
            noise99 = tex99.SampleLevel(d4Sampler1, uvTransform(kNoise99, uv), 0.0).x;
        }
        else
        {
            noise100 = tex100.SampleLevel(d4Sampler0, uvTransform(kNoise100, uv), 0.0).x;
            noise99 = tex99.SampleLevel(d4Sampler0, uvTransform(kNoise99, uv), 0.0).x;
        }
        float noise = saturate((noise100 * mat(VertAnimNoiseContrastFactor)) * noise99);
        float amount = (mat(VertAnimNoiseMax) - mat(VertAnimNoiseMin)) * noise + mat(VertAnimNoiseMin);
        float mode = mat(VertAnimNoiseDirection);
        float3 dir = mode == NoiseDirection.Position ? position
                   : mode == NoiseDirection.Normal ? normal
                   : mode == NoiseDirection.VertexColor ? mad(color.xyz, 2.0, -1.0)
                   : mode == NoiseDirection.Material ? float3(mat(VertAnimNoiseDirectionX), mat(VertAnimNoiseDirectionY), mat(VertAnimNoiseDirectionZ))
                   : normal;
        dir = dir + 9.99999975e-06;
        position = ((dir * color.w) * rsqrt(dot(dir, dir))) * amount + position;
    }
};

/// VertexPivotMovement where the program keeps no last pose: last frame's
/// position is this frame's (`mount_opaque_alphatest_iridescent_pivotmovement`).
public struct VertexPivotMovementOnce : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        VertexPivotMovement.displace(v, false, position, normal);
    }
};

/// A lattice point's direction in -1..1, x, y and z hashed at their own points.
float3 actorHashDir(float x, float y, float z)
{
    return mad(float3(hash(x), hash(y), hash(z)), 2.0, -1.0);
}

/// A smooth wander through the lattice points from ceil(@p x) on (y 777 and
/// z 666 points further), a cubic curve as the game spells its de Casteljau.
float3 actorWander(float x)
{
    float cell = ceil(x), along = frac(x);
    float3 c = actorHashDir(cell, cell + 777.0, cell + 666.0);
    float3 b = actorHashDir(cell + 1.0, cell + 778.0, cell + 667.0);
    float3 a = actorHashDir(cell + 2.0, cell + 779.0, cell + 668.0);
    float3 cb = c - b;
    float3 d = cb + c;
    float3 ab = along * (b - a) + a;
    float3 da = along * (a - d) + d;
    float3 dc = along * cb + c;
    float3 abd = (ab - da) * along + da;
    float3 dac = (da - dc) * along + dc;
    return (abd - dac) * along + dac;
}

/// `hero_opaque_twoEmissive_vertanim_pivotMove_Breathe`: each vertex turns
/// about its pivot (the vertex colour ×2−1 over the effect scale, from the
/// vertex) and moves away from the source, by an amount that breathes (a sine
/// staggered by the colour's alpha) and follows texture 97 read around a
/// circle. The turn's axis wanders over the actor's age, the move's direction
/// over time; the alpha (any above 0) gates it all. Last frame's pose takes
/// this frame's clock.
public struct VertexPivotMoveBreathe : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float time = scene::time();
        float3 axisWander = actorWander((appearance::age() + color.w) * mat(VertAnimPivotMoveRotationAxisWobbleSpeed));
        float3 spotWander = actorWander(mat(VertAnimPivotMoveLocationWobbleSpeed) * (time + color.w));
        float radius = (sin(mat(VertAnimPivotMoveTextureSpeed) * (time + color.w * 2500.0)) + 1.0) * 0.125 + 0.75;
        float around = (time + mat(VertAnimPivotMoveTimeOffset) * color.w) * mat(VertAnimPivotMoveTextureSpeed);
        float texture = tex97.SampleLevel(d4Sampler0, float2(sin(around) * radius, cos(around) * radius), 0.0).x;
        float breathe = mad(sin((mat(VertAnimPivotMoveTimeOffset) * color.w +
                                 sin((mat(VertAnimPivotMoveBreatheSpeed) * color.w) * (time + color.w * 50.0)) * 0.25) +
                                time * mat(VertAnimPivotMoveBreatheSpeed)),
                            0.5, 0.5);
        float amount = breathe * mat(VertAnimPivotMoveBreatheWeight) + texture * mat(VertAnimPivotMoveTextureWeight);
        float3 offset = mad(color.xyz, 2.0, -1.0) / mat(VertAnimPivotEffectScale);
        float3 axis = normalize(float3(mat(VertAnimPivotMoveRotationAxisX), mat(VertAnimPivotMoveRotationAxisY),
                                       mat(VertAnimPivotMoveRotationAxisZ)));
        vertex::AxisTurn turn = vertex::axisTurn(float3(0.0, 0.0, 0.0),
                                     normalize((mat(VertAnimPivotMoveRotationAxisWobbleAmount) * axisWander + axis) * amount + axis),
                                     mat(VertAnimPivotMoveRotationStrength) * amount);
        float3 source = float3(mat(VertAnimPivotMoveSourceX), mat(VertAnimPivotMoveSourceY), mat(VertAnimPivotMoveSourceZ));
        float3 move = (mat(VertAnimPivotMoveStrength) * amount) *
                      (normalize((position - offset) - source) + (spotWander * amount) * mat(VertAnimPivotMoveLocationWobbleAmount));
        position = (turn.spin(offset) + move) * ceil(color.w) + position;
    }
};

/// Transform @p transform on the UV set a `zSwitch UVsets` value picks, uv2 among them:
/// 0 uv0, 1 uv1, 2 uv2, any other none.
[ForceInline]
float2 windNoiseUvOfThree(VertexIn v, float set, int transform)
{
    return set == 0.0 ? uvTransform(transform, v.texcoord0().xy)
         : set == 1.0 ? uvTransform(transform, v.texcoord1().xy)
         : set == 2.0 ? uvTransform(transform, v.texcoord2().xy)
         : float2(0.0, 0.0);
}

/// `worldboss_wanderingDeath`: VertexWindNoise along the normal alone, its
/// noises and mask read on any of three UV sets.
public struct VertexWindNoiseNormal<let kNoise4 : int, let kNoise3 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x3 toObject = vertex::worldToObject();
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == OffsetSpace.Object ? offset : mul(toObject, offset);
        float2 wind = normalize(mul(toObject, vertex::worldWind()) + 0.00999999978).xy * mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);
        float3 reach = normal * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = mat(VertexNormalClampMinTo0VertexAnim) > 0.5 ? float3(0.0, 0.0, 0.0) : centre - reach;
        float noise = saturate((tex100.SampleLevel(d4Sampler1, windNoiseUvOfThree(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               tex99.SampleLevel(d4Sampler1, windNoiseUvOfThree(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = tex108.SampleLevel(d4Sampler0, windNoiseUvOfThree(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        position = (((centre + reach) - low) * noise + low) * mask + position;
    }
};

/// `HollowSwarmerSeed_sdr`'s noise place: the rest vertex's world position
/// from the object's origin raised half a unit, in view space (x, y).
float2 swarmerSeedPlace(VertexIn v)
{
    float3x4 world = draw::world();
    float4x4 view = scene::view();
    float3 worldPos = float3(vertex::applyRow(world[0], v.position().xyz), vertex::applyRow(world[1], v.position().xyz),
                             vertex::applyRow(world[2], v.position().xyz));
    float3 origin = float3(world[0].w, world[1].w, world[2].w + 0.5);
    float2 originView = float2(mad(view[0].z, origin.z, mad(view[0].y, origin.y, view[0].x * origin.x)),
                               mad(view[1].z, origin.z, mad(view[1].y, origin.y, view[1].x * origin.x)));
    float2 posView = float2(mad(view[0].z, worldPos.z, mad(view[0].y, worldPos.y, view[0].x * worldPos.x)),
                            mad(view[1].z, worldPos.z, mad(view[1].y, worldPos.y, view[1].x * worldPos.x)));
    return float2(((-view[0].w - originView.x) + view[0].w) + posView.x, ((-view[1].w - originView.y) + view[1].w) + posView.y);
}

/// The noise's UV: a tenth of the place, drifting with time.
float2 swarmerSeedUv(VertexIn v)
{
    float drift = scene::time() * 0.200000003;
    float2 place = swarmerSeedPlace(v);
    return float2(drift + place.x * 0.100000001, drift + place.y * 0.100000001);
}

/// `HollowSwarmerSeed_sdr`, unskinned: the seed swells along its normal by
/// texture 105's noise, weighted by uv1.x (none at 0, the most just above),
/// and the whole grows with Reveal. No last pose of its own.
public struct SwarmerSeedPose : vertex::IObjectPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        normal = v.normal().xyz;
        float u = v.texcoord1().x;
        float noise = tex105.SampleLevel(d4Sampler0, swarmerSeedUv(v), 0.0).x;
        float amount = (((1.0 - u) * 0.5) * ceil(u)) * (noise - 0.5);
        position = (amount * normal + v.position().xyz) * mat(Reveal);
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        return vertex::tangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w);
    }

};

// ---- P32 (fork F1) ----

namespace diablo4::vertex
{
/// VertexPulse's push of the vertex at @p position along @p normal (`hero_opaque_colorNoise_emissive_vertanim_pulse`
/// carries it to the pixel half too).
[ForceInline]
float3 pulseOffset(VertexIn v, float3 position, float3 normal)
{
    float4 color = v.color0();
    float3 toCentre = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - position;
    float dist = sqrt((toCentre.y * toCentre.y + toCentre.z * toCentre.z) + toCentre.x * toCentre.x);
    float rate = mat(UseVertexColorB) > 0.5 ? min(max(color.z, 0.0), 1.0) * 1.5 + 0.5 : 1.0;
    float t = scene::time() + mat(EnvVertexOffsetMultiplier) * color.x;
    float phase = (mat(VertexAnimationPulseRate) * t) * rate - mat(VertexAnimationPulseDistanceOffsetMultiplier) * dist;
    float amplitude = (mat(UseVertexColorG) > 0.5 ? min(max(color.y, 0.0), 1.0) * 1.75 + 0.25 : 1.0) *
                      mat(VertexAnimationPulseAmplitude);
    float mask = (mat(VertAnimDistanceMask) > 0.5 ? saturate(dist * 0.333333343) : 0.140000001) * color.w;
    float wave = cos(phase) * 0.25 + 0.245000005;
    return float3(((wave * normal.x) * amplitude) * mask, ((wave * normal.y) * amplitude) * mask, ((wave * normal.z) * amplitude) * mask);
}
} // namespace diablo4::vertex

/// `brambles_monster_opaque_pbr`: each vertex turns about its branch's pivot
/// (uv2.y, uv3) by a gust (texture 98) times the vertex rig's noise (texture
/// 97), about an axis that noise tips off the diagonal. uv1.x (at least 0.01)
/// is the branch's phase. The normal stays; last frame's pose takes last
/// frame's clock.
public struct VertexBrambles : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float t = last ? vertex::lastFrameTime() : scene::time();
        float speed = mat(VertAnimVRIGNoiseSpeed);
        float seed = vertex::animSeed();
        float phase = max(v.texcoord1().x, 0.00999999978);
        float cosTime = cos(t * 0.100000001), sinTime = sin(t * 0.100000001);
        float scroll = (t * 0.00999999978) * speed + seed;
        float radius = (phase + seed) * 0.300000012;
        float gust = tex98.SampleLevel(d4Sampler0, float2((phase + sinTime) + seed, (phase + cosTime) + seed), 0.0).x;
        float noise = tex97.SampleLevel(d4Sampler0, float2(mad(sinTime * speed, radius, scroll),
                                                           mad(cosTime * speed, radius, scroll)), 0.0).x;
        float3 dir = normalize(float3(phase, phase, phase));
        float push = noise * 5.0;
        float3 axis = normalize(float3(dir.x + (1.0 - push), dir.y - push, dir.z));
        float angle = (((gust + 1.0) * 0.300000012) * mat(VertAnimVRIGNoiseStrength)) * mad(noise, 2.0, -1.0);
        float3 bind = v.position().xyz;
        float3 pivot = float3(v.texcoord2().y, v.texcoord3().xy);
        float3 arm = bind - pivot;
        float cosAngle = cos(angle), sinAngle = sin(angle);
        position = ((((position - bind) + pivot) + cosAngle * arm) + sinAngle * cross(axis, arm)) +
                   (dot(arm, axis) * axis) * (1.0 - cosAngle);
    }
};

/// VertexWindNoise masked by texture 109 through its second mask's UV set
/// (`mount_hair_vertanim`).
public struct VertexWindNoiseMask2<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x3 toObject = vertex::worldToObject();
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == OffsetSpace.Object ? offset : mul(toObject, offset);
        float2 wind = normalize(mul(toObject, vertex::worldWind()) + 0.00999999978).xy * mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);

        float mode = mat(VertexMoveDirection);
        float3 dir = mode == MoveDirection.Normal ? normal
                   : mode == MoveDirection.Tangent ? F.tangent(v, last)
                   : mode == MoveDirection.VertexColor ? v.color0().xyz * 2.0 - 1.0
                   : normal;
        float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = mat(VertexNormalClampMinTo0VertexAnim) > 0.5 ? float3(0.0, 0.0, 0.0) : centre - reach;

        float noise = saturate((tex100.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               tex99.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = worldDyeMask.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask2), kMask), 0.0).x;
        position = (((centre + reach) - low) * noise + low) * mask + position;
    }
};

/// `hatred_monster_opaque_pbr`'s dissolve swipe (its material's, plus the
/// vertex colour's green) against the edge's width: the two smoothsteps either
/// side of the edge, as the game multiplies them out: (3 - 2 sideA), (3 - 2 sideB)
/// and (sideA sideB)^2.
struct HatredSwipe
{
    float swipe;
    float a, b, ab2;
};

[ForceInline]
HatredSwipe hatredSwipe(float4 color)
{
    HatredSwipe o;
    o.swipe = mat(HatredPorcgenDissolveSwipe) + color.y;
    float width = mat(AlphaDissolveEdgeWidth);
    float sideA = saturate((o.swipe - width) / (width * -0.5));
    float sideB = saturate(o.swipe / (width * 0.5));
    o.a = 3.0 - sideA * 2.0;
    o.b = 3.0 - sideB * 2.0;
    float sides = sideA * sideB;
    o.ab2 = sides * sides;
    return o;
}

/// `hatred_monster_opaque_pbr`: where the hatred add-on is on, the swipe's edge
/// pushes the vertex out along its normal; then the hatred dissolve's sines
/// (seeded by the actor's own offset, CBActor 58.w) move it along the normal,
/// louder away from the player, masked by the vertex colour's alpha. The edge
/// is the swipe's band times the colour's green and its alpha contribution.
/// Last frame's pose takes this frame's clock.
public struct VertexHatredMonster : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        HatredSwipe hatred = hatredSwipe(color);
        float edge = saturate((((hatred.a * color.y) * hatred.b) * mat(DissolveEdgeMaskAlphaContribution)) * hatred.ab2);
        float3 push = mat(EnableHatredAddonLerpFunction) > 0.5
                          ? (mat(VertexNormalOffsetIntensityVertexAnimation) * normal) * edge
                          : float3(0.0, 0.0, 0.0);
        float3 pushed = push + position;

        float time = scene::time();
        float variety = mat(VertAnimVariety);
        float3 rate = variety * vertex::kWindRateSpread + vertex::kWindRateBase;
        float3 phase = ((rate * time) * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 waves = sin(mat(VertAnimNoiseFrequency) * (vertex::animSeed() * variety + pushed) + phase);
        float3 waves2 = sin(waves * vertex::kWindHarmonics);
        float3x4 world = draw::world();
        float3 player = vertex::playerPosition();
        float3 fromPlayer = float3(
            (world[0].w - player.x) + mad(world[0].z, position.z, mad(world[0].y, position.y, world[0].x * position.x)),
            (world[1].w - player.y) + mad(world[1].z, position.z, mad(world[1].y, position.y, world[1].x * position.x)),
            (world[2].w - player.z) + mad(world[2].z, position.z, mad(world[2].y, position.y, world[2].x * position.x)));
        float near = saturate(vertex::envLength(fromPlayer) / mat(VertAnimNoiseAmplProximityDistance));
        float noise = vertex::windNoise(waves, waves2) + mat(VertAnimNoiseBias);
        float amplitude = vertex::windAmplitude(near);
        position = ((normal * color.w) * (amplitude * noise)) + pushed;
    }
};

/// The malignant tube's throb (`malignant_tube_vertex_offset_opaque_pbr`, before
/// the wind): a wave along the normal, the vertex colour's red its strength,
/// its blue (inverted) slowing it and its green offsetting its phase.
public struct VertexMalignantPulse : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float invBlue = min(max(1.0 - color.z, 0.0), 1.0);
        float phase = ((scene::time() * (invBlue + 0.5)) * mat(VertexAnimationPulseRate)) + (invBlue * 20.0 + 5.0) * color.y;
        float wave = cos(phase) * 0.25 + 0.245000005;
        position = (normal * color.x) * (wave * mat(VertexAnimationPulseAmplitude)) + position;
    }
};

// ---- P32 (fork F2) ----

/// `boss_duriel_abdomen`: the hurt actor's belly heaves along its normal. Its
/// damage (CBActor 59.x [inferred: its health, the damage rising as it falls
/// below two thirds]) sets the noise's speed between its bounds: texture 99,
/// through transform 7 and turned about by a tenth of the clock, -1..1 at the
/// intensity, masked by texture 108 through transform 11. Last frame's pose
/// takes last frame's clock.
public struct VertexDurielAbdomen : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float damage = saturate(1.5 - gActor[59].x * 1.5);
        float angle = (last ? vertex::lastFrameTime() : scene::time()) * 0.100000001;
        float speed = (mat(DamageVertAnimSpeedMax) - mat(DamageVertAnimSpeedMin)) * damage + mat(DamageVertAnimSpeedMin);
        float2 uv = uvTransform(7, v.texcoord0().xy);
        float noise = tex99.SampleLevel(d4Sampler1, float2(speed * sin(angle) + uv.x, speed * cos(angle) + uv.y), 0.0).x;
        noise = noise * 2.0 + -1.0;
        float mask = tex108.SampleLevel(d4Sampler0, uvTransform(11, v.texcoord0().xy), 0.0).x;
        position = (((damage * normal) * noise) * mat(VertAnimIntensity)) * mask + position;
    }
};

/// `vines_monster_opaque_pbr`: each vine sways along its normal by texture 99
/// read at a row its colour's alpha picks, scrolling with time, between the
/// noise's bounds, weighted by the colour's red times green. Last frame's pose
/// takes last frame's clock.
public struct VertexVines : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float t = last ? vertex::lastFrameTime() : scene::time();
        float row = color.w * 1000.0;
        float noise = tex99.SampleLevel(d4Sampler0, float2(row, (mat(VertAnimWindNoiseSpeed) * color.w) * t + row), 0.0).x;
        float amount = noise * (mat(VertAnimNoiseMax) - mat(VertAnimNoiseMin)) + mat(VertAnimNoiseMin);
        position = (normal * exp2(log2(color.y * color.x))) * amount + position;
    }
};
