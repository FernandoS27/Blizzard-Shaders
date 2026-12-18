// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The water's vertex halves (V5 round 4, layer 18) where its opaque siblings' do not serve:
// the ripple field's uv, the ice's packed lists on a stretched uv0, the simulation's fresnel.

#include "prelude.slangh"
__include "graphs/vertex/env/effect_uvs";

namespace diablo4::water
{
/// The scale along each object axis of the 3×3 in rows @p r0..@p r2: its columns' lengths.
float3 columnScale(float4 r0, float4 r1, float4 r2)
{
    return float3(sqrt(r0.x * r0.x + r1.x * r1.x + r2.x * r2.x), sqrt(r0.y * r0.y + r1.y * r1.y + r2.y * r2.y),
                  sqrt(r0.z * r0.z + r1.z * r1.z + r2.z * r2.z));
}

/// uv0 stretched as BasicUvScaleUvs stretches it: u by @p scale along the tangent, v along
/// the bitangent.
float2 stretchedUv0(VertexIn v, float3 scale)
{
    float3 tangent = v.tangent().xyz;
    return v.texcoord0().xy * float2(vertex::dominantScale(tangent, scale),
                                     vertex::dominantScale(cross(v.normal().xyz, tangent), scale));
}

/// A packed list's half (vertex::listHalf) with @p uv0 for the mesh's uv0.
float2 stretchedHalf(VertexIn v, float2 uv0, int code)
{
    if (code >= vertex::kListTransform)
        return uvTransform((code - vertex::kListTransform) >> 1, (code & 1) != 0 ? v.texcoord1().xy : uv0);
    if (code == vertex::kListUv0)
        return uv0;
    return vertex::listHalf(v, code);
}

/// What the IGC blood's held simulations bake beside their positions, at the same texel
/// (texture 15) [inferred: per-vertex values the pixel half lerps its depth by].
public property Texture2D<float4> heldValuesMap { get { return tex15; } }

/// A world point's uv in the ripple field (pass texture 20), v flipped.
float2 rippleUv(float2 world)
{
    float4 field = scene::rippleField();
    return float2((world.x - field.z) * field.y + 0.5, 0.5 - (world.y - field.w) * field.y);
}
} // namespace diablo4::water

/// What stretches a list's uv0: the object's scale.
public interface IWaterUvScale
{
    static float3 scale(VertexIn v);
}

/// The instance's rows' scale (the scene's pieces).
public struct WaterInstanceScale : IWaterUvScale
{
    public static float3 scale(VertexIn v) { return water::columnScale(v.texcoord5(), v.texcoord6(), v.texcoord7()); }
};

/// The object's world rows' scale (the props).
public struct WaterObjectScale : IWaterUvScale
{
    public static float3 scale(VertexIn v)
    {
        float3x4 world = draw::world();
        return water::columnScale(world[0], world[1], world[2]);
    }
};

/// The ice's lists: EnvUvList's routing, its uv0 stretched by S.
public struct WaterStretchedList<S : IWaterUvScale, R : IEnvRawUvs, let kFirst : int, let kHalves : int, let kC0 : int,
                                 let kC1 : int, let kC2 : int, let kC3 : int, let kC4 : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float2 uv0 = water::stretchedUv0(v, S.scale(v));
        int codes[5] = { kC0, kC1, kC2, kC3, kC4 };
        [ForceUnroll]
        for (int halfAt = 0; halfAt < kHalves; halfAt += 2)
        {
            int firstCode = vertex::listCode(codes, halfAt), secondCode = vertex::listCode(codes, halfAt + 1);
            float4 value;
            if (firstCode > vertex::kListAnimated && firstCode < vertex::kListUv2)
                value = vertex::listValue(v, firstCode, secondCode);
            else
                value = float4(water::stretchedHalf(v, uv0, firstCode), water::stretchedHalf(v, uv0, secondCode));
            o.setTexcoord(kFirst + halfAt / 2, value);
        }
    }
};

/// Where a water vertex is in the world (its xy and z).
public interface IWaterWorld
{
    static float3 world(VertexIn v);
}

/// Skinned through the palette, then the object's world rows.
public struct WaterWorldSkinned : IWaterWorld
{
    public static float3 world(VertexIn v)
    {
        float3 p = mul(vertex::blendBones(gBones, v.blendIndices(), v.blendWeight()), v.position());
        float3x4 rows = draw::world();
        return float3(vertex::applyRow(rows[0], p), vertex::applyRow(rows[1], p), vertex::applyRow(rows[2], p));
    }
};

