// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's one-layer directional blend
// (`scene_def_gbuff_layered_directional_blend`, its pivot-swing and its
// emissive-mult variants).

#include "prelude.slangh"

/// Where a one-layer graph's sets sit: the mask's (layer 1's first set too) and layer 1's second.
public struct Layered1Layout
{
    public float2 mask, second;

    /// Layer 1's UV, its switch picking between the two sets.
    public float2 layerUv() { return env::layer1Uv(mask, second); }
    /// Layer 1's maps at layerUv.
    env::Layer1 layer() { return env::tiledLayer1(mask, second); }

    public static Layered1Layout at(float2 m, float2 s)
    {
        Layered1Layout u;
        u.mask = m;
        u.second = s;
        return u;
    }
    /// TEXCOORD7.xy and 8.xy, where most programs put them.
    public static Layered1Layout plain(Interpolants i) { return at(i.texcoord7().xy, i.texcoord8().xy); }
    /// The same one register on, and two.
    public static Layered1Layout at8(Interpolants i) { return at(i.texcoord8().xy, i.texcoord9().xy); }
    public static Layered1Layout at9(Interpolants i) { return at(i.texcoord9().xy, i.texcoord10().xy); }

    // ---- what single programs add, each named for its program
    /// The pivot swing's hidden piece: TEXCOORD10.x >= .y.
    public static bool swingHidden(Interpolants i) { return i.texcoord10().x >= i.texcoord10().y; }
    public static float4 emissiveMultMasks(Interpolants i) { return i.texcoord10(); }
    public static float2 vatGlowMask(Interpolants i) { return i.texcoord11().xy; }
    public static float2 vatDissolveGlowMask(Interpolants i) { return i.texcoord13().zw; }
    public static float2 alphaUv(Interpolants i) { return i.texcoord9().xy; }
    public static float2 wormsLayer(Interpolants i) { return i.texcoord9().xy; }
    public static float2 boxHsvMask(Interpolants i) { return i.texcoord10().xy; }
    public static float2 bidirectionalHsvMask(Interpolants i) { return i.texcoord8().xy; }
    /// The world-Z blends' two heights, apart: TEXCOORD12.y less 11.z, or 13.y less 12.z.
    public static float heightGap(Interpolants i) { return i.texcoord12().y - i.texcoord11().z; }
    public static float heightGapAt13(Interpolants i) { return i.texcoord13().y - i.texcoord12().z; }
};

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
    l.normal = unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy);
    l.strength = mat(EnvNormalBlendOverwriteStrength);
    l.albedo = sampleMap(env::layer1AlbedoMap, uv1).rgb;
    l.rough = sampleMap(env::layer1RoughnessMap, uv1).x;
    l.metal = matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness);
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
    float4 mask = sampleMap(env::layeredMaskMap, uv);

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
    l.s.albedo = saturate(matOn(EnvUseDirectionalColor) ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                            : color);
    float rough = lerp(layerRough, saturate(layerRough + edgeRough), edgeRough);
    l.s.roughness = roughnessLerp(clampRough ? saturate(rough) : rough, mat(EnvRoughnessLerp));
    l.s.metal = boostedMetal(saturate(layer.metal + (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0)));
    l.s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
    l.s.normal = surfaceNormal;
    l.s.emission = 0.0;
    l.s.coverage = ditherVisible(i, l.threshold);
    l.s.alpha = 0.0;
    return l;
}

/// layered1Base on @p uv's mask, with layer 1 at its sets.
Layered1 layered1Of(Interpolants i, Layered1Layout uv) { return layered1Base(i, uv.mask, uv.layer()); }

/// Helltide's desaturation of the finished albedo.
float3 helltide(float3 color)
{
    return helltideDesaturate(color);
}

public Surface layered1(Interpolants i)
{
    Surface s = layered1Of(i, Layered1Layout.plain(i)).s;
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
        s.coverage = min(s.coverage, Layered1Layout.swingHidden(i) ? 0.0 : 1.0);
        return s;
    }
};

/// `_emissive_mult`: a char that burns in from the faces turned away from up
/// (COLOR0.w its amount), glowing through a colour ramp, brighter near a
/// pulsing point in object space (TEXCOORD7) and where two masks agree. The
/// burnt albedo darkens; the vertex fade is COLOR1.
public struct EnvLayered1EmissiveMult : IGraph
{
    /// The pulse's depth and middle; the char's falloff from up; the burn's scale and power, and its AO's gain and floor.
    static const float kPulseDepth = 0.2, kPulseMiddle = 0.8, kDownPower = 3.0;
    static const float kBurntScale = 1.5, kBurntPower = 5.0, kBurntAoGain = 50.0, kBurntAoFloor = 0.25;

