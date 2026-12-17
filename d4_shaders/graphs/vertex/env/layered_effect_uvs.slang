// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the layered blends in graphs/env/layered/hatred.slang and
// graphs/env/layered/world_blend.slang (P30): their UV routings, the hatred's noise
// sway and the one-layer flutter.

#include "prelude.slangh"
__include "graphs/vertex/env/motion";
__include "graphs/vertex/env/scene_uvs";

/// `_worldPositionBlend`: uv0 raw, then transforms 0 and 1 on both sets.
public struct Layered2WorldBlendUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(vertex::uvPair(0, uv0, 0, uv1));
        o.setTexcoord9(vertex::uvPair(1, uv0, 1, uv1));
    }
};

/// The two-layer hatred blends: uv0 raw, the instance's TEXCOORD16, then
/// Layered2SoftBlendUvs's maps one interpolant up; the emissive permutation
/// carries the glow mask's transform 3 in the last lanes.
public struct Layered2HatredUvs<let kGlow : bool> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(vertex::uvPair(0, uv0, 0, uv1));
        o.setTexcoord10(vertex::uvPair(1, 2, uv0));
        o.setTexcoord11(float4(uvTransform(1, uv1), kGlow ? uvTransform(3, uv0) : float2(0.0, 0.0)));
    }
};

/// The one-layer animated blends: both raw sets, the instance's TEXCOORD16,
/// and kFirst's transform 0 on uv0 where the program carries it.
public struct Layered1VertAnimUvs<let kFirst : bool> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        UvSetsRaw.vertex(v, o);
        o.setTexcoord9(v.texcoord16());
        if (kFirst)
            o.setTexcoord10(float4(uvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// The hatred's sway (`*_vertAnim_hatred*`): three sines of the position, each
/// at its own rate, square into a noise that pushes the vertex along its
/// normal (the colour's alpha masks it); its amplitude runs from the near to
/// the distanced one over the proximity distance from the player. The pushed
/// vertex then turns about z and bobs, the colour's x weighing both.
public struct VertexHatredNoise : vertex::IAnim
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
        float offset = mat(Variety) * v.texcoord16().w + dot(position, position);
        float spin = cos(now * mat(EnvRotationSpeed) + offset) * mat(RotationMul);
        float3 pushed = (normal * v.color0().w) * (ampl * (noise + mat(VertAnimNoiseBias))) + position;
        float cosA = cos(spin), sinA = sin(spin);
        float wave = sin(now * mat(EnvVerticalSpeed) + offset) * mat(VerticalWaveMotionMul);
        float turnedX = dot(float2(pushed.x, pushed.z), float2(cosA, sinA));
        float turnedZ = dot(float2(pushed.x, pushed.z), float2(-sinA, cosA));
        position = float3(pushed.y - pushed.x, turnedX - pushed.y, (turnedZ - pushed.z) + wave) * v.color0().x + pushed;
    }
};

/// VertexBanner with its noise through transform kNoise (the one-layer
/// `_vertAnim` blend reads it through 0).
public struct VertexBannerAt<let kNoise : int> : vertex::IAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float wind = vertex::instanceWind(v).strength;
        float phase = (mat(RandomRange) * v.texcoord16().w + position.z) + (mat(VertAnimSpeed) * 0.5) * scene::time();
        float scroll = phase * vertex::kBannerScroll;
        float noise = vertex::noiseMap.SampleLevel(d4Sampler0, uvTransform(kNoise, float2(scroll + position.y, scroll + position.z)), 0.0).x - 0.5;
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

/// `scene_def_gbuff_layered_2_directional_blend_alphatest_vertAnim`: uv0 raw,
/// the instance's TEXCOORD16, then the alpha-tested blend's maps one interpolant up.
public struct Layered2AlphaTestVertAnimUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(vertex::uvPair(0, 1, uv0));
        o.setTexcoord10(vertex::uvPair(0, uv1, 2, uv0));
        o.setTexcoord11(vertex::uvPair(3, uv0, 2, uv1));
    }
};