/// At rest, through the object's world rows.
public struct WaterWorldRest : IWaterWorld
{
    public static float3 world(VertexIn v)
    {
        float3 p = v.position().xyz;
        float3x4 rows = draw::world();
        return float3(vertex::applyRow(rows[0], p), vertex::applyRow(rows[1], p), vertex::applyRow(rows[2], p));
    }
};

/// Through the instance's rows.
public struct WaterWorldInstance : IWaterWorld
{
    public static float3 world(VertexIn v)
    {
        float3 p = v.position().xyz;
        return float3(vertex::applyRow(v.texcoord5(), p), vertex::applyRow(v.texcoord6(), p),
                      vertex::applyRow(v.texcoord7(), p));
    }
};

/// The scene's water: the ripple field's uv at TEXCOORD7, then G's sets.
public struct WaterRippleUvs<W : IWaterWorld, G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(float4(water::rippleUv(W.world(v).xy), 0.0, 0.0));
        G.vertex(v, o);
    }
};

/// `scene_def_gwatr_rising`: G's sets, then at TEXCOORD11 how calm the water is at the
/// vertex's height, from the material's start to its end.
public struct WaterRisingUvs<W : IWaterWorld, G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float start = mat(EnvCalmWaterStart);
        float t = saturate((W.world(v).z - start) / (mat(EnvCalmWaterEnd) - start));
        o.setTexcoord11(float4(t * t * (3.0 - t * 2.0), 0.0, 0.0, 0.0)); // formula: smoothstep's
    }
};

/// `prop_water_liquid_dissolve_skinned`'s waves: two noises (98 at transform 5 and 97 at
/// transform 3, each on the set its switch names) make a wave in [-1, 1]. The vertex moves along
/// its normal by the wave plus an offset and up by the wave plus another, under the mask (108 at
/// transform 9) and the vertex colour's alpha.
public struct VertexLiquidWaves : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        float2 uvA = uvTransform(5, mat(UVSetNoise2) == UvSet.Second ? uv1 : uv0);
        float2 uvB = uvTransform(3, mat(UVSetNoise1) == UvSet.Second ? uv1 : uv0);
        float wave = vertex::gustMap.SampleLevel(d4Sampler1, uvA, 0.0).x * 2.0 *
                     vertex::noiseMap.SampleLevel(d4Sampler1, uvB, 0.0).x - 1.0;
        float3 along = normal * mat(WavesAlongNormalsIntensity) * (wave + mat(WavesAlongNormalsOffset));
        float up = mat(WavesVerticalIntensity) * (mat(WavesVerticalOffset) + wave);
        float weight = vertex::maskMap.SampleLevel(d4Sampler0, uvTransform(9, uv0), 0.0).x * v.color0().w;
        position += float3(along.x, along.y, along.z + up) * weight;
    }
};

/// The blood wave's fresnel: the alpha's alone (x).
public struct WaterFresnelAlpha : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(vfxFresnelTerm(log2(facing), mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse)), 0.0, 0.0,
                      0.0);
    }
};

/// `vfx_actor_unique_worldSpaceLiquid`: S's raw halves and kCount pairs from TEXCOORD8 as
/// windNoisePairs reads kUv1At and kUv1Of; no vertex colour, no fresnel.
public struct WaterVfxPairs<S : IVfxActorSpace, let kCount : int, let kUv1At : int, let kUv1Of : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        S.raw(v, o);
        windNoisePairs(v, o, 8, kCount, kUv1At, kUv1Of);
    }
};

/// The IGC blood's held simulations (`IGC_actor_*_blood_*VAT`): the values at the simulation's
/// texel, xyz at TEXCOORD7 with x again in its w, and yz again at TEXCOORD8 where the program
/// carries them.
public struct WaterHeldValuesUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float4 s = water::heldValuesMap.SampleLevel(d4Sampler0, VfxSimulationPose.uv(v), 0.0);
        o.setTexcoord7(s.xyzx);
        o.setTexcoord8(float4(s.yz, 0.0, 0.0));
    }
};

/// The simulated water (`vfx_actor_gBufferWater_simulation_lit_pbr_water`): VfxSimulationUvs's
/// emissive fresnel alone, at TEXCOORD8.
public struct WaterSimulationUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        float3 p, n;
        VfxSimulationPose.pose(v, p, n);
        float l = log2(vfxVertexFacing(draw::world(), p, v.normal().xyz));
        o.setTexcoord8(float4(vfxFresnelTerm(l, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                             mat(FresnelInverseEmissive)), 0.0, 0.0, 0.0));
    }
};
