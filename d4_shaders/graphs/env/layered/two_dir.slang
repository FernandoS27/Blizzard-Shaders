// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's two-layer directional blend
// (`scene_def_gbuff_layered_2_directional_blend` and its variants).
//
// The variants are one graph with optional nodes. Each graph node that reads a
// UV set gets its own interpolant, packed in node order by the vertex program,
// so where a set sits differs from program to program: a program's
// IEnvLayered2Program says where its sets sit and which optional nodes it has.

#include "prelude.slangh"

/// Where a two-layer program's UV sets sit; a set the program lacks is 0.
public struct Layered2Layout
{
    /// The mask's (it also places the paint strokes and the base normal).
    public float2 mask;
    /// The fuzzy program's mask's second set, which LayeredTileableUvSwitch picks.
    public float2 maskSecond;
    /// The two sets each layer picks between by its switch.
    public float2 layer1First, layer1Second, layer2First, layer2Second;
    public float2 dyeMask;
    /// The albedo whose alpha masks the HSV shift.
    public float2 hsvMask;
    /// The alpha-tested programs' alpha map, the translucent ones' colour map, and the detail normal.
    public float2 alphaMap, translucency, detailNormal;

    /// Layer 1's UV, picked by @p which (its switch).
    public float2 layer1(float which) { return env::layerUv(which, layer1First, layer1Second); }
    /// Layer 2's UV, picked by @p which (its switch).
    public float2 layer2(float which) { return env::layerUv(which, layer2First, layer2Second); }

    /// The mask's @p m, layer 1's @p a1 and @p a2, layer 2's @p b1 and @p b2, the dye's mask @p dye.
    public static Layered2Layout at(float2 m, float2 a1, float2 a2, float2 b1, float2 b2, float2 dye)
    {
        Layered2Layout u;
        u.mask = m;
        u.maskSecond = float2(0.0, 0.0);
        u.layer1First = a1;
        u.layer1Second = a2;
        u.layer2First = b1;
        u.layer2Second = b2;
        u.dyeMask = dye;
        u.hsvMask = float2(0.0, 0.0);
        u.alphaMap = float2(0.0, 0.0);
        u.translucency = float2(0.0, 0.0);
        u.detailNormal = float2(0.0, 0.0);
        return u;
    }

    /// Layer 1's pair on @p s0, layer 2's first and the dye's mask on @p s1, layer 2's second on @p s2.xy.
    public static Layered2Layout paired(float2 m, float4 s0, float4 s1, float4 s2) { return at(m, s0.xy, s0.zw, s1.xy, s2.xy, s1.zw); }
    /// Layer 1's on @p s0.zw and @p s1.xy, layer 2's on @p s1.zw and @p s2.zw, the dye's mask on @p s2.xy.
    public static Layered2Layout staggered(float2 m, float4 s0, float4 s1, float4 s2) { return at(m, s0.zw, s1.xy, s1.zw, s2.zw, s2.xy); }
    /// Layer 1's on @p s0.xy and @p s1.xy, layer 2's on @p s1.zw and @p s2.zw, the dye's mask on @p s2.xy.
    public static Layered2Layout split(float2 m, float4 s0, float4 s1, float4 s2) { return at(m, s0.xy, s1.xy, s1.zw, s2.zw, s2.xy); }

    /// The bounding box's size the box-tiled programs' vertex program passes.
    public static float boxSize(Interpolants i) { return i.texcoord7().w; }
    /// The variation's pick (TEXCOORD11.x), the hatred glow's mask, and the dissolves' maps (the VAT ones' both families').
    public static float variationPick(Interpolants i) { return i.texcoord11().x; }
    public static float2 hatredGlow(Interpolants i) { return i.texcoord11().zw; }
    public static float2 dissolveUv(Interpolants i) { return i.texcoord10().zw; }
    public static float2 vatDissolveUv(Interpolants i) { return i.texcoord13().xy; }
    /// The shadow's object pivot; read in the target's ?: operands.
    [ForceInline] public static float3 shadowPivot(Interpolants i) { return i.texcoord12().xyz; }

    // ---- the programs' sets

