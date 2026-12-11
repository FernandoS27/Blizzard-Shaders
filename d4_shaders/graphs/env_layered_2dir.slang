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

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public interface IEnvLayered2Program
{
    /// The mask's UV set (it also places the paint strokes and the base normal).
    static float2 maskUv(D4Interpolants i);
    /// The sets layer 1 and layer 2 pick between by their switches.
    static float2 layer1Uv(D4Interpolants i, float which);
    static float2 layer2Uv(D4Interpolants i, float which);
    static float2 dyeMaskUv(D4Interpolants i);
    /// The albedo whose alpha masks the HSV shift.
    static float2 hsvMaskUv(D4Interpolants i);
    /// A layer's UV, scaled and tiled.
    static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i);
    // The flags are [ForceInline] where implemented: inlined, a branch they turn off
    // leaves no texture behind, which WGSL would bind (tools/d4_flakes.py).
    static bool hsvShift();
    /// The template's dither emission (0.005 where the dither threshold is 0).
    static bool emission();
    static bool worldPositionLine();
}

/// The mask's tints, as weights: the edge's and the cavity's (their opacities
/// in), and the directional colour's (its opacity in, before EnvUseDirectionalColor).
public struct D4Layered2Tints
{
    public float edge;
    public float cavity;
    public float directional;
};

/// What a variant adds to the graph past its program's UV sets.
public interface IEnvLayered2Variant
{
    /// Whether the albedo's alpha masks the HSV shift; else the shift replaces the colour.
    static bool hsvMasked();
    /// The colour once the world dye is laid.
    static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i);
    /// The roughness once the edges and cavities raise it.
    static float roughness(float rough, D4Interpolants i);
    /// Whether the variant's emission replaces the program's.
    static bool emissive();
    static float emission(D4Layered2Tints t, float threshold);
    /// The alpha, from the blend and the layers' albedo alphas.
    static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i);
}

/// The graph as the programs alone make it.
public struct Layered2Standard : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return true; }
    [ForceInline] public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i) { return color; }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    [ForceInline] public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i) { return 0.0; }
};

/// Tiling in the UV set's own units.
public float2 d4LayerTile(float2 uv, float2 scale, float tiling) { return uv * scale * tiling; }

/// Tiling scaled by the bounding box the vertex program passes in TEXCOORD7.w.
public float2 d4LayerTileBox(float2 uv, float2 scale, float tiling, D4Interpolants i)
{
    return scale * (i.texcoord7().w * 0.170940176) * uv * tiling;
}

/// Two tiled layers over a base normal map: the second is laid on where the
/// base faces a direction, above its own height; the mask's edges and cavities
/// are tinted, a second direction takes a colour, and the world dye is laid over
/// world-space UVs picked by the normal's axis.
public D4Surface d4EnvLayered2<P : IEnvLayered2Program>(D4Interpolants i)
{
    return d4EnvLayered2Ex<P, Layered2Standard>(i);
}

/// The graph with a variant's nodes.
public D4Surface d4EnvLayered2Ex<P : IEnvLayered2Program, X : IEnvLayered2Variant>(D4Interpolants i)
{
    float3 tinted;
    return d4EnvLayered2Tinted<P, X>(i, tinted);
}

