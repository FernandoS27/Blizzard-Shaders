// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's one-layer directional blend
// (`scene_def_gbuff_layered_directional_blend`, its pivot-swing and its
// emissive-mult variants).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifndef D4_S_rampSampler
#define D4_S_rampSampler s0
#endif
/// The sampler the char's colour ramp is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_rampSampler, 2)]]
#endif
SamplerState rampSampler : register(D4_S_rampSampler);

/// The layer's texels where the blend reads them. @c metal is before the
/// mask's edges add to it; @c strength how far its normal overwrites the base's.
struct D4Layer1
{
    float3 normal;
    float strength;
    float3 albedo;
    float rough;
    float metal;
};

/// The layer's UV: the set its switch picks, scaled and tiled.
float2 d4Layer1Uv(float2 first, float2 second)
{
    return mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
           d4LayerUv(mat(LayeredTileableUvSwitch), first, second);
}

/// The layer tiled over the UV set its switch picks.
D4Layer1 d4TiledLayer1(float2 first, float2 second) { return d4Layer1At(d4Layer1Uv(first, second)); }

/// The layer's texels at @p uv1.
D4Layer1 d4Layer1At(float2 uv1)
{
    D4Layer1 l;
    l.normal = d4UnpackNormal(d4Sample(tex47, uv1).xy);
    l.strength = mat(EnvNormalBlendOverwriteStrength);
    l.albedo = d4Sample(tex11, uv1).rgb;
    l.rough = d4Sample(tex112, uv1).x;
    l.metal = mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness);
    return l;
}

/// What the variants finish from: the surface with its albedo the directional
/// colour, before the brightness.
struct D4Layered1
{
    D4Surface s;
    float4 mask;
    float3 worldNormal;
    float threshold;
    float3 tinted;  ///< the layer's albedo with the edge and cavity tints, before the directional colour
};

/// A layer over a base normal map: the mask's edges and cavities tint
/// it and raise its roughness, and the surface takes a colour where it faces a
/// direction. No world dye. @p clampRough: the roughness saturated before its
/// lerp (the world-position blends write it unclamped).
D4Layered1 d4EnvLayered1Base(D4Interpolants i, float2 uv, D4Layer1 layer, bool clampRough = true)
{
    float4 mask = d4Sample(tex108, uv);
    float strokes = d4Sample(tex159, mat(LayeredPaintstrokesTiling) * uv).x;
    float edgeCurve = saturate((mask.x - 0.5) * 2.0);
    float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                           ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                     (3.0 - edgeCurve * 2.0) + uv.y
                           : uv.y;

    // The layer's normal laid over the base, then towards the layer by the overwrite strength.
    float3 n1 = layer.normal;
    float3 baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);
    float strength = layer.strength;
    float2 nxy = (baseNormal.xy + n1.xy) - strength * baseNormal.xy;
    float nz = strength * (n1.z - baseNormal.z) + baseNormal.z;
    float3 surfaceNormal = normalize(float3(nxy, nz));
    float3 worldNormal = d4ViewToWorld(d4TangentToView(surfaceNormal, i));

    float edge = d4SmoothScaled(
        saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
        mat(LayeredEdgeColorOpacity));
    float cavity = d4SmoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                  mat(LayeredCavityColorOpacity));
    float3 color = lerp(layer.albedo, mat(LayeredEdgeColor).xyz, edge);
    color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
    float directional =
        d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ)),
                     worldNormal, mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
        mat(LayeredDirectionalOpacity);

    float cavityCurve = saturate(mask.x * 2.0);
    float edgeRough = saturate(
        d4SmoothScaled(saturate(((2.0 - mask.y) - cavityCurve * cavityCurve * (3.0 - cavityCurve * 2.0) -
                                 mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)) +
        saturate(d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))));
    float layerRough = mat(LayeredRoughnessMultiplier) * layer.rough;

    D4Layered1 l;
    l.mask = mask;
    l.worldNormal = worldNormal;
    l.threshold = d4DitherThreshold(i.position().xy);
    l.tinted = color;
    l.s.albedo = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                            : color);
    float rough = lerp(layerRough, saturate(layerRough + edgeRough), edgeRough);
    l.s.roughness = d4RoughnessLerp(clampRough ? saturate(rough) : rough, mat(EnvRoughnessLerp));
    l.s.metal = saturate(saturate(layer.metal + (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0)) *
                         1.20000005);
    l.s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
    l.s.normal = surfaceNormal;
    l.s.emission = 0.0;
    l.s.coverage = d4DitherVisible(i, l.threshold);
    l.s.alpha = 0.0;
    return l;
}