    /// Layered2Plain's, and the programs that share them.
    public static Layered2Layout plain(Interpolants i) { return paired(i.texcoord7().xy, i.texcoord8(), i.texcoord9(), i.texcoord10()); }
    public static Layered2Layout base(Interpolants i)
    {
        Layered2Layout u = staggered(i.texcoord7().xy, i.texcoord8(), i.texcoord9(), i.texcoord10());
        u.hsvMask = i.texcoord8().xy;
        return u;
    }
    public static Layered2Layout box(Interpolants i) { return split(i.texcoord8().zw, i.texcoord8(), i.texcoord9(), i.texcoord10()); }
    public static Layered2Layout translucent(Interpolants i)
    {
        Layered2Layout u = paired(i.texcoord7().xy, i.texcoord9(), i.texcoord10(), i.texcoord11());
        u.hsvMask = i.texcoord8().zw;
        u.translucency = i.texcoord8().xy;
        return u;
    }
    public static Layered2Layout alphaTest(Interpolants i)
    {
        Layered2Layout u = split(i.texcoord7().xy, i.texcoord8(), i.texcoord9(), i.texcoord10());
        u.alphaMap = i.texcoord8().zw;
        u.translucency = i.texcoord7().xy;
        return u;
    }
    public static Layered2Layout vat(Interpolants i)
    {
        return at(i.texcoord7().xy, i.texcoord11().xy, i.texcoord11().zw, i.texcoord12().zw, i.texcoord13().xy, i.texcoord12().xy);
    }
    public static Layered2Layout wobble(Interpolants i)
    {
        Layered2Layout u = staggered(i.texcoord7().xy, i.texcoord9(), i.texcoord10(), i.texcoord11());
        u.translucency = i.texcoord9().xy;
        return u;
    }
    public static Layered2Layout flutter(Interpolants i)
    {
        Layered2Layout u = paired(i.texcoord7().xy, i.texcoord10(), i.texcoord11(), i.texcoord12());
        u.translucency = i.texcoord9().xy;
        return u;
    }
    public static Layered2Layout fuzzy(Interpolants i)
    {
        Layered2Layout u = paired(i.texcoord7().xy, i.texcoord9(), i.texcoord10(), i.texcoord11());
        u.maskSecond = i.texcoord8().xy;
        return u;
    }
    public static Layered2Layout vatDissolve(Interpolants i) { return staggered(i.texcoord9().xy, i.texcoord13(), i.texcoord14(), i.texcoord15()); }
    public static Layered2Layout shadow(Interpolants i) { return paired(i.texcoord8().xy, i.texcoord9(), i.texcoord10(), i.texcoord11()); }
    public static Layered2Layout hatred(Interpolants i) { return paired(i.texcoord7().xy, i.texcoord9(), i.texcoord10(), i.texcoord11()); }
    public static Layered2Layout alphaTestVertAnim(Interpolants i)
    {
        Layered2Layout u = split(i.texcoord7().xy, i.texcoord9(), i.texcoord10(), i.texcoord11());
        u.alphaMap = i.texcoord9().zw;
        u.translucency = i.texcoord7().xy;
        return u;
    }
    public static Layered2Layout dissolve(Interpolants i) { return split(i.texcoord9().xy, i.texcoord10(), i.texcoord11(), i.texcoord12()); }
    public static Layered2Layout detail(Interpolants i)
    {
        Layered2Layout u = at(i.texcoord7().xy, i.texcoord8().zw, i.texcoord9().xy, i.texcoord9().zw, i.texcoord10().xy, float2(0.0, 0.0));
        u.detailNormal = i.texcoord8().xy;
        return u;
    }
    public static Layered2Layout detailAlphaTest(Interpolants i)
    {
        Layered2Layout u = at(i.texcoord7().xy, i.texcoord8().zw, i.texcoord9().zw, i.texcoord10().xy, i.texcoord10().zw, float2(0.0, 0.0));
        u.detailNormal = i.texcoord8().xy;
        u.alphaMap = i.texcoord9().xy;
        return u;
    }
    /// `_albedoOnly`'s: both layers on layer 1's pair, the dye's mask after it (one further on, wobbling).
    public static Layered2Layout albedoOnly(Interpolants i) { return albedoOnlyWith(i.texcoord9().xy, i); }
    public static Layered2Layout albedoOnlyWobble(Interpolants i) { return albedoOnlyWith(i.texcoord10().xy, i); }
    static Layered2Layout albedoOnlyWith(float2 dye, Interpolants i)
    {
        return at(i.texcoord7().xy, i.texcoord7().xy, i.texcoord8().xy, float2(0.0, 0.0), float2(0.0, 0.0), dye);
    }

