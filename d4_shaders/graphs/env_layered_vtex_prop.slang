// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' two-layer directional blend over the terrain's virtual texture
// (`prop_def_gbuff_layered_2_directional_blend_vtex`): the terrain's program
// with layer 1 on the first two UV sets and no HSV shift.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvLayered2VtexProp : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 mask = d4Sample(tex108, uv);
        float strokes = d4Sample(tex159, uv * mat(LayeredPaintstrokesTiling)).x;
        float edgeCurve = saturate((mask.x - 0.5) * 2.0);
        float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                               ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                         (3.0 - edgeCurve * 2.0) + uv.y
                               : uv.y;
        float3 baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);
        float2 uv1 = mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
                     d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord8().xy, i.texcoord8().zw);

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        bool vtexOn = d4VirtualTexture().w > 0.0;
        float2 vtUv = saturate(mul(float2x4(d4VirtualTextureU(), d4VirtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * d4VirtualTexture().xy;
        float2 g = d4GradientScale();
        float2 dx = g.x * d4DdxCoarse(scaled), dy = g.y * d4DdyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        D4VirtualTexel fine = d4VirtualTexel(vtUv, trunc(lod)), coarse = d4VirtualTexel(vtUv, trunc(lod) + 1.0);

        // It shows where the base normal faces its direction, above its height.
        float height2 = mat(LayeredDirectionalHeightIntensity2);
        float facing2 = saturate(saturate(exp2(log2(saturate(
            (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(baseNormal, i)))) +
             mat(LayeredDirectionalBias2)) * 2.0)))));
        float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                           ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
        float blend = saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) +
                                                           height2)) *
                               mat(LayeredDirectionalPower2)) * mask1B;

        // Its normal, from world to tangent space, over layer 1's and the base's.
        float3 vn = mul((float3x3)d4View(), d4CacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float4 t = i.viewTangent();
        float3 vt = mul(float3x3(t.xyz, cross(i.viewNormal(), t.xyz) * t.w, i.viewNormal()), vn);
        float3 n1 = d4UnpackNormal(d4Sample(tex47, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + baseNormal.xy) + blend * (vt.xy - n1.xy) - strength * baseNormal.xy;
        float nz = ((n1.z - baseNormal.z) + blend * (vt.z - n1.z)) * strength + baseNormal.z;
        float3 viewNormal = d4TangentToView(vtexOn ? normalize(float3(nxy, nz)) : baseNormal, i);

        float3 color1 = d4Sample(tex11, uv1).rgb;
        float3 vtColor = lerp(d4CacheAlbedo(fine.albedo), d4CacheAlbedo(coarse.albedo), mipBlend);
        float3 color = vtexOn ? lerp(color1, vtColor, blend) : color1;
        float directional =
            d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ)),
                         d4ViewToWorld(viewNormal), mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
            mat(LayeredDirectionalOpacity);
        color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);
        color = saturate(mat(EnvAlbedoBrightness) * color);
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float rough1 = d4Sample(tex112, uv1).x;
        float rough = vtexOn ? lerp(rough1, lerp(fine.roughMetal.x, coarse.roughMetal.x, mipBlend), blend) : rough1;
        float metal1 = mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness);
        float metalValue = (vtexOn ? lerp(metal1, lerp(fine.roughMetal.y, coarse.roughMetal.y, mipBlend), blend) : metal1) +
                           (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0);
        float flags = vtexOn ? blend * ((fine.flagsAo.x - 0.5) + mipBlend * (coarse.flagsAo.x - fine.flagsAo.x)) + 0.5 : 0.5;
        float ao = vtexOn ? blend * ((fine.flagsAo.y - mask.y) + mipBlend * (coarse.flagsAo.y - fine.flagsAo.y)) + mask.y
                          : mask.y;

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(rough, mat(EnvRoughnessLerp));
        s.metal = round(saturate(flags) * 31.0) * 0.00392156886 +
                  round(saturate(saturate(metalValue) * 1.20000005) * 7.0) * 0.125490203;
        s.ao = saturate(lerp(1.0, ao, mat(EnvAOFromMask1Influence)));
        s.normal = viewNormal;
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }
};
