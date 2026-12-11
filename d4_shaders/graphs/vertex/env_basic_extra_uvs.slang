// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P30's env_basic shaders (fork E). Most differ only in
// which UV goes where through which transform, so one graph takes the routing
// as a list of codes (tools/d4_shaders_cfg.py writes them from a readable
// list); the animated ones add their step on the roots' animated forms.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

[ForceInline]
void d4SetListTexcoord(inout D4Interpolants o, int n, float4 value)
{
    switch (n)
    {
    case 7: o.setTexcoord7(value); break;
    case 8: o.setTexcoord8(value); break;
    case 9: o.setTexcoord9(value); break;
    case 10: o.setTexcoord10(value); break;
    case 11: o.setTexcoord11(value); break;
    case 12: o.setTexcoord12(value); break;
    case 13: o.setTexcoord13(value); break;
    case 14: o.setTexcoord14(value); break;
    case 15: o.setTexcoord15(value); break;
    case 16: o.setTexcoord16(value); break;
    case 17: o.setTexcoord17(value); break;
    case 18: o.setTexcoord18(value); break;
    case 19: o.setTexcoord19(value); break;
    case 20: o.setTexcoord20(value); break;
    default: o.setTexcoord21(value); break;
    }
}

/// A half's code: 0 zeros, 1 uv0, 2 uv1, 11 uv2 and 12 uv3 as they are,
/// 16 + 2k + s transform k on UV set s.
[ForceInline]
float2 d4ListHalf(D4VertexIn v, int code)
{
    if (code >= 16)
        return d4UvTransform((code - 16) >> 1, (code & 1) != 0 ? v.texcoord1().xy : v.texcoord0().xy);
    if (code == 1)
        return v.texcoord0().xy;
    if (code == 2)
        return v.texcoord1().xy;
    if (code == 11)
        return v.texcoord2().xy;
    if (code == 12)
        return v.texcoord3().xy;
    return float2(0.0, 0.0);
}

/// An interpolant's value: a whole one where its first code is 4..15 (the
/// object-space position, the instance's TEXCOORD16, the raw normal, the
/// appearance's box in world space from the instance's or the object's rows,
/// the flicker seed from either's origin), else its two halves.
[ForceInline]
float4 d4ListValue(D4VertexIn v, int a, int b)
{
    switch (a)
    {
    case 4: return v.position();
    case 5: return v.texcoord16();
    case 6: return float4(v.normal().xyz, 0.0);
    case 7: return d4BoxInWorld(v.texcoord5(), v.texcoord6(), v.texcoord7());
    case 8:
    {
        float3x4 world = d4World();
        return d4BoxInWorld(world[0], world[1], world[2]);
    }
    case 9: return float4(dot(InstanceOrigin.origin(v), float3(1.0, 1.0, 1.0)), 0.0, 0.0, 0.0);
    case 10: return float4(dot(ObjectOrigin.origin(v), float3(1.0, 1.0, 1.0)), 0.0, 0.0, 0.0);
    default: return float4(d4ListHalf(v, a), d4ListHalf(v, b));
    }
}

/// R's leads, then kHalves halves from TEXCOORD kFirst, two to an interpolant,
/// their codes six bits each, five to an int (code 3 leaves the interpolant
/// to the animation's graph).
public struct EnvUvList<R : IEnvRawUvs, let kFirst : int, let kHalves : int, let kC0 : int, let kC1 : int, let kC2 : int,
                        let kC3 : int, let kC4 : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        R.raw(v, o);
        int codes[5] = { kC0, kC1, kC2, kC3, kC4 };
        [ForceUnroll]
        for (int h = 0; h < kHalves; h += 2)
        {
            int a = (codes[h / 5] >> (6 * (h % 5))) & 63;
            int b = (codes[(h + 1) / 5] >> (6 * ((h + 1) % 5))) & 63;
            if (a != 3)
                d4SetListTexcoord(o, kFirst + h / 2, d4ListValue(v, a, b));
        }
    }
};

/// The vertex colour in linear on COLOR0 (the root's fade then on COLOR1).
public struct RawLinearColor : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        float4 c = v.color0();
        o.setColor0(float4(pow(c.xyz, 2.2), c.w));
    }
};

/// The hatred dissolve's world permutation (`prop_def_gbuff_hatred_dissolve_world`):
/// G's sets, then at TEXCOORD kAt a number in [0, 1) hashed from the object's
/// position at the variation's scale (Layered2VariationUvs hashes the
/// instance's so), and the flicker.
public struct HatredWorldUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3x4 world = d4World();
        float3 cell = frac(float3(world[0].w, world[1].w, world[2].w) * mat(EnvWorldSpaceVariationScale));
        float sum = dot(cell, float3(1.0, 1.0, 1.0));
        float period = dot(float2(sum, sum), float2(23.1406918, 2.66514421)) * 256.0 + 1.00000001e-07;
        d4SetListTexcoord(o, kAt, float4(frac(cos(fmod(123456792.0, period))), d4HatredFlicker(), 0.0));
    }
};
