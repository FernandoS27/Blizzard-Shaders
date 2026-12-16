// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P31's layered blends (fork B) that the UV list
// (env_basic_extra_uvs.slang) cannot route: the world-Z emissive box and the
// hatred's sway on a prop.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `scene_def_global_layered_directional_worldZEmissive_masking_boundingBox`: the
/// object-space position, the box in world space, both raw sets, then
/// Layered2WorldZGradientUvs's box edge and position two interpolants down.
public struct Layered1WorldZBoxUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float4 p = v.position();
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        o.setTexcoord7(p);
        o.setTexcoord8(vertex::boxInWorld(row0, row1, row2));
        o.setTexcoord9(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));

        float3 up = mad(v.texcoord15().xyz, mat(SecondLayerFlip) * 2.0 + -1.0, 0.0);
        float3 side = clamp(float3(sign(up)), 0.0, 1.0);
        bool custom = mat(UseCustomBBox) > 0.5;
        float3 high = custom ? float3(mat(CustomBBoxXMax), mat(CustomBBoxYMax), mat(CustomBBoxZMax)) : actor::boundsMax().xyz;
        float3 low = custom ? float3(mat(CustomBBoxXMin), mat(CustomBBoxYMin), mat(CustomBBoxZMin)) : actor::boundsMin().xyz;
        float3 edge = vertex::worldTurn(row0, row1, row2, lerp(low, high, side));
        float3 at = vertex::worldTurn(row0, row1, row2, p.xyz);
        o.setTexcoord11(float4(edge, at.x));
        o.setTexcoord12(float4(at.yz, 0.0, 0.0));
    }
};

/// VertexHatredNoise on a prop (`prop_def_gbuff_2layer_flowmap_blend_vertAnim_hatred`):
/// the variety's offset from the actor's value (CBActor 58.w) for the instance's
/// TEXCOORD16.w, and the distance to the player through the object's world rows.
public struct VertexPropHatredNoise : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float variety = mat(VertAnimVariety);
        float seed = gActor[58].w;
        float now = scene::time();
        float3 rate = (variety * vertex::kWindRateSpread + vertex::kWindRateBase) * now;
        float3 phase = (rate * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 waves = sin(mat(VertAnimNoiseFrequency) * (seed * variety + position) + phase);
        float3x4 world = draw::world();
        float4 row0 = world[0], row1 = world[1], row2 = world[2];
        float3 player = vertex::playerPosition();
        float3 fromPlayer = float3((row0.w - player.x) + mad(row0.z, position.z, mad(row0.y, position.y, row0.x * position.x)),
                                   (row1.w - player.y) + mad(row1.z, position.z, mad(row1.y, position.y, row1.x * position.x)),
                                   (row2.w - player.z) + mad(row2.z, position.z, mad(row2.y, position.y, row2.x * position.x)));
        float3 waves2 = sin(waves * vertex::kWindHarmonics);
        float near = saturate(vertex::envLength(fromPlayer) / mat(VertAnimNoiseAmplProximityDistance));
        float noise = vertex::windNoise(waves, waves2);
        float ampl = vertex::windAmplitude(near);
        float offset = mat(Variety) * seed + dot(position, position);
        float spin = cos(now * mat(EnvRotationSpeed) + offset) * mat(RotationMul);
        float3 pushed = (normal * v.color0().w) * (ampl * (noise + mat(VertAnimNoiseBias))) + position;
        float cosA = cos(spin), sinA = sin(spin);
        float wave = sin(now * mat(EnvVerticalSpeed) + offset) * mat(VerticalWaveMotionMul);
        float turnedX = dot(float2(pushed.x, pushed.z), float2(cosA, sinA));
        float turnedZ = dot(float2(pushed.x, pushed.z), float2(-sinA, cosA));
        position = float3(pushed.y - pushed.x, turnedX - pushed.y, (turnedZ - pushed.z) + wave) * v.color0().x + pushed;
    }
};