    // ---- the world-height blends' (over the one-layer base): no dye
    /// Layer 1's pair on @p s0, layer 2's on @p s1.
    public static Layered2Layout faded(float2 m, float4 s0, float4 s1) { return at(m, s0.xy, s0.zw, s1.xy, s1.zw, float2(0.0, 0.0)); }
    public static Layered2Layout worldBlend(Interpolants i) { return faded(i.texcoord7().xy, i.texcoord8(), i.texcoord9()); }
    public static Layered2Layout worldZProp(Interpolants i) { return faded(i.texcoord8().xy, i.texcoord9(), i.texcoord10()); }
    public static Layered2Layout worldZ(Interpolants i)
    {
        Layered2Layout u = at(i.texcoord8().xy, i.texcoord9().zw, i.texcoord10().xy, i.texcoord10().zw, i.texcoord11().xy, float2(0.0, 0.0));
        u.hsvMask = i.texcoord9().xy;
        return u;
    }
    public static Layered2Layout worldBlendBox(Interpolants i)
    {
        Layered2Layout u = at(i.texcoord9().xy, i.texcoord8().zw, i.texcoord9().zw, i.texcoord10().xy, i.texcoord10().zw, float2(0.0, 0.0));
        u.hsvMask = i.texcoord8().xy;
        return u;
    }
};

public interface IEnvLayered2Program
{
    /// Where its sets sit.
    static Layered2Layout uvs(Interpolants i);
    /// The mask's UV.
    [ForceInline] static float2 maskUv(Layered2Layout sets) { return sets.mask; }
    /// A layer's UV, scaled and tiled.
    [ForceInline] static float2 tile(float2 uv, float2 scale, float tiling, Interpolants i) { return env::layerTile(uv, scale, tiling); }
    // The flags are [ForceInline] where implemented: inlined, a branch they turn off
    // leaves no texture behind, which WGSL would bind (tools/d4_flakes.py).
    [ForceInline] static bool hsvShift() { return false; }
    /// The template's dither emission (0.005 where the dither threshold is 0).
    [ForceInline] static bool emission() { return true; }
    [ForceInline] static bool worldPositionLine() { return false; }
}