/// The worms: uv0 raw, the instance's TEXCOORD16, transform 0 on uv0.
public struct Uv0InstanceFirstUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(float4(uvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

namespace diablo4::vertex
{
/// Two reads of the noise (texture 97) a half period apart along @p at, the
/// second faded in as the first wraps (the pixel side's flow blend).
[ForceInline]
float flowNoise(float2 at, float run)
{
    float phase0 = frac(run), phase1 = frac(run + 0.5);
    float readLate = vertex::noiseMap.SampleLevel(d4Sampler0, phase1 * -at, 0.0).x;
    float readEarly = vertex::noiseMap.SampleLevel(d4Sampler0, phase0 * -at, 0.0).x;
    return (readLate - readEarly) * abs((phase0 - 0.5) * 2.0) + readEarly;
}
} // namespace diablo4::vertex

/// The alpha-tested `_vertAnim` blends' wave: the flow noise over the
/// position's YZ in the appearance's extent, each instance offset by its
/// random, pushes the vertex along LocalDirectionXyz (or its normal), and the
/// wave and noise weights (the colour's alpha in) flatten its height.
public struct VertexFlowWave : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        // CBAppearance 6.y and .z [inferred: the appearance's extent along the wave].
        float extent = appearance::extentEnd() - appearance::extentStart();
        float half = extent * 0.5;
        float seed = v.texcoord16().w * vertex::kWaveSeedScale;
        float2 at = float2(abs((half + position.y) / extent), abs((half + position.z) / extent)) + seed;
        float run = scene::time() * (mat(VertAnimWaveSpeed) + seed);
        float phase0 = frac(run), phase1 = frac(run + 0.5);
        float2 wave = mat(VertAnimWaveLength) * at;
        float readLate = vertex::noiseMap.SampleLevel(d4Sampler0, phase1 * -at + wave, 0.0).x;
        float readEarly = vertex::noiseMap.SampleLevel(d4Sampler0, phase0 * -at + wave, 0.0).x;
        float triangle = abs((phase0 - 0.5) * 2.0);
        float noise = (readLate - readEarly) * triangle + readEarly;
        float ampW = mat(VertAnimWaveAmp) * v.color0().w;
        float noiseW = mat(VertAnimNoiseIntensity) * v.color0().w;
        float amount = (noise * 2.0 + -1.0) * noiseW + ((triangle * 0.5 + vertex::kWaveTriangleBias) + mat(VertAnimWaveBias)) * ampW;
        float3 dir = matOn(VertexAnimationUseVertNormal) ? normal : normalize(mat(LocalDirectionXyz).xyz * 2.0 + -1.0);
        float z = (position.z * (1.0 - ampW * vertex::kWaveFlatten)) * (1.0 - noiseW * vertex::kNoiseFlatten);
        position = float3(amount * dir.x + position.x, amount * dir.y + position.y, amount * dir.z + z);
    }
};

/// The worms' crawl: the flow noise over uv0 (uv1 with EnvUseSecondUVSet, or
/// the world's XY scaled with EnvUseWorldNoise), offset by the instance's
/// random and stretched along v by the wave length, pushes the vertex along
/// its normal; the colour's alpha weighs it and flattens the height.
public struct VertexWormCrawl : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 row0 = v.texcoord5(), row1 = v.texcoord6();
        float2 world = float2(mad(row0.z, position.z, mad(row0.y, position.y, row0.x * position.x)) + row0.w,
                              mad(row1.z, position.z, mad(row1.y, position.y, row1.x * position.x)) + row1.w);
        float2 uv = matOn(EnvUseSecondUVSet) ? v.texcoord1().xy : v.texcoord0().xy;
        float2 src = matOn(EnvUseWorldNoise) ? mat(EnvWorldNoiseMult) * world : uv;
        float seed = mat(RandomRange) * v.texcoord16().w;
        float2 at = float2((abs(src.x) + seed) + 1.0, ((seed + 1.0) + abs(src.y)) / mat(VertAnimWaveLength));
        float noise = vertex::flowNoise(at, scene::time() * mat(VertAnimWaveSpeed));
        float alpha = v.color0().w;
        float flatten = (1.0 - (alpha * vertex::kWaveFlatten) * mat(VertAnimWaveAmp)) * position.z;
        float amount = (noise * mat(VertAnimWaveAmp) + mat(VertAnimWaveBias)) * alpha;
        position = float3(amount * normal.x + position.x, amount * normal.y + position.y,
                   amount * normal.z + flatten * (1.0 - (alpha * vertex::kNoiseFlatten) * mat(VertAnimNoiseIntensity)));
    }
};

