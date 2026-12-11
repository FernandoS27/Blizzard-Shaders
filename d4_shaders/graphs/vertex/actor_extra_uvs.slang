// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P30's actor shaders (fork F) that ActorUvs and the
// env list do not route.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The actors' raw halves and the raw normal at TEXCOORD kNormal, to lead an
/// env list (EnvUvList) of the transforms after them.
public struct ActorRawNormalAt<let kNormal : int> : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        d4ActorRaw(v, o);
        d4SetActorTexcoord(o, kNormal, float4(v.normal().xyz, 0.0));
    }
};

/// `pet_spiritborn_ruler_dissolve`: ActorUvs<11, 11>, the actor's dissolve
/// [inferred: CBActor 0.x, as the VFX actors'] on TEXCOORD3 in place of the
/// fade, and on TEXCOORD18 the cylinder's cap weight (the skinned normal's
/// component along the projection axis, squared) and whether the vertex sits
/// above the height cutoff (z over the bounds' half height, to 0..1).
public struct RulerDissolveUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        ActorUvs<11, 11>.vertex(v, o);
        o.setTexcoord3(float4(gActor[0].x, 0.0, 0.0, 0.0));
        float3x4 skin = d4BlendBones(gBones, v.blendIndices(), v.blendWeight());
        float3 p = mul(skin, v.position());
        float3 n = mul((float3x3)skin, v.normal().xyz);
        float axis = mat(CylindricalUVProjectionDirection);
        float along = axis == 0.0 ? n.z : (axis == 1.0 ? n.y : (axis == 2.0 ? n.x : n.z));
        float halfHeight = (d4BoundsMax().z - d4BoundsMin().z) * 0.5;
        o.setTexcoord18(float4(along * along, ceil(((p.z / halfHeight) * 0.5 + 0.5) - mat(HeightCutoff)), 0.0, 0.0));
    }
};

/// `hero_opaque_cloth_twitch`: ActorUvs<10, 12>, then the eye's twitch on
/// TEXCOORD17. Texture 109 through transform 11 holds the twitch's mask (x)
/// and its direction (yz, about 0.5); the mask seeds a hash and offsets the
/// jitter's phase. Transform 2's UV, moved by the twitch, rides in yz, the
/// mask's sign in x.
public struct ClothTwitchUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        ActorUvs<10, 12>.vertex(v, o);
        float2 uv0 = v.texcoord0().xy;
        float2 at = d4UvTransform(11, uv0);
        float mask = worldDyeMask.SampleLevel(d4Sampler1, at, 0.0).x;
        float2 dir = worldDyeMask.SampleLevel(d4Sampler0, at, 0.0).yz - 0.5;
        float t = d4Time() * mat(EyeballTwitchSpeed);
        float hash = actorHash(mask);
        float phase = mask + t * 2.0;
        float hi = (min(max(sin(phase), -1.0), 1.0) + 1.0) * 0.075000003 + 0.150000006;
        float lo = (min(max(cos(phase), -1.0), 1.0) + 1.0) * 0.075000003 + -0.300000012;
        float a = min(max(sin((min(max(mask * 2.0, 0.0), 1.0) + 2.0) * t), lo), hi);
        float b = min(max(cos((t * 4.0) * hash), lo), hi);
        float c = cos(t * 150.0), s = sin(t * 150.0);
        float q = (min(max(cos(mask * t), -1.0), 1.0) + 1.0) * 0.0599999987 + -0.0599999987;
        float k = 0.0399999991 - min(max(phase, 0.0), 2.0) * asfloat(0x3BF5C28Eu);
        float m = abs(a) / hi;
        float2 uv = d4UvTransform(2, uv0);
        o.setTexcoord17(float4(float(sign(mask)),
                               (uv.x - ((dir.x * 0.0799999982) * q) * m) + (k * a + c * 0.000150000007) * mat(EyeballTwitchScale),
                               (uv.y - ((dir.y * -0.0799999982) * q) * m) + (k * b + (c + s) * 0.000150000007) *
                                                                                 mat(EyeballTwitchScale),
                               0.0));
    }
};