    public static Surface evaluate(Interpolants i)
    {
        env::Layered1 l = env::layered1Of(i, Layered1Layout.at8(i));
        Surface s = l.s;
        float4 glowUv = Layered1Layout.emissiveMultMasks(i);
        float pulse = cos(scene::time() * 2.0) * kPulseDepth + kPulseMiddle;
        float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) -
                   pulse * ObjectLayout.objectPos(i).xyz * mat(EdgeGlowMultiplier);
        float ring = 1.0 - saturate(sqrt(d.y * d.y + d.z * d.z + d.x * d.x));
        float down = 1.0 - l.worldNormal.z;

        float agree = saturate(lerp(sampleMap(env::emissiveMask2Map, glowUv.zw).x, 1.0, mat(EnvEmissiveMask1BInfluence)) * 2.0 *
                               sampleMap(env::glowMaskMap, glowUv.xy).x);
        float aoTerm = matOn(EnvStaticSimpleAO) ? 0.0 : (1.0 - s.ao) * 2.0 - 1.0;
        float burn = pow(saturate((mad(ring, toSigned(agree), aoTerm + ring) * 0.5 + 0.5) *
                                  lerp(1.0, l.mask.z, mat(EnvEmissiveMask1BInfluence)) * pow(down, kDownPower)),
                         mat(CharredPower)) *
                     i.color0().w;
        float burnt = saturate(pow(down * kBurntScale, kBurntPower)) * i.color0().w;

        float3 charred = burnt * s.albedo;
        float3 darkened = lerp(s.albedo, charred * charred, mat(EnvEmissiveMultAlbedoDarkeningInfluence));
        float2 rampUv = float2(burn, 0.0);
        float3 ramp = sampleMapWith(env::rampMap, rampSampler, rampUv).rgb;
        s.albedo = env::helltide(saturate(lerp(darkened, mat(Color).xyz * ramp, burn) * mat(EnvAlbedoBrightness)));

        float glow = saturate(burn);
        float emission = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= l.threshold ? kGlowFloor : 0.0);
        s.emission = inverseExposure() * emission;
        s.ao = matOn(EnvStaticSimpleAO) ? s.ao : saturate(burnt * kBurntAoGain + kBurntAoFloor);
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

        float3 nA = unpackNormal(sampleMap(env::layer1NormalMap, p.yz).xy);
        float3 nB = unpackNormal(sampleMap(env::layer1NormalMap, p.xz).xy);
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
        layer.albedo = lerp(sampleMap(env::layer1AlbedoMap, p.yz).rgb, sampleMap(env::layer1AlbedoMap, p.xz).rgb, towardsY);
        layer.rough = lerp(sampleMap(env::layer1RoughnessMap, p.yz).x, sampleMap(env::layer1RoughnessMap, p.xz).x, towardsY);
        layer.metal = matOn(EnvUseMetalnessTexture) ? sampleMap(metal, p.yz).x : mat(Metalness);

        Surface s = env::layered1Base(i, Layered1Layout.plain(i).mask, layer).s;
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
        float2 uv = Layered1Layout.plain(i).mask;
        float2 sel = env::layerUv(mat(LayeredTileableUvSwitch), uv, Layered1Layout.plain(i).second);
        float2 uv1 = sel * mat(LayeredTiling1), uv2 = mat(LayeredTiling2) * sel;
        float4 albedo1 = sampleMap(env::layer1AlbedoMap, uv1), albedo2 = sampleMap(env::layer2AlbedoMap, uv2);

        // The base normal's UV, for the mask beside it.
        float edgeCurve = saturate((sampleMap(env::layeredMaskMap, uv).x - 0.5) * 2.0);
        float strokes = sampleMap(env::paintstrokesMap, mat(LayeredPaintstrokesTiling) * uv).x;
        float distortedV = matOn(EnvStaticUsePaintstrokesDistortion)
                               ? edgeCurve * edgeCurve * (mat(LayeredPaintstrokesDistortion) * toSigned(strokes)) *
                                         (3.0 - edgeCurve * 2.0) + uv.y // formula
                               : uv.y;
        float h = saturate(mat(LayeredHeightIntensity) + albedo1.w);
        float height = saturate(saturate(invertBy(h, mat(LayeredHeightInvert))) * mat(LayeredHeightPower) *
                                albedo2.w);
        float blend = saturate(mat(LayeredNoisePower) * (sampleMap(worldDyeMask, float2(uv.x, distortedV)).x -
                                                          sampleMap(env::layerNoiseMap, mat(LayeredTilingNoise) * sel).x)) *
                      height;

        env::Layer1 layer;
        layer.normal = lerp(unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy), unpackNormal(sampleMap(env::layer2NormalMap, uv2).xy), blend);
        layer.strength = lerp(mat(EnvNormal1OverwriteMultiplier), mat(EnvNormal2OverwriteMultiplier), blend) *
                         mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(albedo1.rgb, albedo2.rgb, blend);
        layer.rough = lerp(sampleMap(env::layer1RoughnessMap, uv1).x, sampleMap(env::layer2RoughnessMap, uv2).x, blend);
        layer.metal = matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness);

        Surface s = env::layered1Base(i, uv, layer).s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.metal = boostedMetal(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * blend) * layer.metal));
        return s;
    }
};
