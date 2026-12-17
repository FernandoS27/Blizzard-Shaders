// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Small one-off shaders on the vertex normal or one normal map: debug, blockout
// and test colours, a fake shadow blob, a blood decal and a web.

#include "prelude.slangh"

/// The debug programs' sets: the albedo (and the blood's normal) on TEXCOORD7.xy,
/// the blood's reveal on its zw.
struct DebugLayout
{
    static float2 albedo(Interpolants i) { return i.texcoord7().xy; }
    static float2 reveal(Interpolants i) { return i.texcoord7().zw; }
};

/// The transmissive web's sets: metal and the web's maps on TEXCOORD8, the occlusion
/// and the mask on 9, the glow on 10.xy.
struct TransmissiveUvs
{
    float2 metal, web, ao, mask, emissive;

    __init(Interpolants i)
    {
        split(i.texcoord8(), metal, web);
        split(i.texcoord9(), ao, mask);
        emissive = i.texcoord10().xy;
    }
};

/// `IGC_inarius_debug_pbr`: the tint alone, rough, bare and dark.
public struct EnvIgcDebug : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        s.albedo = mat(ColorGlobalTint).xyz;
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `Character_Blockout`: every channel a material value.
public struct EnvCharacterBlockout : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        s.albedo = mat(Color).xyz;
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(Emissive);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `_auto_test`: a grey from one of three maps, picked by `LayeredMetalFinish`
/// (0, 1 or 2), else 0.1.
public struct EnvAutoTest : IViewGraph
{
    static const float kNoGrey = 0.1;

    public static Surface evaluate(Interpolants i)
    {
        float2 uv = DebugLayout.albedo(i);
        float third = sampleMap(env::autoTestMap3, uv).x;
        float second = sampleMap(env::autoTestMap2, uv).x;
        float first = sampleMap(env::autoTestMap1, uv).x;
        float grey = kNoGrey;
        if (mat(LayeredMetalFinish) == MetalLayer.First)
            grey = first;
        else if (mat(LayeredMetalFinish) == MetalLayer.Second)
            grey = second;
        else if (mat(LayeredMetalFinish) == MetalLayer.Third)
            grey = third;

        Surface s;
        s.albedo = float3(grey, grey, grey);
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `npc_fakeshadow_vertexalpha_dither_skin`: a black blob whose alpha (the map's,
/// the vertex colour's and a rim that fades edge-on) is dithered as hair's is.
public struct EnvNpcFakeShadow : IViewGraph
{
    /// The rim fades out over the last tenth toward edge-on.
    static const float kRimSharpness = 10.0;

    public static Surface evaluate(Interpolants i)
    {
        float3 v = normalize(-i.viewPosition());
        float rim = saturate(abs(dot(v, i.viewNormal())) * kRimSharpness);
        float a = sampleMap(albedo, DebugLayout.albedo(i)).w * i.color0().x * rim;

        Surface s;
        s.albedo = float3(0.0, 0.0, 0.0);
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = hairDither(a, i.position().xy);
        return s;
    }
};

/// `SFD_blood_scalar_map_reveal`: dark blood, shown where its map passes
/// `IGCScalarFrame`. RT2.y is the packed byte (specular 3, not metal).
public struct EnvBloodScalarReveal : IViewGraph
{
    static const float kBloodRed = 0.061907;
    static const float kBloodRoughness = 0.15;
    /// 3/255: the packed byte's specular 3.
    static const float kBloodSpecular = 0.011764706;

    public static Surface evaluate(Interpolants i)
    {
        float shown = mat(IGCScalarFrame) < sampleMap(emissiveMaskMap, DebugLayout.reveal(i)).x ? 1.0 : 0.0;

        Surface s;
        s.albedo = float3(kBloodRed, 0.0, 0.0);
        s.roughness = kBloodRoughness;
        s.metal = kBloodSpecular;
        s.ao = 1.0;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, DebugLayout.albedo(i)).xy), i);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = saturate(shown);
        return s;
    }
};

/// `actor_opaque_transmissive_fresnel_mask`: a web in the material's colour, its maps
/// stretched along the vertex normal, kept by dither where the vertex colours, a mask and
/// the fresnel (or its inverse) of both normals hold it.
public struct EnvActorTransmissiveFresnelMask : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        TransmissiveUvs at = TransmissiveUvs(i);
        float3 geomNormal = i.viewNormal();
        float2 uv = at.web + mat(WebStretchAmount) * toSigned(geomNormal.xy);
        float3 n = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        float3 v = normalize(-i.viewPosition());
        float f = saturate(pow(abs(dot(v, geomNormal) * dot(v, n)), mat(FresnelPower)));
        float rim = lerp(1.0 - f, f, mat(FresnelInverse));
        float mask = saturate((sampleMap(albedo, uv).x * sampleMap(env::webDetailMap, uv).x) * sampleMap(env::webMaskMap, at.mask).x);
        float a = (((i.color0().w * i.color1().x) * mask) * rim) * mat(AlphaBrightnessGlobal);

        Surface s;
        s.albedo = mat(Color).xyz;
        s.roughness = sampleMap(roughness, uv).x;
        s.metal = gbuffer::encodeMetal(sampleMap(metal, at.metal).x);
        s.ao = sampleMap(ao, at.ao).x;
        s.normal = n;
        s.emission = sampleMap(emissiveMaskMap, at.emissive).x;
        s.coverage = 1.0;
        s.alpha = a >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
};
