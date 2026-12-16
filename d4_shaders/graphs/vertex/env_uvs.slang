// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the environment's basic-template variants (P23, fork
// A): which UV goes where through which of the material's transforms, and the
// pulsing props' offset. On instanced_vs (scene pieces) and object_vs (props).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

[ForceInline]
void d4SetEnvTexcoord(inout D4Interpolants o, int index, float4 value)
{
    switch (index)
    {
    case 7: o.setTexcoord7(value); break;
    case 8: o.setTexcoord8(value); break;
    case 9: o.setTexcoord9(value); break;
    case 10: o.setTexcoord10(value); break;
    case 11: o.setTexcoord11(value); break;
    case 12: o.setTexcoord12(value); break;
    default: o.setTexcoord13(value); break;
    }
}

/// What leads a program's transformed UVs.
public interface IEnvRawUvs
{
    static void raw(D4VertexIn v, inout D4Interpolants o);
}

public struct RawNone : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o) {}
}

/// uv0 at TEXCOORD7.
public struct RawUv0 : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o) { o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0)); }
}

/// uv0 at TEXCOORD7, uv1 at TEXCOORD8.
public struct RawUv01 : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
    }
}

/// The object-space position at TEXCOORD7, and the vertex colour in linear on
/// COLOR0 where the program carries it (the root's fade then on COLOR1).
public struct RawPosition : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
#ifdef D4_IO_AT_COLOR1
        float4 c = v.color0();
        o.setColor0(float4(d4GammaDecode(c.xyz), c.w));
#endif
        o.setTexcoord7(v.position());
    }
}

/// uv0 at TEXCOORD7, the instance's TEXCOORD16 at TEXCOORD8.
public struct RawUv0Instance : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
    }
}

/// R's raw sets, then the first kCount transforms on uv0, two to an
/// interpolant from TEXCOORD kFirst (an odd count's last lanes 0).
public struct Uv0Transforms<R : IEnvRawUvs, let kFirst : int, let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        R.raw(v, o);
        float2 uv0 = v.texcoord0().xy;
        int at = kFirst;
        for (int k = 0; k < kCount; k += 2)
        {
            float2 second = k + 1 < kCount ? d4UvTransform(k + 1, uv0) : float2(0.0, 0.0);
            d4SetEnvTexcoord(o, at++, float4(d4UvTransform(k, uv0), second));
        }
    }
};

/// Where the flickering emissives take their seed: the sum of the object's
/// world position.
public interface IEnvOrigin
{
    static float3 origin(D4VertexIn v);
}

public struct InstanceOrigin : IEnvOrigin
{
    public static float3 origin(D4VertexIn v) { return float3(v.texcoord5().w, v.texcoord6().w, v.texcoord7().w); }
}

public struct ObjectOrigin : IEnvOrigin
{
    public static float3 origin(D4VertexIn v)
    {
        float3x4 world = d4World();
        return float3(world[0].w, world[1].w, world[2].w);
    }
};

/// BlendDirUvs, and the flicker's seed at TEXCOORD10.
public struct BlendDirSeedUvs<S : IEnvOrigin> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        BlendDirUvs.vertex(v, o);
        o.setTexcoord10(float4(dot(S.origin(v), float3(1.0, 1.0, 1.0)), 0.0, 0.0, 0.0));
    }
};

/// The translucent surfaces' sets (`*_PhysicalTranslucency`, the legendary
/// fish): transforms 0 and 1 on uv0, 2 and 1 on uv1, then 3.. on uv0 from
/// TEXCOORD9.
public struct Uv1PairUvs<let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord8(float4(d4UvTransform(2, uv1), d4UvTransform(1, uv1)));
        int at = 9;
        for (int k = 3; k < kCount; k += 2)
        {
            float2 second = k + 1 < kCount ? d4UvTransform(k + 1, uv0) : float2(0.0, 0.0);
            d4SetEnvTexcoord(o, at++, float4(d4UvTransform(k, uv0), second));
        }
    }
};

/// Glass and the parallax: transforms 0 to 2 on uv0, 2 and 1 on uv1, then 3..
/// on uv0 (each map its own set where StandardTextureUVType says).
public struct GlassUvs<let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord8(float4(d4UvTransform(2, uv0), d4UvTransform(2, uv1)));
        o.setTexcoord9(float4(d4UvTransform(1, uv1), d4UvTransform(3, uv0)));
        int at = 10;
        for (int k = 4; k < kCount; k += 2)
        {
            float2 second = k + 1 < kCount ? d4UvTransform(k + 1, uv0) : float2(0.0, 0.0);
            d4SetEnvTexcoord(o, at++, float4(d4UvTransform(k, uv0), second));
        }
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vtex_emissive`: uv0 raw, and
/// the first transform on both UVs.
public struct VtexEmissiveUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(0, uv1)));
    }
};

/// The pulsing emissives' VertexOffset, added to the skinned position (this
/// frame's and last frame's): as given where zSwitchActorOffsetSpace is 1,
/// else from the world into the object's space.
float3 d4EnvVertexOffset(float3x3 worldToObject)
{
    float3 offset = float3(mat(VertexOffsetX), mat(VertexOffsetY), mat(VertexOffsetZ));
    return mat(ZSwitchActorOffsetSpace) == 1.0 ? offset : mul(worldToObject, offset);
}

/// CBCommon 52..54 [inferred: the world's inverse rotation, rows as stored;
/// only this offset reads them].
float3x3 d4WorldToObject() { return float3x3(gCommon[52].xyz, gCommon[53].xyz, gCommon[54].xyz); }

public struct PropVertexOffset : ID4VertexAnim
{
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        position = d4EnvVertexOffset(d4WorldToObject()) + position;
    }
};

/// The instanced pieces take the world into object space through the
/// transposed normal matrix (TEXCOORD13..15).
public struct InstanceVertexOffset : ID4VertexAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        position = d4EnvVertexOffset(transpose(float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz))) + position;
    }
};