/// d4EnvLayered2Ex, with the colour as it is before EnvAlbedoBrightness in @p tinted.
public D4Surface d4EnvLayered2Tinted<P : IEnvLayered2Program, X : IEnvLayered2Variant>(D4Interpolants i,
                                                                                       out float3 tinted)
{
    float2 uv = P.maskUv(i);

    // The mask: x curvature (edges high, cavities low), y occlusion, z the second blend mask.
    float4 mask = d4Sample(tex108, uv);
    float strokes = d4Sample(tex159, uv * mat(LayeredPaintstrokesTiling)).x;
    float edgeCurve = saturate((mask.x - 0.5) * 2.0);
    float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                           ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                     (3.0 - edgeCurve * 2.0) + uv.y
                           : uv.y;
    float3 baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);

    float2 uv2 = P.tile(P.layer2Uv(i, mat(LayeredTileableUvSwitchLayer2)), float2(mat(Layer2UScale), mat(Layer2VScale)),
                        mat(LayeredTiling2), i);
    float2 uv1 = P.tile(P.layer1Uv(i, mat(LayeredTileableUvSwitch)), float2(mat(Layer1UScale), mat(Layer1VScale)),
                        mat(LayeredTiling1), i);
    float4 albedo2 = d4Sample(tex13, uv2);
    float4 albedo1 = d4Sample(tex11, uv1);

    // The second layer shows where the base normal faces its direction, above its height.
    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = saturate(saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(baseNormal, i)))) +
         mat(LayeredDirectionalBias2)) * 2.0)))));
    float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                       ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
    float blend = saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) +
                                                       height2)) *
                           mat(LayeredDirectionalPower2)) * mask1B;

    // The layers' normals, laid over the base and blended towards the layers by the overwrite strength.
    float3 n1 = d4UnpackNormal(d4Sample(tex47, uv1).xy);
    float3 n2 = d4UnpackNormal(d4Sample(tex48, uv2).xy);
    float strength = mat(EnvNormalBlendOverwriteStrength);
    float2 nxy = (n1.xy + baseNormal.xy) + blend * (n2.xy - n1.xy) - strength * baseNormal.xy;
    float nz = ((n1.z - baseNormal.z) + blend * (n2.z - n1.z)) * strength + baseNormal.z;
    float3 surfaceNormal = normalize(float3(nxy, nz));

    // Edge and cavity tints, then the directional colour.
    float edge = d4SmoothScaled(
        saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
        mat(LayeredEdgeColorOpacity));
    float cavity = d4SmoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                  mat(LayeredCavityColorOpacity));
    float3 color = lerp(albedo1.rgb, albedo2.rgb, blend);
    color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
    color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
    float directional =
        d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ)),
                     d4ViewToWorld(d4TangentToView(surfaceNormal, i)), mat(LayeredDirectionalBias),
                     mat(LayeredDirectionalPower)) *
        mat(LayeredDirectionalOpacity);
    color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);

    // The world dye, over world UVs: tops take xy, walls the axis they face (z scaled down).
    float3 world = d4WorldPosition(i);
    float3 geometryNormal = d4ViewToWorld(i.viewNormal());
    float size = mat(EnvWorldSceneDyeSize);
    bool top = abs(geometryNormal.z) > 0.400000006;
    float dyeV = top ? size * world.x : world.z * 0.100000001 * size;
    float dyeU =
        -(top ? size * world.y : (abs(geometryNormal.y) >= 0.699999988 ? size * world.x : size * world.y) * 0.800000012);
    float2 dyeMaskUv = lerp(P.dyeMaskUv(i), float2(dyeU, dyeV), mat(EnvWorldDyeUseMaskWorldUVs));
    float dyeBlend = d4FacingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), geometryNormal,
                                  mat(EnvWorldDyeBlendBias), mat(EnvWorldDyeBlendPower)) *
                     mat(EnvWorldDyeBlendOpacity) * d4Sample(worldDyeMask, dyeMaskUv).x;
    if (mat(EnvWorldDyeActive) > 0.5)
        color = lerp(color, d4Sample(worldDye, float2(dyeU, dyeV)).rgb * color, dyeBlend);
    D4Layered2Tints tints;
    tints.edge = edge;
    tints.cavity = cavity;
    tints.directional = directional;
    color = X.afterDye(color, tints, i);

    // A band of world height, measured from the object, tints the albedo and the roughness.
    float band = 0.0;
    if (P.worldPositionLine())
    {
        float height = (d4InverseView()[2].w - d4ObjectPosition().z) + d4ViewToWorld(i.viewPosition()).z;
        float low = saturate(((mat(EnvWorldPositionLineLowWidth) + height) - mat(EnvWorldPositionLineLowHeight)) /
                             (mat(EnvWorldPositionLineLowWidth) * 2.0));
        float high = saturate(((mat(EnvWorldPositionLineWidth) + height) - mat(EnvWorldPositionLineHeight)) /
                              (mat(EnvWorldPositionLineWidth) * 2.0));
        band = mat(EnvWorldPositionInfluence) *
               (1.0 - saturate((1.0 - low * low * (3.0 - low * 2.0)) + high * high * (3.0 - high * 2.0)));
    }

    if (P.hsvShift())
    {
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        if (X.hsvMasked())
            color = lerp(color, shifted, lerp(1.0, d4Sample(albedo, P.hsvMaskUv(i)).w, mat(UseAlphaColorAsHSVMask)));
        else
            color = shifted;
    }
    if (P.worldPositionLine())
        color = lerp(color, color * mat(EnvWorldPositionAlbedoTint).xyz, band);
    tinted = color;
    color = saturate(color * mat(EnvAlbedoBrightness));
    color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

    // Roughness: the layers', raised at edges and cavities.
    float cavityCurve = saturate(mask.x * 2.0);
    float edgeRough = saturate(
        saturate(d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))) +
        d4SmoothScaled(saturate(((2.0 - mask.y) - cavityCurve * cavityCurve * (3.0 - cavityCurve * 2.0) -
                                 mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)));
    float layerRough = mat(LayeredRoughnessMultiplier) * lerp(d4Sample(tex112, uv1).x, d4Sample(tex113, uv2).x, blend);
    float rough = X.roughness(lerp(layerRough, saturate(edgeRough + layerRough), edgeRough), i);
    if (P.worldPositionLine())
        rough = lerp(rough, mat(EnvWorldPositionRoughness) * rough, band);

    float threshold = d4DitherThreshold(i.position().xy);
    float metal = (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                  (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                      (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness));

    D4Surface s;
    s.albedo = color;
    s.roughness = d4RoughnessLerp(rough, mat(EnvRoughnessLerp));
    s.metal = saturate(saturate(metal) * 1.20000005);
    s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
    s.normal = surfaceNormal;
    if (X.emissive())
        s.emission = X.emission(tints, threshold);
    else
        s.emission = P.emission() && threshold <= 0.0 ? 0.00499999989 : 0.0;
    s.coverage = d4DitherVisible(i, threshold);
    s.alpha = X.alpha(blend, albedo1.w, albedo2.w, i);
    return s;
}