/// `_vertanim_breathing`: the surface swells out from EnvBreathingCenter and
/// back on a sine, outside the sphere mask (soft by its softness); each
/// instance (its world rows' sum [inferred: a per-instance noise]) breathes at
/// its own phase and strength, faster or slower once the player is within
/// EnvPlayerDistance. The colour's alpha weighs it.
public struct VertexBreathing : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float3 inst = float3(row0.w + row0.z, row1.w + row1.z, row2.w + row2.z);
        float noise = dot(inst, float3(vertex::kInstanceNoiseWeight, vertex::kInstanceNoiseWeight, vertex::kInstanceNoiseWeight));
        float away = vertex::envLength(scene::playerPosition() - inst) < mat(EnvPlayerDistance) ? 0.0 : 1.0;
        float speed = (mat(EnvSpeedBase) - mat(EnvSpeedWhenPlayerNear)) * away + mat(EnvSpeedWhenPlayerNear);
        float3 fromCentre = position - float3(mat(EnvBreathingCenterX), mat(EnvBreathingCenterY), mat(EnvBreathingCenterZ));
        float distSq = dot(fromCentre, fromCentre);
        float outside = vertex::envSmooth((sqrt(distSq) - mat(SphereMaskRadius)) / mat(SphereMaskSoftness));
        float pulse = sin(speed * (scene::time() + noise * vertex::kBreathPhaseScale)) * 0.5 + 0.5;
        float strength = (mat(EnvBreathingStrengthMax) - mat(EnvBreathingStrengthMin)) * saturate(noise) +
                         mat(EnvBreathingStrengthMin);
        position = (rsqrt(distSq) * fromCentre) * ((((1.0 - outside) * v.color0().w) * pulse) * strength) + position;
    }
};

/// `scene_def_gbuff_tree_8_*_pbr` (the scene's SpeedTree 8 stand-ins): the
/// object-space position, uv0 raw and through transform 0.
public struct PositionUv0FirstUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(uv0, 0.0, 0.0));
        o.setTexcoord9(float4(uvTransform(0, uv0), 0.0, 0.0));
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_dissolve`: PropDissolveUvs's
/// position and box, uv0 raw, then the alpha-tested blend's maps from TEXCOORD10.
public struct PropLayered2DissolveUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float3x4 world = draw::world();
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(vertex::boxInWorld(world[0], world[1], world[2]));
        o.setTexcoord9(float4(uv0, 0.0, 0.0));
        o.setTexcoord10(vertex::uvPair(0, 1, uv0));
        o.setTexcoord11(vertex::uvPair(0, uv1, 2, uv0));
        o.setTexcoord12(vertex::uvPair(3, uv0, 2, uv1));
    }
};

/// The VAT one-layer blend: the four UV sets as they are, then transform 0 on uv0.
public struct VatLayered1Uvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord11(float4(uvTransform(0, uv0), 0.0, 0.0));
    }
};

/// The VAT one-layer blend that dissolves: PropDissolveUvs's position and box,
/// the four UV sets as they are, then transforms 0 and 1 on uv0.
public struct VatLayered1DissolveUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float3x4 world = draw::world();
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(v.position());
        o.setTexcoord8(vertex::boxInWorld(world[0], world[1], world[2]));
        o.setTexcoord9(float4(uv0, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord11(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord12(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord13(vertex::uvPair(0, 1, uv0));
    }
};
