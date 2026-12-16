// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's one-layer directional blend
// (`scene_def_gbuff_layered_directional_blend`, its pivot-swing and its
// emissive-mult variants).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_S_rampSampler
#define D4_S_rampSampler s0
#endif
/// The sampler the char's colour ramp is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_rampSampler, 2)]]
#endif
SamplerState rampSampler : register(D4_S_rampSampler);

namespace diablo4::env
{
/// The layer's texels where the blend reads them. @c metal is before the
/// mask's edges add to it; @c strength how far its normal overwrites the base's.
struct Layer1
{
    float3 normal;
    float strength;
    float3 albedo;
    float rough;
    float metal;
};

/// The layer's UV: the set its switch picks, scaled and tiled.
float2 layer1Uv(float2 first, float2 second)
{
    return mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
           layerUv(mat(LayeredTileableUvSwitch), first, second);
}

/// The layer tiled over the UV set its switch picks.
Layer1 tiledLayer1(float2 first, float2 second) { return layer1At(layer1Uv(first, second)); }

/// The layer's texels at @p uv1.
Layer1 layer1At(float2 uv1)
{
    Layer1 l;
    l.normal = unpackNormal(sampleMap(tex47, uv1).xy);
    l.strength = mat(EnvNormalBlendOverwriteStrength);
    l.albedo = sampleMap(tex11, uv1).rgb;
    l.rough = sampleMap(tex112, uv1).x;
    l.metal = mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness);
    return l;
}

/// What the variants finish from: the surface with its albedo the directional
/// colour, before the brightness.
struct Layered1
{
    Surface s;
    float4 mask;
    float3 worldNormal;
    float threshold;
    float3 tinted;  ///< the layer's albedo with the edge and cavity tints, before the directional colour
};

/// A layer over a base normal map: the mask's edges and cavities tint
/// it and raise its roughness, and the surface takes a colour where it faces a
/// direction. No world dye. @p clampRough: the roughness saturated before its
/// lerp (the world-position blends write it unclamped).
Layered1 layered1Base(Interpolants i, float2 uv, Layer1 layer, bool clampRough = true)
{
    float4 mask = sampleMap(tex108, uv);

    // The layer's normal laid over the base, then towards the layer by the overwrite strength.
    float3 n1 = layer.normal;
    float3 baseNormal = unpackNormal(sampleMap(normal, paintstrokeUv(uv, mask.x)).xy);
    float strength = layer.strength;
    float2 nxy = (baseNormal.xy + n1.xy) - strength * baseNormal.xy;
    float nz = strength * (n1.z - baseNormal.z) + baseNormal.z;
    float3 surfaceNormal = normalize(float3(nxy, nz));
    float3 worldNormal = viewToWorld(tangentToView(surfaceNormal, i));

    float edge = smoothScaled(
        saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
        mat(LayeredEdgeColorOpacity));
    float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                  mat(LayeredCavityColorOpacity));
    float3 color = lerp(layer.albedo, mat(LayeredEdgeColor).xyz, edge);
    color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
    float directional = directionalAmount(worldNormal);

    float cavityCurve = saturate(mask.x * 2.0);
    float edgeRough = saturate(
        smoothScaled(saturate(((2.0 - mask.y) - smoothCurve(cavityCurve) -
                                 mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)) +
        saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))));
    float layerRough = mat(LayeredRoughnessMultiplier) * layer.rough;

    Layered1 l;
    l.mask = mask;
    l.worldNormal = worldNormal;
    l.threshold = ditherThreshold(i.position().xy);
    l.tinted = color;
    l.s.albedo = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                            : color);
    float rough = lerp(layerRough, saturate(layerRough + edgeRough), edgeRough);
    l.s.roughness = roughnessLerp(clampRough ? saturate(rough) : rough, mat(EnvRoughnessLerp));
    l.s.metal = saturate(saturate(layer.metal + (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0)) *
                         1.20000005);
    l.s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
    l.s.normal = surfaceNormal;
    l.s.emission = 0.0;
    l.s.coverage = ditherVisible(i, l.threshold);
    l.s.alpha = 0.0;
    return l;
}