/// Helltide's desaturation of the finished albedo.
float3 d4Helltide(float3 color)
{
    return lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
}

public D4Surface d4EnvLayered1(D4Interpolants i)
{
    D4Surface s = d4EnvLayered1Base(i, i.texcoord7().xy, d4TiledLayer1(i.texcoord7().xy, i.texcoord8().xy)).s;
    s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
    return s;
}

public struct EnvLayered1Directional : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered1(i); }
};

/// `_vertAnim_worldpivotswing`: its vertex program hides a swinging piece by
/// passing TEXCOORD10.x >= .y.
public struct EnvLayered1PivotSwing : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered1(i);
        s.coverage = min(s.coverage, i.texcoord10().x >= i.texcoord10().y ? 0.0 : 1.0);
        return s;
    }
};

/// `_emissive_mult`: a char that burns in from the faces turned away from up
/// (COLOR0.w its amount), glowing through a colour ramp, brighter near a
/// pulsing point in object space (TEXCOORD7) and where two masks agree. The
/// burnt albedo darkens; the vertex fade is COLOR1.
public struct EnvLayered1EmissiveMult : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord8().xy, d4TiledLayer1(i.texcoord8().xy, i.texcoord9().xy));
        D4Surface s = l.s;
        float4 glowUv = i.texcoord10();
        float pulse = cos(d4Time() * 2.0) * 0.200000003 + 0.800000012;
                float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) -
                   pulse * i.texcoord7().xyz * mat(EdgeGlowMultiplier);
        float ring = 1.0 - saturate(sqrt(d.y * d.y + d.z * d.z + d.x * d.x));
        float down = 1.0 - l.worldNormal.z;

        float agree = saturate(lerp(d4Sample(tex12, glowUv.zw).x, 1.0, mat(EnvEmissiveMask1BInfluence)) * 2.0 *
                               d4Sample(tex19, glowUv.xy).x);
        float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - s.ao) * 2.0 - 1.0;
        float burn = pow(saturate((mad(ring, agree * 2.0 - 1.0, aoTerm + ring) * 0.5 + 0.5) *
                                  lerp(1.0, l.mask.z, mat(EnvEmissiveMask1BInfluence)) * pow(down, 3.0)),
                         mat(CharredPower)) *
                     i.color0().w;
        float burnt = saturate(pow(down * 1.5, 5.0)) * i.color0().w;

        float3 charred = burnt * s.albedo;
        float3 darkened = lerp(s.albedo, charred * charred, mat(EnvEmissiveMultAlbedoDarkeningInfluence));
        float2 rampUv = float2(burn, 0.0);
        float3 ramp = tex89.SampleGrad(rampSampler, rampUv, d4DdxCoarse(rampUv) * d4GradientScale().x,
                                       d4DdyCoarse(rampUv) * d4GradientScale().y).rgb;
        s.albedo = d4Helltide(saturate(lerp(darkened, mat(Color).xyz * ramp, burn) * mat(EnvAlbedoBrightness)));

        float glow = saturate(burn);
        float emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= l.threshold ? 0.00499999989 : 0.0);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * emission;
        s.ao = mat(EnvStaticSimpleAO) > 0.5 ? s.ao : saturate(burnt * 50.0 + 0.25);
        s.coverage = i.color1().x >= l.threshold ? 1.0 : 0.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_bidirectional`: the layer projected on the world's
/// YZ and XZ planes. The vertex normal's X picks between the two normals, its Y
/// between the rest; the projected normal is set in a frame about world up.
public struct EnvLayered1Bidirectional : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 p = (1.0 - mat(EnvWorldProjectionTiling) * d4WorldPosition(i)) * mat(LayeredTiling1);
        float3 n = d4ViewToWorld(i.viewNormal());
        float power = mat(EnvWorldProjectionMaskPower);
        float towardsX = saturate(pow(abs(n.x), power));
        float towardsY = pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power);

        float3 nA = d4UnpackNormal(d4Sample(tex47, p.yz).xy);
        float3 nB = d4UnpackNormal(d4Sample(tex47, p.xz).xy);
        float bx = nB.x * (dot(n, float3(0.0, 1.0, 0.0)) >= 0.0 ? -1.0 : 1.0);
        float3 proj = float3(lerp(bx, nA.x * (dot(n, float3(1.0, 0.0, 0.0)) >= 0.0 ? 1.0 : -1.0), towardsX),
                             towardsX * (nB.y - nA.y) - nB.y, lerp(nB.z, nA.z, towardsX));

        // The frame about world up; a normal along it takes the axes as they are.
        bool alongUp = abs(dot(n, float3(0.0, 0.0, 1.0))) >= 0.999899983;
        float3 bitangent = alongUp ? float3(0.0, 1.0, 0.0) : normalize(float3(n.x * n.z, n.z * n.y, n.x * -n.x - n.y * n.y));
        float2 tangent = alongUp ? float2(1.0, 0.0) : normalize(float3(n.y, -n.x, 0.0)).xy;
        float3 world = float3(bitangent.xy * proj.y + proj.z * n.xy + tangent * proj.x,
                              bitangent.z * proj.y + proj.z * n.z);

        D4Layer1 layer;
        layer.normal = d4ViewToTangent(mul((float3x3)d4View(), world), i);
        layer.strength = mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(d4Sample(tex11, p.yz).rgb, d4Sample(tex11, p.xz).rgb, towardsY);
        layer.rough = lerp(d4Sample(tex112, p.yz).x, d4Sample(tex112, p.xz).x, towardsY);
        layer.metal = mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, p.yz).x : mat(Metalness);

        D4Surface s = d4EnvLayered1Base(i, i.texcoord7().xy, layer).s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.metal = saturate(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * towardsY) * layer.metal) * 1.20000005);
        return s;
    }
};

/// `*_layered_2_mask_blend`: a second layer over the first where its height
/// (layer 2's albedo .w) and a mask (TEXCOORD7, beside the base normal) above
/// a tiled noise let it; each layer's normal overwrites the base by its own
/// amount.
public struct EnvLayered2MaskBlend : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float2 sel = d4LayerUv(mat(LayeredTileableUvSwitch), uv, i.texcoord8().xy);
        float2 uv1 = sel * mat(LayeredTiling1), uv2 = mat(LayeredTiling2) * sel;
        float4 albedo1 = d4Sample(tex11, uv1), albedo2 = d4Sample(tex13, uv2);

        // The base normal's UV, for the mask beside it.
        float edgeCurve = saturate((d4Sample(tex108, uv).x - 0.5) * 2.0);
        float strokes = d4Sample(tex159, mat(LayeredPaintstrokesTiling) * uv).x;
        float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                               ? edgeCurve * edgeCurve * (mat(LayeredPaintstrokesDistortion) * (strokes * 2.0 - 1.0)) *
                                         (3.0 - edgeCurve * 2.0) + uv.y
                               : uv.y;
        float h = saturate(mat(LayeredHeightIntensity) + albedo1.w);
        float height = saturate(saturate(mat(LayeredHeightInvert) * (h * -2.0 + 1.0) + h) * mat(LayeredHeightPower) *
                                albedo2.w);
        float blend = saturate(mat(LayeredNoisePower) * (d4Sample(worldDyeMask, float2(uv.x, distortedV)).x -
                                                          d4Sample(tex97, mat(LayeredTilingNoise) * sel).x)) *
                      height;

        D4Layer1 layer;
        layer.normal = lerp(d4UnpackNormal(d4Sample(tex47, uv1).xy), d4UnpackNormal(d4Sample(tex48, uv2).xy), blend);
        layer.strength = lerp(mat(EnvNormal1OverwriteMultiplier), mat(EnvNormal2OverwriteMultiplier), blend) *
                         mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(albedo1.rgb, albedo2.rgb, blend);
        layer.rough = lerp(d4Sample(tex112, uv1).x, d4Sample(tex113, uv2).x, blend);
        layer.metal = mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness);

        D4Surface s = d4EnvLayered1Base(i, uv, layer).s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.metal = saturate(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * blend) * layer.metal) * 1.20000005);
        return s;
    }
};