namespace diablo4::env
{
/// The mask's tints, as weights: the edge's and the cavity's (their opacities
/// in), and the directional colour's (its opacity in, before EnvUseDirectionalColor).
public struct Layered2Tints
{
    public float edge;
    public float cavity;
    public float directional;
};

/// Where the world dye's UVs turn from a top's to a wall's (|normal.z|), and from a
/// wall's x to its y (|normal.y|); a wall's v and u are scaled down.
static const float kDyeTopFacing = 0.4;
static const float kDyeSideFacing = 0.7;
static const float kDyeWallV = 0.1;
static const float kDyeWallU = 0.8;

/// The world dye's UVs: tops take xy, walls the axis they face (z scaled down).
public float2 layeredDyeUv(float3 world, float3 geometryNormal)
{
    float size = mat(EnvWorldSceneDyeSize);
    bool top = abs(geometryNormal.z) > kDyeTopFacing;
    float dyeV = top ? size * world.x : world.z * kDyeWallV * size;
    float dyeU = -(top ? size * world.y : (abs(geometryNormal.y) >= kDyeSideFacing ? size * world.x : size * world.y) * kDyeWallU);
    return float2(dyeU, dyeV);
}

/// Tiling in the UV set's own units.
public float2 layerTile(float2 uv, float2 scale, float tiling) { return uv * scale * tiling; }

/// Scales the bounding box's size, as passed, into tiling units (1 / 5.85).
static const float kBoxTileUnit = 0.17094018;

/// Tiling scaled by the bounding box the vertex program passes (Layered2Layout.boxSize).
public float2 layerTileBox(float2 uv, float2 scale, float tiling, Interpolants i)
{
    return scale * (Layered2Layout.boxSize(i) * kBoxTileUnit) * uv * tiling;
}

/// Two tiled layers over a base normal map: the second is laid on where the
/// base faces a direction, above its own height; the mask's edges and cavities
/// are tinted, a second direction takes a colour, and the world dye is laid over
/// world-space UVs picked by the normal's axis.
public Surface layered2<P : IEnvLayered2Program>(Interpolants i)
{
    return layered2Ex<P, Layered2Standard>(i);
}

/// The graph with a variant's nodes.
public Surface layered2Ex<P : IEnvLayered2Program, X : IEnvLayered2Variant>(Interpolants i)
{
    float3 tinted;
    return layered2Tinted<P, X>(i, tinted);
}

/// layered2Ex, with the colour as it is before EnvAlbedoBrightness in @p tinted.
public Surface layered2Tinted<P : IEnvLayered2Program, X : IEnvLayered2Variant>(Interpolants i,
                                                                                       out float3 tinted)
{
    Layered2Layout sets = P.uvs(i);
    float2 uv = P.maskUv(sets);

    // The mask: x curvature (edges high, cavities low), y occlusion, z the second blend mask.
    float4 mask = sampleMap(env::layeredMaskMap, uv);
    float3 baseNormal = unpackNormal(sampleMap(normal, paintstrokeUv(uv, mask.x)).xy);

    float2 uv2 = P.tile(sets.layer2(mat(LayeredTileableUvSwitchLayer2)), float2(mat(Layer2UScale), mat(Layer2VScale)),
                        mat(LayeredTiling2), i);
    float2 uv1 = P.tile(sets.layer1(mat(LayeredTileableUvSwitch)), float2(mat(Layer1UScale), mat(Layer1VScale)),
                        mat(LayeredTiling1), i);
    float4 albedo2 = sampleMap(env::layer2AlbedoMap, uv2);
    float4 albedo1 = sampleMap(env::layer1AlbedoMap, uv1);

    // The second layer shows where the base normal faces its direction, above its height.
    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = layer2Facing(viewToWorld(tangentToView(baseNormal, i)));
    float mask1B = directionalMask1B(mask.z);
    float blend = layer2Blend(facing2, height2) * mask1B;

    // The layers' normals, laid over the base and blended towards the layers by the overwrite strength.
    float3 n1 = unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy);
    float3 n2 = unpackNormal(sampleMap(env::layer2NormalMap, uv2).xy);
    float strength = mat(EnvNormalBlendOverwriteStrength);
    float2 nxy = (n1.xy + baseNormal.xy) + blend * (n2.xy - n1.xy) - strength * baseNormal.xy;
    float nz = ((n1.z - baseNormal.z) + blend * (n2.z - n1.z)) * strength + baseNormal.z;
    float3 surfaceNormal = normalize(float3(nxy, nz));