/// Helltide's desaturation of the finished albedo.
float3 helltide(float3 color)
{
    return helltideDesaturate(color);
}

public Surface layered1(Interpolants i)
{
    Surface s = layered1Base(i, i.texcoord7().xy, tiledLayer1(i.texcoord7().xy, i.texcoord8().xy)).s;
    s.albedo = helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
    return s;
}
} // namespace diablo4::env

public struct EnvLayered1Directional : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered1(i); }
};

/// `_vertAnim_worldpivotswing`: its vertex program hides a swinging piece by
/// passing TEXCOORD10.x >= .y.
public struct EnvLayered1PivotSwing : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered1(i);
        s.coverage = min(s.coverage, i.texcoord10().x >= i.texcoord10().y ? 0.0 : 1.0);
        return s;
    }
};

/// `_emissive_mult`: a char that burns in from the faces turned away from up
/// (COLOR0.w its amount), glowing through a colour ramp, brighter near a
/// pulsing point in object space (TEXCOORD7) and where two masks agree. The
/// burnt albedo darkens; the vertex fade is COLOR1.
public struct EnvLayered1EmissiveMult : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Layered1 l = env::layered1Base(i, i.texcoord8().xy, env::tiledLayer1(i.texcoord8().xy, i.texcoord9().xy));
        Surface s = l.s;
        float4 glowUv = i.texcoord10();
        float pulse = cos(scene::time() * 2.0) * 0.200000003 + 0.800000012;
                float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) -
                   pulse * i.texcoord7().xyz * mat(EdgeGlowMultiplier);
        float ring = 1.0 - saturate(sqrt(d.y * d.y + d.z * d.z + d.x * d.x));
        float down = 1.0 - l.worldNormal.z;

        float agree = saturate(lerp(sampleMap(tex12, glowUv.zw).x, 1.0, mat(EnvEmissiveMask1BInfluence)) * 2.0 *
                               sampleMap(tex19, glowUv.xy).x);
        float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - s.ao) * 2.0 - 1.0;
        float burn = pow(saturate((mad(ring, agree * 2.0 - 1.0, aoTerm + ring) * 0.5 + 0.5) *
                                  lerp(1.0, l.mask.z, mat(EnvEmissiveMask1BInfluence)) * pow(down, 3.0)),
                         mat(CharredPower)) *
                     i.color0().w;
        float burnt = saturate(pow(down * 1.5, 5.0)) * i.color0().w;

        float3 charred = burnt * s.albedo;
        float3 darkened = lerp(s.albedo, charred * charred, mat(EnvEmissiveMultAlbedoDarkeningInfluence));
        float2 rampUv = float2(burn, 0.0);
        float3 ramp = sampleMapWith(tex89, rampSampler, rampUv).rgb;
        s.albedo = env::helltide(saturate(lerp(darkened, mat(Color).xyz * ramp, burn) * mat(EnvAlbedoBrightness)));

        float glow = saturate(burn);
        float emission = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= l.threshold ? kGlowFloor : 0.0);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * emission;
        s.ao = mat(EnvStaticSimpleAO) > 0.5 ? s.ao : saturate(burnt * 50.0 + 0.25);
        s.coverage = i.color1().x >= l.threshold ? 1.0 : 0.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_bidirectional`: the layer projected on the world's
/// YZ and XZ planes. The vertex normal's X picks between the two normals, its Y
/// between the rest; the projected normal is set in a frame about world up.
public struct EnvLayered1Bidirectional : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 p = (1.0 - mat(EnvWorldProjectionTiling) * worldPosition(i)) * mat(LayeredTiling1);
        float3 n = viewToWorld(i.viewNormal());
        float power = mat(EnvWorldProjectionMaskPower);
        float towardsX = saturate(pow(abs(n.x), power));
        float towardsY = pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power);

        float3 nA = unpackNormal(sampleMap(tex47, p.yz).xy);
        float3 nB = unpackNormal(sampleMap(tex47, p.xz).xy);
        float bx = nB.x * (dot(n, float3(0.0, 1.0, 0.0)) >= 0.0 ? -1.0 : 1.0);
        float3 proj = float3(lerp(bx, nA.x * (dot(n, float3(1.0, 0.0, 0.0)) >= 0.0 ? 1.0 : -1.0), towardsX),
                             towardsX * (nB.y - nA.y) - nB.y, lerp(nB.z, nA.z, towardsX));

        // The frame about world up; a normal along it takes the axes as they are.
        bool alongUp = alongUp(n);
        float3 bitangent = alongUp ? float3(0.0, 1.0, 0.0) : normalize(float3(n.x * n.z, n.z * n.y, n.x * -n.x - n.y * n.y));
        float2 tangent = alongUp ? float2(1.0, 0.0) : normalize(float3(n.y, -n.x, 0.0)).xy;
        float3 world = float3(bitangent.xy * proj.y + proj.z * n.xy + tangent * proj.x,
                              bitangent.z * proj.y + proj.z * n.z);

        env::Layer1 layer;
        layer.normal = viewToTangent(mul((float3x3)scene::view(), world), i);
        layer.strength = mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(sampleMap(tex11, p.yz).rgb, sampleMap(tex11, p.xz).rgb, towardsY);
        layer.rough = lerp(sampleMap(tex112, p.yz).x, sampleMap(tex112, p.xz).x, towardsY);
        layer.metal = mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, p.yz).x : mat(Metalness);

        Surface s = env::layered1Base(i, i.texcoord7().xy, layer).s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.metal = boostedMetal(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * towardsY) * layer.metal));
        return s;
    }
};

/// `*_layered_2_mask_blend`: a second layer over the first where its height
/// (layer 2's albedo .w) and a mask (TEXCOORD7, beside the base normal) above
/// a tiled noise let it; each layer's normal overwrites the base by its own
/// amount.
public struct EnvLayered2MaskBlend : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float2 sel = env::layerUv(mat(LayeredTileableUvSwitch), uv, i.texcoord8().xy);
        float2 uv1 = sel * mat(LayeredTiling1), uv2 = mat(LayeredTiling2) * sel;
        float4 albedo1 = sampleMap(tex11, uv1), albedo2 = sampleMap(tex13, uv2);

        // The base normal's UV, for the mask beside it.
        float edgeCurve = saturate((sampleMap(tex108, uv).x - 0.5) * 2.0);
        float strokes = sampleMap(tex159, mat(LayeredPaintstrokesTiling) * uv).x;
        float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                               ? edgeCurve * edgeCurve * (mat(LayeredPaintstrokesDistortion) * (strokes * 2.0 - 1.0)) *
                                         (3.0 - edgeCurve * 2.0) + uv.y
                               : uv.y;
        float h = saturate(mat(LayeredHeightIntensity) + albedo1.w);
        float height = saturate(saturate(invertBy(h, mat(LayeredHeightInvert))) * mat(LayeredHeightPower) *
                                albedo2.w);
        float blend = saturate(mat(LayeredNoisePower) * (sampleMap(worldDyeMask, float2(uv.x, distortedV)).x -
                                                          sampleMap(tex97, mat(LayeredTilingNoise) * sel).x)) *
                      height;

        env::Layer1 layer;
        layer.normal = lerp(unpackNormal(sampleMap(tex47, uv1).xy), unpackNormal(sampleMap(tex48, uv2).xy), blend);
        layer.strength = lerp(mat(EnvNormal1OverwriteMultiplier), mat(EnvNormal2OverwriteMultiplier), blend) *
                         mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(albedo1.rgb, albedo2.rgb, blend);
        layer.rough = lerp(sampleMap(tex112, uv1).x, sampleMap(tex113, uv2).x, blend);
        layer.metal = mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness);

        Surface s = env::layered1Base(i, uv, layer).s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.metal = boostedMetal(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * blend) * layer.metal));
        return s;
    }
};
