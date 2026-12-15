// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Further variants of the layered environment shaders, each the nearest
// built graph with what its program adds or drops.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The world-position line's fade: 1 outside a band of world height.
float d4WorldLineFade(D4Interpolants i)
{
    float height = (d4InverseView()[2].w - d4ObjectPosition().z) + d4ViewToWorld(i.viewPosition()).z;
    float low = saturate(((mat(EnvWorldPositionLineLowWidth) + height) - mat(EnvWorldPositionLineLowHeight)) /
                         (mat(EnvWorldPositionLineLowWidth) * 2.0));
    float high = saturate(((mat(EnvWorldPositionLineWidth) + height) - mat(EnvWorldPositionLineHeight)) /
                          (mat(EnvWorldPositionLineWidth) * 2.0));
    return saturate(mat(EnvWorldPositionInfluence) *
                    (1.0 - saturate((1.0 - low * low * (3.0 - low * 2.0)) + high * high * (3.0 - high * 2.0))));
}

/// `scene_def_gbuff_layered_2_worldPositionBlend`: the bounding-box variant's
/// blend with plain tiling (layer 1's sets TEXCOORD8, layer 2's TEXCOORD9), the
/// mask on TEXCOORD7, no HSV and no emission.
public struct EnvLayered2WorldBlend : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord8().xy, i.texcoord8().zw) *
                     float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
        float2 uv2 = d4LayerUv(mat(LayeredTileableUvSwitchLayer2), i.texcoord9().xy, i.texcoord9().zw) *
                     float2(mat(Layer2UScale), mat(Layer2VScale)) * mat(LayeredTiling2);
        float blend;
        D4Surface s = d4EnvLayered2Faded(i, i.texcoord7().xy, uv1, uv2, d4WorldLineFade(i), false, blend, false).s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        return s;
    }
};

/// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend`:
/// the one-layer blend glowing by an emissive mask (TEXCOORD11.xy), alpha 1
/// against the pass's reference.
public struct EnvLayered1VatRigid : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord7().xy, d4TiledLayer1(i.texcoord7().xy, i.texcoord8().xy));
        D4Surface s = l.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = d4DitheredGlow(d4Sample(tex86, i.texcoord11().xy).x * mat(EmissiveMultiplier), l.threshold);
        s.alpha = 1.0;
        return s;
    }
};

/// What the two-layer ice graph reads twice: the mask, the base normal, how far
/// the base faces layer 2's direction, and the layers' UVs.
struct D4Ice2
{
    float4 mask;
    float3 baseNormal;
    float facing;
    float2 uv1;
    float2 uv2;
};

D4Ice2 d4Ice2(D4Interpolants i)
{
    D4Ice2 r;
    float2 uv = i.texcoord7().xy;
    r.mask = d4Sample(tex108, uv);
    float strokes = d4Sample(tex159, mat(LayeredPaintstrokesTiling) * uv).x;
    float edgeCurve = saturate((r.mask.x - 0.5) * 2.0);
    float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                           ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                     (3.0 - edgeCurve * 2.0) + uv.y
                           : uv.y;
    r.baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);
    r.facing = saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(r.baseNormal, i)))) +
         mat(LayeredDirectionalBias2)) * 2.0))));
    float2 sel = d4LayerUv(mat(LayeredTileableUvSwitch), uv, i.texcoord8().xy);
    r.uv1 = sel * float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
    r.uv2 = mat(LayeredTiling2) * float2(mat(Layer2UScale), mat(Layer2VScale)) * sel;
    return r;
}

/// The light through, packed as SpeedTree's, its y at least 1/255.
float4 d4PackIceLight(float3 light)
{
    float3 g = pow(light, 0.454545438);
    return float4(round(g.x * 15.0) * 0.0627451017 + 0.0470588244, 0.0, max(0.00392156886, g.y),
                  round(g.z * 15.0) * 0.0627451017 + 0.0156862754);
}