    // Edge and cavity tints, then the directional colour.
    float edge = smoothScaled(
        saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
        mat(LayeredEdgeColorOpacity));
    float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                  mat(LayeredCavityColorOpacity));
    float3 color = lerp(albedo1.rgb, albedo2.rgb, blend);
    color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
    color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
    float directional = directionalAmount(viewToWorld(tangentToView(surfaceNormal, i)));
    color = saturate(matOn(EnvUseDirectionalColor) ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);

    // The world dye, over world UVs: tops take xy, walls the axis they face (z scaled down).
    float3 world = worldPosition(i);
    float3 geometryNormal = viewToWorld(i.viewNormal());
    float2 dyeUv = env::layeredDyeUv(world, geometryNormal);
    float2 dyeMaskUv = lerp(sets.dyeMask, dyeUv, mat(EnvWorldDyeUseMaskWorldUVs));
    float dyeBlend = facingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), geometryNormal,
                                  mat(EnvWorldDyeBlendBias), mat(EnvWorldDyeBlendPower)) *
                     mat(EnvWorldDyeBlendOpacity) * sampleMap(worldDyeMask, dyeMaskUv).x;
    if (matOn(EnvWorldDyeActive))
        color = lerp(color, sampleMap(worldDye, dyeUv).rgb * color, dyeBlend);
    Layered2Tints tints;
    tints.edge = edge;
    tints.cavity = cavity;
    tints.directional = directional;
    color = X.afterDye(color, tints, i);

    // A band of world height, measured from the object, tints the albedo and the roughness.
    float band = 0.0;
    if (P.worldPositionLine())
    {
        float height = (scene::inverseView()[2].w - draw::objectPosition().z) + viewToWorld(i.viewPosition()).z;
        float low = saturate(((mat(EnvWorldPositionLineLowWidth) + height) - mat(EnvWorldPositionLineLowHeight)) /
                             (mat(EnvWorldPositionLineLowWidth) * 2.0));
        float high = saturate(((mat(EnvWorldPositionLineWidth) + height) - mat(EnvWorldPositionLineHeight)) /
                              (mat(EnvWorldPositionLineWidth) * 2.0));
        band = mat(EnvWorldPositionInfluence) *
               (1.0 - saturate((1.0 - smoothCurve(low)) + smoothCurve(high)));
    }

    if (P.hsvShift())
    {
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        if (X.hsvMasked())
            color = lerp(color, shifted, lerp(1.0, sampleMap(albedo, sets.hsvMask).w, mat(UseAlphaColorAsHSVMask)));
        else
            color = shifted;
    }
    if (P.worldPositionLine())
        color = lerp(color, color * mat(EnvWorldPositionAlbedoTint).xyz, band);
    tinted = color;
    color = saturate(color * mat(EnvAlbedoBrightness));
    color = helltideDesaturate(color);

    // Roughness: the layers', raised at edges and cavities.
    float cavityCurve = saturate(mask.x * 2.0);
    float edgeRough = saturate(
        saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))) +
        smoothScaled(saturate(((2.0 - mask.y) - smoothCurve(cavityCurve) -
                                 mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)));
    float layerRough = mat(LayeredRoughnessMultiplier) * lerp(sampleMap(env::layer1RoughnessMap, uv1).x, sampleMap(env::layer2RoughnessMap, uv2).x, blend);
    float rough = X.roughness(lerp(layerRough, saturate(edgeRough + layerRough), edgeRough), i);
    if (P.worldPositionLine())
        rough = lerp(rough, mat(EnvWorldPositionRoughness) * rough, band);

    float threshold = ditherThreshold(i.position().xy);
    float metal = (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                  (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                      (matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness));

    Surface s;
    s.albedo = color;
    s.roughness = roughnessLerp(rough, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(saturate(metal));
    s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
    s.normal = surfaceNormal;
    if (X.emissive())
        s.emission = X.emission(tints, threshold);
    else
        s.emission = P.emission() && threshold <= 0.0 ? kGlowFloor : 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = X.alpha(blend, albedo1.w, albedo2.w, sets);
    return s;
}

/// `_albedoOnly`'s graph on @p sets (Layered2Layout.albedoOnly's).
public Surface layered2AlbedoOnly(Interpolants i, Layered2Layout sets)
{
    float2 uv = sets.mask;
    float4 mask = sampleMap(env::layeredMaskMap, uv);
    float3 baseNormal = unpackNormal(sampleMap(normal, paintstrokeUv(uv, mask.x)).xy);
    float3 baseWorld = viewToWorld(tangentToView(baseNormal, i));

    float2 sel = sets.layer1(mat(LayeredTileableUvSwitch));
    float2 uv2 = mat(LayeredTiling2) * float2(mat(Layer2UScale), mat(Layer2VScale)) * sel;
    float2 uv1 = float2(mat(Layer1UScale), mat(Layer1VScale)) * sel * mat(LayeredTiling1);
    float4 albedo2 = sampleMap(env::layer2AlbedoMap, uv2);
    float4 albedo1 = sampleMap(env::layer1AlbedoMap, uv1);

    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = layer2Facing(baseWorld);
    float blend = layer2Blend(facing2, height2);

    float edge = smoothScaled(
        saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
        mat(LayeredEdgeColorOpacity));
    float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                  mat(LayeredCavityColorOpacity));
    float3 color = lerp(albedo1.rgb, albedo2.rgb, blend);
    color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
    color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
    float directional = directionalAmount(baseWorld);
    color = saturate(matOn(EnvUseDirectionalColor) ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                        : color);

    float3 world = worldPosition(i);
    float3 geometryNormal = viewToWorld(i.viewNormal());
    float2 dyeUv = env::layeredDyeUv(world, geometryNormal);
    float2 dyeMaskUv = lerp(sets.dyeMask, dyeUv, mat(EnvWorldDyeUseMaskWorldUVs));
    float dyeBlend = facingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), geometryNormal,
                                  mat(EnvWorldDyeBlendBias), mat(EnvWorldDyeBlendPower)) *
                     mat(EnvWorldDyeBlendOpacity) * sampleMap(worldDyeMask, dyeMaskUv).x;
    if (matOn(EnvWorldDyeActive))
        color = lerp(color, sampleMap(worldDye, dyeUv).rgb * color, dyeBlend);
    color = saturate(color * mat(EnvAlbedoBrightness));
    color = helltideDesaturate(color);

    float cavityCurve = saturate(mask.x * 2.0);
    float edgeRough = saturate(
        saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))) +
        smoothScaled(saturate(((2.0 - mask.y) - smoothCurve(cavityCurve) -
                                 mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)));
    float layerRough = mat(LayeredRoughnessMultiplier) * sampleMap(env::layer1RoughnessMap, uv1).x;

    // Layer 1's normal laid over the base, then towards layer 1 by the overwrite strength.
    float3 n1 = unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy);
    float strength = mat(EnvNormalBlendOverwriteStrength);
    float2 nxy = (n1.xy + baseNormal.xy) - strength * baseNormal.xy;
    float nz = strength * (n1.z - baseNormal.z) + baseNormal.z;

    float threshold = ditherThreshold(i.position().xy);
    float metal = (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                  (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                      (matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness));

    Surface s;
    s.albedo = color;
    s.roughness = roughnessLerp(saturate(lerp(layerRough, saturate(layerRough + edgeRough), edgeRough)),
                                  mat(EnvRoughnessLerp));
    s.metal = boostedMetal(saturate(metal));
    s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
    s.normal = normalize(float3(nxy, nz));
    s.emission = 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = 0.0;
    return s;
}

} // namespace diablo4::env