// ---- the programs ----------------------------------------------------------------

/// `scene_def_gbuff_layered_2_directional_blend`.
public struct Layered2Base : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().zw, i.texcoord9().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().zw, i.texcoord10().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord10().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return i.texcoord8().xy; }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return true; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// `_softBlendControl` and `_worldPositionLine`: no HSV shift.
public struct Layered2Plain<let kLine : bool> : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().xy, i.texcoord8().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord9().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return false; }
    [ForceInline] public static bool worldPositionLine() { return kLine; }
};

/// `_tilingScaleBB` and `_tilingScaleBB_worldPositionLine`: tiled by the bounding box.
public struct Layered2Box<let kLine : bool> : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord8().zw; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().xy, i.texcoord9().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().zw, i.texcoord10().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord10().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTileBox(uv, scale, tiling, i); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return kLine; }
};

public struct EnvLayered2Directional : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2Base>(i); }
};
public struct EnvLayered2SoftBlend : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2Plain<false>>(i); }
};
public struct EnvLayered2WorldLine : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2Plain<true>>(i); }
};
public struct EnvLayered2Box : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2Box<false>>(i); }
};
public struct EnvLayered2BoxWorldLine : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2Box<true>>(i); }
};

/// `_albedoOnly`: the second layer brings its albedo alone (no normal, no
/// roughness), both layers tile one UV set, and there is no HSV shift.
public struct EnvLayered2AlbedoOnly : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2AlbedoOnly(i, i.texcoord9().xy); }
};

