// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P31's layered blends (fork B) that the UV list
// (env_basic_extra_uvs.slang) cannot route: the world-Z emissive box and the
// hatred's sway on a prop.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `scene_def_global_layered_directional_worldZEmissive_masking_boundingBox`: the
/// object-space position, the box in world space, both raw sets, then
/// Layered2WorldZGradientUvs's box edge and position two interpolants down.
public struct Layered1WorldZBoxUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float4 p = v.position();
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        o.setTexcoord7(p);
        o.setTexcoord8(d4BoxInWorld(w0, w1, w2));
        o.setTexcoord9(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));

        float3 up = mad(v.texcoord15().xyz, mat(SecondLayerFlip) * 2.0 + -1.0, 0.0);
        float3 side = clamp(float3(sign(up)), 0.0, 1.0);
        bool custom = mat(UseCustomBBox) > 0.5;
        float3 high = custom ? float3(mat(CustomBBoxXMax), mat(CustomBBoxYMax), mat(CustomBBoxZMax)) : d4BoundsMax().xyz;
        float3 low = custom ? float3(mat(CustomBBoxXMin), mat(CustomBBoxYMin), mat(CustomBBoxZMin)) : d4BoundsMin().xyz;
        float3 edge = d4WorldTurn(w0, w1, w2, lerp(low, high, side));
        float3 at = d4WorldTurn(w0, w1, w2, p.xyz);
        o.setTexcoord11(float4(edge, at.x));
        o.setTexcoord12(float4(at.yz, 0.0, 0.0));
    }
};

/// VertexHatredNoise on a prop (`prop_def_gbuff_2layer_flowmap_blend_vertAnim_hatred`):
/// the variety's offset from the actor's value (CBActor 58.w) for the instance's
/// TEXCOORD16.w, and the distance to the player through the object's world rows.
public struct VertexPropHatredNoise : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float variety = mat(VertAnimVariety);
        float seed = gActor[58].w;
        float t = d4Time();
        float3 rate = (variety * float3(0.993103981, 0.960434973, 0.0464029908) +
                       float3(0.00689599989, 0.0395650007, 0.953597009)) * t;
        float3 phase = (rate * mat(VertAnimSpeed)) / max(variety, 1.0);
        float3 s = sin(mat(VertAnimNoiseFrequency) * (seed * variety + p) + phase);
        float3x4 world = d4World();
        float4 w0 = world[0], w1 = world[1], w2 = world[2];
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
        float offset = mat(Variety) * seed + dot(p, p);
        float spin = cos(t * mat(EnvRotationSpeed) + offset) * mat(RotationMul);
        float3 q = (n * v.color0().w) * (ampl * (noise + mat(VertAnimNoiseBias))) + p;
        float c = cos(spin), sn = sin(spin);
        float wave = sin(t * mat(EnvVerticalSpeed) + offset) * mat(VerticalWaveMotionMul);
        float rx = dot(float2(q.x, q.z), float2(c, sn));
        float rz = dot(float2(q.x, q.z), float2(-sn, c));
        p = float3(q.y - q.x, rx - q.y, (rz - q.z) + wave) * v.color0().x + q;
    }
};