/// `scene_def_gbuff_layered_2_directional_blend_edgeTranslucency`: the
/// one-layer ice over two layers. Layer 2 lies where the base turns from its
/// direction (1 - facing), its roughness moved by the fresnel; the layer-2 masks
/// scale the metal, the glow and the light by the facing; the light through is
/// dimmed where the facing is above layer 2's height. No directional colour,
/// no edge metal.
public struct EnvLayered2EdgeTranslucency : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Ice2 b = d4Ice2(i);
        float4 mask = b.mask;
        float f = EnvLayered1EdgeTranslucency.fresnel(i);
        float w = 1.0 - b.facing;
        float4 albedo1 = d4Sample(tex11, b.uv1), albedo2 = d4Sample(tex13, b.uv2);
        float3 n1 = d4UnpackNormal(d4Sample(tex47, b.uv1).xy);
        float3 n2 = d4UnpackNormal(d4Sample(tex48, b.uv2).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + b.baseNormal.xy) + (n2.xy - n1.xy) * w - strength * b.baseNormal.xy;
        float nz = ((n1.z - b.baseNormal.z) + (n2.z - n1.z) * w) * strength + b.baseNormal.z;

        float edge = d4SmoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = d4SmoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                               (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                      mat(LayeredCavityColorOpacity));
        float3 color = lerp(albedo1.rgb, albedo2.rgb, w);
        color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        color = lerp(color, mat(EnvFresnelColor).xyz, mat(EnvFresnelColorBoost) * f);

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
        float rough2 = saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), f)) *
                       d4Sample(tex113, b.uv2).x;
        float layerRough = mat(LayeredRoughnessMultiplier) * lerp(d4Sample(tex112, b.uv1).x, rough2, w);
        float rough = lerp(layerRough, saturate(edgeRough + layerRough), edgeRough);

        float threshold = d4DitherThreshold(i.position().xy);
        float metal = (mat(EnvMetalnessMaskLayer2) * (b.facing - 1.0) + 1.0) *
                      (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, b.uv1).x : mat(Metalness));
        float glow = lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), f) *
                     (mat(EnvEmissiveMaskLayer2) * (b.facing - 1.0) + 1.0) *
                     (1.0 - mat(EnvEmissiveMask1BInfluence) * mask.z) *
                     (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);

        D4Surface s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * saturate(color)));
        s.roughness = d4RoughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = saturate(saturate(metal) * 1.20000005);
        s.ao = mask.y;
        s.normal = normalize(float3(nxy, nz));
        s.emission = d4DitheredGlow(glow, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        D4Ice2 b = d4Ice2(i);
        float f = EnvLayered1EdgeTranslucency.fresnel(i);
        float h = mat(LayeredDirectionalHeightIntensity2) * d4Sample(tex13, b.uv2).w;
        float blend = saturate(saturate(saturate(b.facing) - saturate(mat(LayeredDirectionalHeightInvert2) * (h * -2.0 + 1.0) +
                                                                      h)) *
                               mat(LayeredDirectionalPower2));
        float3 light = saturate(lerp(mat(EnvIceTranslucencyColorInner).xyz, mat(EnvIceTranslucencyColorOutter).xyz, f) +
                                mat(EnvIceTranslucencyBase)) *
                       (mat(TranslucencyScale) * (mat(EnvTranslucencyMaskLayer2) * (b.facing - 1.0) + 1.0) *
                        (1.0 - mat(EnvTranslucencyMask1BInfluence) * b.mask.z));
        return d4PackIceLight(light - blend * light);
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_alphatest_vertAnim`: the
/// `_alphatest` program's sets one register further on.
public struct Layered2AlphaTestVertAnimProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().zw, i.texcoord11().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return false; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// Layered2AlphaTested with its map (tex19) in TEXCOORD9.zw.
public struct Layered2AlphaTestedAt9 : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return true; }
    [ForceInline] public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i) { return color; }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i)
    {
        float a = saturate(mat(AlphaScalar) * lerp(alpha1, alpha2, saturate(mat(EnvAlphaBias) + blend)));
        return lerp(a, d4Sample(tex19, i.texcoord9().zw).x, mat(AlphaTextureInfluence));
    }
};

public struct EnvLayered2AlphaTestVertAnim : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4EnvLayered2Ex<Layered2AlphaTestVertAnimProgram, Layered2AlphaTestedAt9>(i);
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4TranslucencyMapW(i.texcoord7().xy); }
};

/// `prop_def_gbuff_layered_2_directional_blend_dissolve`: the mask in
/// TEXCOORD9.xy, the layers' sets after it, the dissolve's map in TEXCOORD10.zw.
public struct Layered2DissolveProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord11().zw, i.texcoord12().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// UseDissolveEdge's band, the dissolve about to take it: its colour (flat, or
/// read along the gradient) laid on the albedo, and its glow added.
[ForceInline]
void d4DissolveEdge(inout D4Surface s, D4Dissolve d)
{
    float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
    float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
    if (mat(DissolveEdgeColorMode) == 1.0)
    {
        float2 at = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
        float2 g = d4GradientScale();
        edgeColor = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
    }
    bool edgeOn = mat(UseDissolveEdge) > 0.5;
    s.albedo = edgeOn ? lerp(edgeColor, s.albedo, edge) : s.albedo;
    s.emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + s.emission : s.emission;
}

/// The props' two-layer blend under the props' dissolve (env_prop_dissolve):
/// the edge's colour and glow where UseDissolveEdge says, the occlusion capped by
/// AOBrightness, the alpha the dissolve's keep by the vertex fade.
public struct EnvLayered2PropDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2DissolveProgram>(i);
        D4Dissolve d = d4Dissolve(i, i.texcoord10().zw);
        d4DissolveEdge(s, d);
        s.ao = min(s.ao, mat(AOBrightness));
        s.alpha = d4DitherVisible(i, d4DitherThreshold(i.position().xy)) * (d.value < d.progress ? 1.0 : 0.0);
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertanim_breathing`:
/// Layered2Plain's sets with the template's dither emission.
public struct Layered2BreathingProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().xy, i.texcoord8().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord9().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// The two-layer blend; its occlusion is the mask's y as it is.
public struct EnvLayered2Breathing : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2BreathingProgram>(i);
        s.ao = d4Sample(tex108, i.texcoord7().xy).y;
        return s;
    }
};