/// `_albedoOnly`'s graph, its dye mask read at @p dyeMaskUvSet.
public D4Surface d4EnvLayered2AlbedoOnly(D4Interpolants i, float2 dyeMaskUvSet)
{
    float2 uv = i.texcoord7().xy;
    float4 mask = d4Sample(tex108, uv);
    float strokes = d4Sample(tex159, mat(LayeredPaintstrokesTiling) * uv).x;
    float edgeCurve = saturate((mask.x - 0.5) * 2.0);
    float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                           ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                     (3.0 - edgeCurve * 2.0) + uv.y
                           : uv.y;
    float3 baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);
    float3 baseWorld = d4ViewToWorld(d4TangentToView(baseNormal, i));

    float2 layerUv = d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord7().xy, i.texcoord8().xy);
    float2 uv2 = mat(LayeredTiling2) * float2(mat(Layer2UScale), mat(Layer2VScale)) * layerUv;
    float2 uv1 = float2(mat(Layer1UScale), mat(Layer1VScale)) * layerUv * mat(LayeredTiling1);
    float4 albedo2 = d4Sample(tex13, uv2);
    float4 albedo1 = d4Sample(tex11, uv1);

    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = saturate(saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, baseWorld)) + mat(LayeredDirectionalBias2)) * 2.0)))));
    float blend = saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) +
                                                       height2)) *
                           mat(LayeredDirectionalPower2));

    float edge = d4SmoothScaled(
        saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
        mat(LayeredEdgeColorOpacity));
    float cavity = d4SmoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                           (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                  mat(LayeredCavityColorOpacity));
    float3 color = lerp(albedo1.rgb, albedo2.rgb, blend);
    color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
    color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
    float directional = d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY),
                                            mat(LayeredDirectionalVectorZ)),
                                     baseWorld, mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
                        mat(LayeredDirectionalOpacity);
    color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                        : color);

    float3 world = d4WorldPosition(i);
    float3 geometryNormal = d4ViewToWorld(i.viewNormal());
    float size = mat(EnvWorldSceneDyeSize);
    bool top = abs(geometryNormal.z) > 0.400000006;
    float dyeV = top ? size * world.x : world.z * 0.100000001 * size;
    float dyeU = -(top ? size * world.y : (abs(geometryNormal.y) >= 0.699999988 ? size * world.x : size * world.y) *
                                              0.800000012);
    float2 dyeMaskUv = lerp(dyeMaskUvSet, float2(dyeU, dyeV), mat(EnvWorldDyeUseMaskWorldUVs));
    float dyeBlend = d4FacingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), geometryNormal,
                                  mat(EnvWorldDyeBlendBias), mat(EnvWorldDyeBlendPower)) *
                     mat(EnvWorldDyeBlendOpacity) * d4Sample(worldDyeMask, dyeMaskUv).x;
    if (mat(EnvWorldDyeActive) > 0.5)
        color = lerp(color, d4Sample(worldDye, float2(dyeU, dyeV)).rgb * color, dyeBlend);
    color = saturate(color * mat(EnvAlbedoBrightness));
    color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

    float cavityCurve = saturate(mask.x * 2.0);
    float edgeRough = saturate(
        saturate(d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))) +
        d4SmoothScaled(saturate(((2.0 - mask.y) - cavityCurve * cavityCurve * (3.0 - cavityCurve * 2.0) -
                                 mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)));
    float layerRough = mat(LayeredRoughnessMultiplier) * d4Sample(tex112, uv1).x;

    // Layer 1's normal laid over the base, then towards layer 1 by the overwrite strength.
    float3 n1 = d4UnpackNormal(d4Sample(tex47, uv1).xy);
    float strength = mat(EnvNormalBlendOverwriteStrength);
    float2 nxy = (n1.xy + baseNormal.xy) - strength * baseNormal.xy;
    float nz = strength * (n1.z - baseNormal.z) + baseNormal.z;

    float threshold = d4DitherThreshold(i.position().xy);
    float metal = (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                  (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                      (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness));

    D4Surface s;
    s.albedo = color;
    s.roughness = d4RoughnessLerp(saturate(lerp(layerRough, saturate(layerRough + edgeRough), edgeRough)),
                                  mat(EnvRoughnessLerp));
    s.metal = saturate(saturate(metal) * 1.20000005);
    s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
    s.normal = normalize(float3(nxy, nz));
    s.emission = 0.0;
    s.coverage = d4DitherVisible(i, threshold);
    s.alpha = 0.0;
    return s;
}

/// `_physicalTranslucency`'s UV sets (its translucency colour takes TEXCOORD8.xy).
public struct Layered2Translucent : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord9().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return i.texcoord8().zw; }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return true; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// `_physicalTranslucency`: the base graph, and light passing through: a colour
/// (the albedo or its own map, tinted), a thickness and a day/night strength,
/// packed into the targets' w.
public struct EnvLayered2Translucent : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2Translucent>(i); }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4Layered2Translucency(s, i.texcoord8().xy); }
};

/// The physical translucency's targets' w, its colour map read at @p uv.
public float4 d4Layered2Translucency(D4Surface s, float2 uv)
{
    float3 tint = pow(lerp(d4Sample(tex104, uv).rgb, s.albedo, mat(UseAlbedoAsTranslucencyColor)) *
                          mat(TranslucencyTintColor).xyz,
                      0.454545438);
    // gStatic[54].x [inferred]: how far it is day, between the night and day strengths.
    float strength = mat(TranslucencyScaleFactor) *
                     lerp(mat(TranslucencyFactorNight), mat(TranslucencyFactorDay), gStatic[54].x);
    return float4(
        round((min(max(log2(mat(TranslucencyThickness)), -1.0), 6.0) + 1.0) * 2.14285731) * 0.00392156886 +
            round(tint.x * 15.0) * 0.0627451017,
        0.333333343, tint.y,
        round((min(max(log2(strength), -1.0), 3.0) + 1.0) * 3.75) * 0.00392156886 + round(tint.z * 15.0) * 0.0627451017);
}