/// What a variant adds to the graph past its program's UV sets.
public interface IEnvLayered2Variant
{
    /// Whether the albedo's alpha masks the HSV shift; else the shift replaces the colour.
    [ForceInline] static bool hsvMasked() { return true; }
    /// The colour once the world dye is laid.
    [ForceInline] static float3 afterDye(float3 color, env::Layered2Tints tints, Interpolants i) { return color; }
    /// The roughness once the edges and cavities raise it.
    [ForceInline] static float roughness(float rough, Interpolants i) { return rough; }
    /// Whether the variant's emission replaces the program's.
    [ForceInline] static bool emissive() { return false; }
    [ForceInline] static float emission(env::Layered2Tints tints, float threshold) { return 0.0; }
    /// The alpha, from the blend and the layers' albedo alphas.
    [ForceInline] static float alpha(float blend, float alpha1, float alpha2, Layered2Layout sets) { return 0.0; }
}

/// The graph as the programs alone make it.
public struct Layered2Standard : IEnvLayered2Variant
{
};

// ---- the programs ----------------------------------------------------------------

/// `scene_def_gbuff_layered_2_directional_blend`.
public struct Layered2Base : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.base(i); }
    [ForceInline] public override static bool hsvShift() { return true; }
};

/// `_softBlendControl` and `_worldPositionLine`: no HSV shift.
public struct Layered2Plain<let kLine : bool> : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.plain(i); }
    [ForceInline] public override static bool emission() { return false; }
    [ForceInline] public override static bool worldPositionLine() { return kLine; }
};

/// `_tilingScaleBB` and `_tilingScaleBB_worldPositionLine`: tiled by the bounding box.
public struct Layered2Box<let kLine : bool> : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.box(i); }
    public override static float2 tile(float2 uv, float2 scale, float tiling, Interpolants i) { return env::layerTileBox(uv, scale, tiling, i); }
    [ForceInline] public override static bool worldPositionLine() { return kLine; }
};

public struct EnvLayered2Directional : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2Base>(i); }
};
public struct EnvLayered2SoftBlend : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2Plain<false>>(i); }
};
public struct EnvLayered2WorldLine : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2Plain<true>>(i); }
};
public struct EnvLayered2Box : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2Box<false>>(i); }
};
public struct EnvLayered2BoxWorldLine : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2Box<true>>(i); }
};

/// `_albedoOnly`: the second layer brings its albedo alone (no normal, no
/// roughness), both layers tile one UV set, and there is no HSV shift.
public struct EnvLayered2AlbedoOnly : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2AlbedoOnly(i, Layered2Layout.albedoOnly(i)); }
};

/// `_physicalTranslucency`'s UV sets (its translucency colour takes TEXCOORD8.xy).
public struct Layered2Translucent : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.translucent(i); }
    [ForceInline] public override static bool hsvShift() { return true; }
};

/// `_physicalTranslucency`: the base graph, and light passing through: a colour
/// (the albedo or its own map, tinted), a thickness and a day/night strength,
/// packed into the targets' w.
public struct EnvLayered2Translucent : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2Translucent>(i); }

    public static float4 translucency(Surface s, Interpolants i) { return env::layered2Translucency(s, Layered2Translucent.uvs(i).translucency); }
};