/// `scene_def_gbuff_layered_directional_blend_alphattest_vertAnim`: the
/// one-layer alpha test with the alpha's map (tex19) on TEXCOORD7.xy, laid
/// before the scale; the template's dither emission.
public struct EnvLayered1AlphaTestVertAnim : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4Layer1Uv(i.texcoord7().xy, i.texcoord8().xy);
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord7().xy, d4Layer1At(uv1));
        D4Surface s = l.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = l.threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.alpha = saturate(mat(AlphaScalar) * lerp(d4Sample(tex11, uv1).w, d4Sample(tex19, i.texcoord7().xy).x,
                                                   mat(AlphaTextureInfluence)));
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4TranslucencyMapW(i.texcoord7().xy); }
};

/// `scene_def_gbuff_layered_directional_blend_vertanim_worms`: the layer on
/// TEXCOORD9.xy, scaled then tiled; the template's dither emission, alpha 1
/// against the pass's reference.
public struct EnvLayered1Worms : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4LayerTile(i.texcoord9().xy, float2(mat(Layer1UScale), mat(Layer1VScale)), mat(LayeredTiling1));
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord7().xy, d4Layer1At(uv1));
        D4Surface s = l.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = l.threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `_HSVcontrol`: the HSV shift replaces the dyed colour, untinted.
public struct Layered2HsvUntinted : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return false; }
    public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i)
    {
        return d4HsvToRgb(d4HsvShift(d4RgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
    }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    [ForceInline] public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i) { return 0.0; }
};

/// `scene_def_gbuff_layered_2_directional_blend_HSVcontrol`.
public struct EnvLayered2HsvControl : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2Ex<Layered2Plain<false>, Layered2HsvUntinted>(i); }
};

/// `scene_def_gbuff_layered_2_directional_blend_translucency`: the plain blend;
/// its translucency map, tinted, screened over the colour as it is before its
/// brightness by EnvTranslucencyScreenInfluence, packed as d4TranslucencyMapW.
public struct EnvLayered2ScreenTranslucency : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2Plain<false>>(i); }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float3 c;
        d4EnvLayered2Tinted<Layered2Plain<false>, Layered2Standard>(i, c);
        bool on = mat(EnvStaticUseTranslucencyMap) > 0.5;
        float4 w = float4(0.0, float(on) * 0.333333343, 0.0, 0.0);
        if (on)
        {
            float3 t = mat(TranslucencyTint).xyz * d4Sample(tex104, i.texcoord7().xy).rgb;
            float3 g = pow(mat(EnvTranslucencyScreenInfluence) * ((1.0 - t) - (1.0 - t) * (1.0 - c)) + t, 0.454545438);
            w.x = round(g.x * 15.0) * 0.0627451017 + 0.0470588244;
            w.z = g.y;
            w.w = round(g.z * 15.0) * 0.0627451017 + 0.0156862754;
        }
        return w;
    }
};

/// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend_dissolve`:
/// EnvLayered1VatRigid with its sets at TEXCOORD9 and 10 (the dissolve's position
/// and sphere take 7 and 8), under the props' dissolve: its map at
/// TEXCOORD13.xy, the glow's at .zw.
public struct EnvLayered1VatRigidDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord9().xy, d4TiledLayer1(i.texcoord9().xy, i.texcoord10().xy));
        D4Surface s = l.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = d4DitheredGlow(d4Sample(tex86, i.texcoord13().zw).x * mat(EmissiveMultiplier), l.threshold);
        D4Dissolve d = d4Dissolve(i, i.texcoord13().xy);
        d4DissolveEdge(s, d);
        s.alpha = d.value < d.progress ? 1.0 : 0.0;
        return s;
    }
};

// ---- skittering ------------------------------------------------------------------

#ifdef D4_VK_BINDINGS
#define D4_SKITTER_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_SKITTER_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex16
#define D4_T_tex16 t0
#endif
/// The skittering element's mask.
D4_SKITTER_ROLE(16)

#ifndef D4_S_skitterSampler
#define D4_S_skitterSampler s0
#endif
#ifndef D4_S_skitterColorSampler
#define D4_S_skitterColorSampler s0
#endif
/// The samplers the skittering's element (tex105, tex16) and its atlas (tex202, the world dye's slot) are read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_skitterSampler, 2)]]
#endif
SamplerState skitterSampler : register(D4_S_skitterSampler);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_skitterColorSampler, 2)]]
#endif
SamplerState skitterColorSampler : register(D4_S_skitterColorSampler);

/// `scene_def_gbuff_layered_2_directional_blend_skittering`: Layered2Plain's
/// sets with the dither emission, and creatures crawling over it. uv0, scaled,
/// falls into rings; each cell turns by its ring (and with time) and is pushed
/// by a scrolling distortion; the element map there picks a frame along the
/// atlas, which a looping run shows for SkitteringAmount of its length. The
/// atlas's colour, masked by the element and the dye mask, replaces the
/// albedo, and its glow map adds emission.
public struct EnvLayered2Skittering : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2BreathingProgram>(i);
        float2 gs = d4GradientScale();
        float t = d4Time();
        float2 uv = mat(SkitteringScale) * i.texcoord7().xy;
        float ring = ceil(sqrt(uv.x * uv.x + uv.y * uv.y));
        float2 flowUv = mat(SkitteringDistortionScale) * i.texcoord7().xy + t * mat(SkitteringDistortionSpeed);
        float2 flow = ((d4Sample(tex106, flowUv).xy - 0.5) * 2.0) * mat(SkitteringDistortionStrength);
        float angle = (ring * mat(SkitteringRotationScatter) + t * mat(SkitteringRotationSpeed)) * 0.0174532942;
        float sn = sin(angle), c = cos(angle);
        float2 cell = (flow - 0.5) + float2(fmod(uv.x, 1.0), fmod(uv.y, 1.0));
        float2 at = float2(dot(cell, float2(c, -sn)), dot(cell, float2(sn, c))) + 0.5;
        float4 element = tex105.SampleBias(skitterSampler, at, gStatic[107].w - 4.0);
        float mask = tex16.SampleGrad(skitterSampler, at, d4DdxCoarse(at) * gs.x, d4DdyCoarse(at) * gs.y).x;
        float2 sizeAt = float2(ring * 0.125, 0.0);
        float size = tex99.SampleGrad(d4Sampler1, sizeAt, d4DdxCoarse(sizeAt) * gs.x, d4DdyCoarse(sizeAt) * gs.y).x *
                         mat(SkitteringSizeVariation) + 1.0;
        float along = t * mat(SkitteringSpeed) + mat(SkitteringAlongPathTiling) * element.y;
        float2 atlasUv = float2(mat(SkitteringElementSize) * element.x, mat(SkitteringElementSize) * along) * size;
        float glow = tex202.SampleBias(skitterColorSampler, atlasUv, gStatic[107].w - 3.0).x;
        float4 bug = worldDye.SampleBias(skitterColorSampler, atlasUv, gStatic[107].w - 3.0);
        float on = max(float(sign(fmod(along, 1.0) - (1.0 - mat(SkitteringAmount)))), 0.0);
        float m = (mask * bug.w) * d4Sample(worldDyeMask, i.texcoord9().zw).x;
        s.albedo = (m * (bug.rgb - s.albedo)) * on + s.albedo;
        s.emission = ((glow * mat(EmissiveSkittering)) * mask) * on + s.emission;
        return s;
    }
};
