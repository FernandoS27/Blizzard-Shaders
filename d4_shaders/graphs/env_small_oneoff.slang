// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Small one-off shaders on the vertex normal or one normal map: debug, blockout
// and test colours, a fake shadow blob, a blood decal and a web.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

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
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float third = sampleMap(tex159, uv).x;
        float second = sampleMap(tex160, uv).x;
        float first = sampleMap(tex161, uv).x;
        float grey = 0.100000001;
        if (mat(LayeredMetalFinish) == 0.0)
            grey = first;
        else if (mat(LayeredMetalFinish) == 1.0)
            grey = second;
        else if (mat(LayeredMetalFinish) == 2.0)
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
    public static Surface evaluate(Interpolants i)
    {
        float3 v = normalize(-i.viewPosition());
        float rim = saturate(abs(dot(v, i.viewNormal())) * 10.0);
        float a = sampleMap(albedo, i.texcoord7().xy).w * i.color0().x * rim;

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
    public static Surface evaluate(Interpolants i)
    {
        float shown = mat(IGCScalarFrame) < sampleMap(tex86, i.texcoord7().zw).x ? 1.0 : 0.0;

        Surface s;
        s.albedo = float3(0.0619070008, 0.0, 0.0);
        s.roughness = 0.150000006;
        s.metal = 0.0117647061;
        s.ao = 1.0;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, i.texcoord7().xy).xy), i);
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
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float3 geomNormal = i.viewNormal();
        float2 uv = uv8.zw + mat(WebStretchAmount) * (geomNormal.xy * 2.0 - 1.0);
        float3 n = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        float3 v = normalize(-i.viewPosition());
        float f = saturate(pow(abs(dot(v, geomNormal) * dot(v, n)), mat(FresnelPower)));
        float rim = lerp(1.0 - f, f, mat(FresnelInverse));
        float mask = saturate((sampleMap(albedo, uv).x * sampleMap(tex11, uv).x) * sampleMap(tex108, uv9.zw).x);
        float a = (((i.color0().w * i.color1().x) * mask) * rim) * mat(AlphaBrightnessGlobal);

        Surface s;
        s.albedo = mat(Color).xyz;
        s.roughness = sampleMap(roughness, uv).x;
        s.metal = gbuffer::encodeMetal(sampleMap(metal, uv8.xy).x);
        s.ao = sampleMap(ao, uv9.xy).x;
        s.normal = n;
        s.emission = sampleMap(tex86, i.texcoord10().xy).x;
        s.coverage = 1.0;
        s.alpha = a >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
};
