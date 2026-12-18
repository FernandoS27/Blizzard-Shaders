// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' water (V5 round 4, layer 18): `scene_def_gwatr_water`. A normal map dragged along
// a flow map, a detail normal and the ripples' height field bend the scene behind, which the
// water lying behind the surface dims.

#include "prelude.slangh"

namespace diablo4::water
{
/// The normal map the flow drags [inferred: tex47].
public property Texture2D<float4> flowNormalMap { get { return tex47; } }

/// The ripples' normal before it is normalised: the height field's slopes over this z.
public static const float kRippleFlatness = 0.1;

/// The ripples' tangent-space normal at @p uv: the height field (pass texture 20) differenced
/// one texel (CBStatic 33.x) along v and along u, v's slope first as the programs take it.
float3 rippleNormal(float2 uv)
{
    float texel = scene::rippleField().x;
    float h = pass20.Sample(passSampler3, uv).x;
    float alongU = pass20.Sample(passSampler3, float2(texel + uv.x, uv.y)).x - h;
    float alongV = pass20.Sample(passSampler3, float2(uv.x, texel + uv.y)).x - h;
    return normalize(float3(alongV, alongU, kRippleFlatness));
}

/// @p map's normal at @p uv dragged along the flow map at @p flowUv in two phases half a
/// period apart, crossfaded.
float3 flowedNormal(Texture2D<float4> map, float2 uv, float2 flowUv)
{
    float phase = scene::time() * mat(FlowSpeed);
    float phaseA = frac(phase), phaseB = frac(phase + 0.5);
    float2 flow = toSigned(sampleMap(flowMap, flowUv).xy) * -mat(FlowPower);
    float3 a = unpackNormal(sampleMap(map, flow * phaseB + uv).xy);
    float3 b = unpackNormal(sampleMap(map, flow * phaseA + uv).xy);
    return lerp(b, a, abs((phaseA - 0.5) * 2.0));
}
} // namespace diablo4::water

/// Where `scene_def_gwatr_water`'s vertex half put its uvs: the normal's and the flow's in
/// TEXCOORD8, the detail normal's in TEXCOORD9, the ripples' in TEXCOORD7.
public struct WaterRippledUvs
{
    public static float2 normal(Interpolants i) { return i.texcoord8().xy; }
    public static float2 flow(Interpolants i) { return i.texcoord8().zw; }
    public static float2 detail(Interpolants i) { return i.texcoord9().xy; }
    public static float2 ripple(Interpolants i) { return i.texcoord7().xy; }
};

/// `scene_def_gwatr_water`: the flowed normal, the detail normal and the ripples bend the
/// scene behind, dimmed by the water behind the surface; blended by its soft edge.
public struct WaterRippled : IViewGraph
{
    static const float kRoughness = 0.05;
    static const float kSoftSharpness = 5.0;

    public static Surface evaluate(Interpolants i)
    {
        float3 n = normalize(water::flowedNormal(water::flowNormalMap, WaterRippledUvs.normal(i), WaterRippledUvs.flow(i)) +
                             unpackNormal(sampleMap(normal, WaterRippledUvs.detail(i)).xy) +
                             water::rippleNormal(WaterRippledUvs.ripple(i)));
        float3 viewNormal = tangentToView(n, i);
        float viewZ = i.viewPosition().z;
        float2 uv = water::refractedUv(water::screenUv(i), viewNormal, viewZ);
        Surface s;
        s.albedo = water::refracted(uv) *
                   water::absorbed(water::thickness(uv, viewZ) * water::kNegLog2ETenfold, mat(WaterTranslucency).xyz);
        s.roughness = kRoughness;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = viewNormal;
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = water::softEdge(i, kSoftSharpness);
        return s;
    }
};
