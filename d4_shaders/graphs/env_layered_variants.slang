// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The layered blends' further variants: the two-layer one's programs' UV sets
// and the nodes they add (IEnvLayered2Variant), and the one-layer one's
// (prop, bounding-box, alpha-tested, fuzzy and ice) graphs.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// ---- the programs ----------------------------------------------------------------

/// `prop_def_gbuff_layered_2_directional_blend`: Layered2Plain's sets, the HSV
/// shift unmasked and the template's dither emission.
public struct Layered2PropProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().xy, i.texcoord8().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord9().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return true; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// `_alphatest`: the alpha's map takes TEXCOORD8.zw, the translucency's TEXCOORD7.xy.
public struct Layered2AlphaTestProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().xy, i.texcoord9().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().zw, i.texcoord10().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord10().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return false; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// `_vertAnim_vat_rigid_body_dynamic`: its vertex program's own sets come first.
public struct Layered2VatProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord11().xy, i.texcoord11().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord12().zw, i.texcoord13().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// `_vertAnim_wobble`: the translucency's colour map takes TEXCOORD9.xy.
public struct Layered2WobbleProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().zw, i.texcoord10().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().zw, i.texcoord11().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return false; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

// ---- the variants ----------------------------------------------------------------

/// The HSV shift replaces the colour.
public struct Layered2Unmasked : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return false; }
    [ForceInline] public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i) { return color; }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    [ForceInline] public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i) { return 0.0; }
};

/// `_emissive`: the edges, the cavities and the directional colour glow, each
/// by its own amount; the glow picks a colour off a ramp (tex89) laid over the
/// albedo, and is the emission, its faint values dithered.
public struct Layered2Emissive : IEnvLayered2Variant
{
    static float glow(D4Layered2Tints t)
    {
        return saturate(mat(EnvEdgeEmissive) * t.edge + mat(EnvCavityEmissive) * t.cavity +
                        mat(EnvDirectionalEmissive) * (mat(EnvUseDirectionalColor) > 0.5 ? t.directional : 0.0));
    }

    [ForceInline] public static bool hsvMasked() { return true; }
    public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i)
    {
        float g = saturate(glow(t));
        float2 rampUv = float2(g, 0.0);
        float3 ramp = tex89.SampleGrad(rampSampler, rampUv, d4DdxCoarse(rampUv) * d4GradientScale().x,
                                       d4DdyCoarse(rampUv) * d4GradientScale().y).rgb;
        return lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * g);
    }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return true; }
    public static float emission(D4Layered2Tints t, float threshold)
    {
        float g = glow(t);
        return g > 0.00499999989 ? g : (g * 200.0 >= threshold ? 0.00499999989 : 0.0);
    }
    [ForceInline] public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i) { return 0.0; }
};

/// `_worldPositionVariation`: the vertex program's TEXCOORD11.x picks a colour
/// and a roughness scale between two.
public struct Layered2Variation : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return true; }
    public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i)
    {
        return color * lerp(mat(EnvWorldSpaceVariationColor1).xyz, mat(EnvWorldSpaceVariationColor2).xyz, i.texcoord11().x);
    }
    public static float roughness(float rough, D4Interpolants i)
    {
        return lerp(mat(EnvWorldSpaceVariationRoughness1), mat(EnvWorldSpaceVariationRoughness2), i.texcoord11().x) * rough;
    }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    [ForceInline] public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i) { return 0.0; }
};

/// `_alphatest`'s alpha: the layers' albedo alphas by the blend (biased),
/// scaled, then towards a map (tex19).
public struct Layered2AlphaTested : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return true; }
    [ForceInline] public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i) { return color; }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i)
    {
        float a = saturate(mat(AlphaScalar) * lerp(alpha1, alpha2, saturate(mat(EnvAlphaBias) + blend)));
        return lerp(a, d4Sample(tex19, i.texcoord8().zw).x, mat(AlphaTextureInfluence));
    }
};

// ---- the graphs ------------------------------------------------------------------

/// The props': the hit flash on the finished surface, the occlusion capped by AOBrightness.
public struct EnvLayered2Prop : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2Ex<Layered2PropProgram, Layered2Unmasked>(i);
        s.ao = min(s.ao, mat(AOBrightness));
        d4PropHitFlashOn(s, i);
        return s;
    }
};

public struct EnvLayered2Emissive : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2Ex<Layered2Plain<false>, Layered2Emissive>(i); }
};

public struct EnvLayered2Variation : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2Ex<Layered2Plain<false>, Layered2Variation>(i); }
};

public struct EnvLayered2Vat : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2VatProgram>(i);
        s.ao = min(s.ao, mat(AOBrightness));
        return s;
    }
};

/// `_alphatest`: the alpha tested, and a tinted translucency map (where
/// EnvStaticUseTranslucencyMap says) packed into the targets' w as SpeedTree's is.
public struct EnvLayered2AlphaTest : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2Ex<Layered2AlphaTestProgram, Layered2AlphaTested>(i); }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4TranslucencyMapW(i.texcoord7().xy); }
};

/// The alpha-tested programs' translucency: a map (tex104 at @p uv), tinted,
/// where EnvStaticUseTranslucencyMap says; its gamma-encoded x and z in 4 bits
/// over flags (12 and 4 of 255), y whole.
float4 d4TranslucencyMapW(float2 uv)
{
    bool on = mat(EnvStaticUseTranslucencyMap) > 0.5;
    float4 w = float4(0.0, float(on) * 0.333333343, 0.0, 0.0);
    if (on)
    {
        float3 g = pow(mat(TranslucencyTint).xyz * d4Sample(tex104, uv).rgb, 0.454545438);
        w.x = round(g.x * 15.0) * 0.0627451017 + 0.0470588244;
        w.z = g.y;
        w.w = round(g.z * 15.0) * 0.0627451017 + 0.0156862754;
    }
    return w;
}

/// `_vertAnim_wobble`: the physical translucency, its colour map in TEXCOORD9.xy.
public struct EnvLayered2Wobble : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2WobbleProgram>(i); }
    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4Layered2Translucency(s, i.texcoord9().xy); }
};

/// `_albedoOnly_vertAnim_wobble`: the dye mask takes TEXCOORD10.xy.
public struct EnvLayered2AlbedoOnlyWobble : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2AlbedoOnly(i, i.texcoord10().xy); }
};

// ---- the one-layer blend's variants ----------------------------------------------

/// The layer's UV tiled by the bounding box the vertex program passes in TEXCOORD7.w.
float2 d4Layer1UvBox(float2 first, float2 second, D4Interpolants i)
{
    return d4LayerTileBox(d4LayerUv(mat(LayeredTileableUvSwitch), first, second),
                          float2(mat(Layer1UScale), mat(Layer1VScale)), mat(LayeredTiling1), i);
}

/// `prop_def_gbuff_layered_directional_blend` and its variants: the hit flash
/// on the finished surface; @p dither adds the template's dither emission.
D4Surface d4EnvLayered1Prop(D4Interpolants i, float2 uv, D4Layer1 layer, bool dither)
{
    D4Layered1 l = d4EnvLayered1Base(i, uv, layer);
    D4Surface s = l.s;
    s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
    s.emission = dither && l.threshold <= 0.0 ? 0.00499999989 : 0.0;
    d4PropHitFlashOn(s, i);
    return s;
}

public struct EnvLayered1Prop : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4EnvLayered1Prop(i, i.texcoord7().xy, d4TiledLayer1(i.texcoord7().xy, i.texcoord8().xy), true);
    }
};

/// `_vertanim_vrig_erratic`: the sets one further on.
public struct EnvLayered1PropErratic : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4EnvLayered1Prop(i, i.texcoord8().xy, d4TiledLayer1(i.texcoord8().xy, i.texcoord9().xy), true);
    }
};

/// `_tilingScaleBB`: tiled by the bounding box, no dither emission.
public struct EnvLayered1PropBox : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4EnvLayered1Prop(i, i.texcoord8().xy, d4Layer1At(d4Layer1UvBox(i.texcoord8().xy, i.texcoord9().xy, i)),
                                 false);
    }
};

/// `scene_def_gbuff_layered_directional_blend_tilingScaleBB`: tiled by the
/// bounding box; the HSV shift on the tinted colour, masked by an albedo's
/// alpha (TEXCOORD10.xy).
public struct EnvLayered1Box : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s =
            d4EnvLayered1Base(i, i.texcoord8().xy, d4Layer1At(d4Layer1UvBox(i.texcoord8().xy, i.texcoord9().xy, i))).s;
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(s.albedo * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        s.albedo = lerp(s.albedo, shifted, lerp(1.0, d4Sample(albedo, i.texcoord10().xy).w, mat(UseAlphaColorAsHSVMask)));
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        return s;
    }
};

/// `_alphatest`: the layer's albedo alpha, scaled, then towards a map (tex19
/// at TEXCOORD9.xy); the translucency map takes the mask's set.
public struct EnvLayered1AlphaTest : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4Layer1Uv(i.texcoord7().xy, i.texcoord8().xy);
        D4Surface s = d4EnvLayered1Base(i, i.texcoord7().xy, d4Layer1At(uv1)).s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        // The graph lays the mask's AO a second time, by the same influence.
        s.ao = saturate(lerp(1.0, s.ao, mat(EnvAOFromMask1Influence)));
        float alpha = saturate(mat(AlphaScalar) * d4Sample(tex11, uv1).w);
        s.alpha = lerp(alpha, d4Sample(tex19, i.texcoord9().xy).x, mat(AlphaTextureInfluence));
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4TranslucencyMapW(i.texcoord7().xy); }
};

/// `_fuzzy`: a velvet sheen. How far the surface turns from the eye (towards
/// none by EnvFuzzyShadingDirectionalInfluence) darkens the core and lights the
/// rim, and pulls the colour towards a core and an edge colour; metal keeps its own.
public struct EnvLayered1Fuzzy : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Layer1 layer = d4TiledLayer1(i.texcoord7().xy, i.texcoord8().xy);
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord7().xy, layer);
        D4Surface s = l.s;
        float3 c = s.albedo;
        float ndv = dot(normalize(-i.viewPosition()), d4TangentToView(s.normal, i));
        float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
        float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));

        float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
        float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
        float3 tinted = (coreShift + c) + (edgeShift - coreShift) * rim;
        float3 lit = (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing)) * c;
        float3 color = lerp(lit, tinted, mat(EnvColorOverrideInfluence));
        color = lerp(color, c, saturate(layer.metal + (l.mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0)));
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * color));
        return s;
    }
};

/// `_edgeTranslucency` (ice): a fresnel (of either face where FresnelDoubleSided
/// says) moves the roughness, the glow and the light passing through from
/// their inner values to their outer ones and lays a colour; mask.z (by its
/// influences) dims the glow and the light. No directional colour, no edge metal.
public struct EnvLayered1EdgeTranslucency : ID4TranslucentGraph
{
    static float fresnel(D4Interpolants i)
    {
        float d = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float either = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        return saturate(pow((1.0 - d) - (abs(d) - d) * either, mat(EnvFresnelPower)) * mat(EnvFresnelSlope));
    }

    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4Layer1Uv(i.texcoord7().xy, i.texcoord8().xy);
        float f = fresnel(i);
        D4Layer1 layer = d4Layer1At(uv1);
        layer.rough = layer.rough * saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), f));
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord7().xy, layer);
        D4Surface s = l.s;

        float3 color = lerp(l.tinted, mat(EnvFresnelColor).xyz, mat(EnvFresnelColorBoost) * f);
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * saturate(color)));
        s.metal = saturate(saturate(layer.metal) * 1.20000005);
        s.ao = l.mask.y;
        float glow = lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), f) * (1.0 - mat(EnvEmissiveMask1BInfluence) * l.mask.z) *
                     (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= l.threshold ? 0.00499999989 : 0.0);
        return s;
    }

    /// The light through: inner to outer colour over a base, packed as SpeedTree's,
    /// its y at least 1/255.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float f = fresnel(i);
        float mask = d4Sample(tex108, i.texcoord7().xy).z;
        float3 light = saturate(lerp(mat(EnvIceTranslucencyColorInner).xyz, mat(EnvIceTranslucencyColorOutter).xyz, f) +
                                mat(EnvIceTranslucencyBase)) *
                       (mat(TranslucencyScale) * (1.0 - mat(EnvTranslucencyMask1BInfluence) * mask));
        float3 g = pow(light, 0.454545438);
        return float4(round(g.x * 15.0) * 0.0627451017 + 0.0470588244, 0.0, max(0.00392156886, g.y),
                      round(g.z * 15.0) * 0.0627451017 + 0.0156862754);
    }
};

// ---- the two-layer blends over the one-layer base ---------------------------------

/// A second layer laid where @p fade rises above its height (layer 2's albedo
/// .w), scaled by the mask's z as the directional blend's is, over the
/// one-layer blend's base. @p layerStrengths: each layer's normal overwrites
/// the base by its own amount. The layer's metal is already masked by the blend.
/// @p clampRough as d4EnvLayered1Base's.
D4Layered1 d4EnvLayered2Faded(D4Interpolants i, float2 uv, float2 uv1, float2 uv2, float fade, bool layerStrengths,
                              out float blend, bool clampRough = true)
{
    float4 mask = d4Sample(tex108, uv);
    float4 albedo1 = d4Sample(tex11, uv1), albedo2 = d4Sample(tex13, uv2);
    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                       ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
    blend = saturate(saturate(fade - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) + height2)) *
                     mat(LayeredDirectionalPower2)) *
            mask1B;

    D4Layer1 layer;
    layer.normal = lerp(d4UnpackNormal(d4Sample(tex47, uv1).xy), d4UnpackNormal(d4Sample(tex48, uv2).xy), blend);
    layer.strength = layerStrengths ? lerp(mat(EnvNormal1OverwriteMultiplier), mat(EnvNormal2OverwriteMultiplier), blend) *
                                          mat(EnvNormalBlendOverwriteStrength)
                                    : mat(EnvNormalBlendOverwriteStrength);
    layer.albedo = lerp(albedo1.rgb, albedo2.rgb, blend);
    layer.rough = lerp(d4Sample(tex112, uv1).x, d4Sample(tex113, uv2).x, blend);
    layer.metal = (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                  (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness));
    return d4EnvLayered1Base(i, uv, layer, clampRough);
}

/// The scene's HSV shift on the finished colour, masked by an albedo's alpha at
/// @p maskUv, then the brightness and Helltide.
float3 d4LayeredHsvFinish(float3 color, float2 maskUv)
{
    float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift), mat(HSVSaturation),
                                           mat(HSVValue)));
    color = lerp(color, shifted, lerp(1.0, d4Sample(albedo, maskUv).w, mat(UseAlphaColorAsHSVMask)));
    return d4Helltide(saturate(mat(EnvAlbedoBrightness) * color));
}

/// `scene_def_gbuff_layered_2_WorldZGradient`: the second layer fades in with
/// the distance between two heights the vertex program passes (TEXCOORD13.y and
/// TEXCOORD12.z [inferred: the point's and the gradient's]); no edge metal.
public struct EnvLayered2WorldZGradient : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord9().zw, i.texcoord10().xy) * mat(LayeredTiling1);
        float2 uv2 = d4LayerUv(mat(LayeredTileableUvSwitchLayer2), i.texcoord10().zw, i.texcoord11().xy) * mat(LayeredTiling2);
        float fade = saturate(clamp(mat(SecondLayerOffset) +
                                        pow(abs(i.texcoord13().y - i.texcoord12().z), mat(SecondLayerFadePower)),
                                    0.0, 1.0));
        float blend;
        D4Layered1 l = d4EnvLayered2Faded(i, i.texcoord8().xy, uv1, uv2, fade, true, blend);
        D4Surface s = l.s;
        s.albedo = d4LayeredHsvFinish(s.albedo, i.texcoord9().xy);
        s.metal = saturate(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                                    (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness))) *
                           1.20000005);
        return s;
    }
};

/// `scene_def_gbuff_layered_2_worldPositionBlend_tilingScaleBB`: the second
/// layer shows outside a band of world height (the world-position line's),
/// tiled by the bounding box; the template's dither emission.
public struct EnvLayered2WorldBlendBox : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4LayerTileBox(d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord8().zw, i.texcoord9().zw),
                                    float2(mat(Layer1UScale), mat(Layer1VScale)), mat(LayeredTiling1), i);
        float2 uv2 = d4LayerTileBox(d4LayerUv(mat(LayeredTileableUvSwitchLayer2), i.texcoord10().xy, i.texcoord10().zw),
                                    float2(mat(Layer2UScale), mat(Layer2VScale)), mat(LayeredTiling2), i);
        float height = (d4InverseView()[2].w - d4ObjectPosition().z) + d4ViewToWorld(i.viewPosition()).z;
        float low = saturate(((mat(EnvWorldPositionLineLowWidth) + height) - mat(EnvWorldPositionLineLowHeight)) /
                             (mat(EnvWorldPositionLineLowWidth) * 2.0));
        float high = saturate(((mat(EnvWorldPositionLineWidth) + height) - mat(EnvWorldPositionLineHeight)) /
                              (mat(EnvWorldPositionLineWidth) * 2.0));
        float fade = saturate(mat(EnvWorldPositionInfluence) *
                              (1.0 - saturate((1.0 - low * low * (3.0 - low * 2.0)) + high * high * (3.0 - high * 2.0))));
        float blend;
        D4Layered1 l = d4EnvLayered2Faded(i, i.texcoord9().xy, uv1, uv2, fade, false, blend, false);
        D4Surface s = l.s;
        s.albedo = d4LayeredHsvFinish(s.albedo, i.texcoord8().xy);
        s.emission = l.threshold <= 0.0 ? 0.00499999989 : 0.0;
        return s;
    }
};

/// `*_layered_bidirectionalXY_directionalZ`: the bidirectional blend's layer on
/// the world's YZ and XZ planes (the masks' power fixed at 5), and a second
/// (tex48, tex13, tex113) on the XY plane where the surface faces up or down.
/// The top layer's normal is turned by 5 radians, the turn folded into its
/// unpacking. The HSV shift as the scene's, masked by an albedo (TEXCOORD8.xy).
public struct EnvLayered1BidirectionalZ : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 q = 1.0 - mat(EnvWorldProjectionTiling) * d4WorldPosition(i);
        float3 p = q * mat(LayeredTiling1);
        float2 top = mat(LayeredTiling2) * q.yx;
        float3 n = d4ViewToWorld(i.viewNormal());
        float towardsX = saturate(pow(abs(n.x), 5.0));
        float towardsY = pow(abs(dot(n, float3(0.0, 1.0, 0.0))), 5.0);
        float towardsZ = pow(abs(dot(n, float3(0.0, 0.0, 1.0))), 5.0);

        float3 nA = d4UnpackNormal(d4Sample(tex47, p.yz).xy);
        float3 nB = d4UnpackNormal(d4Sample(tex47, p.xz).xy);
        float bx = nB.x * (dot(n, float3(0.0, 1.0, 0.0)) >= 0.0 ? -1.0 : 1.0);
        float3 proj = float3(lerp(bx, nA.x * (dot(n, float3(1.0, 0.0, 0.0)) >= 0.0 ? 1.0 : -1.0), towardsX),
                             towardsX * (nB.y - nA.y) - nB.y, lerp(nB.z, nA.z, towardsX));
        bool alongUp = abs(dot(n, float3(0.0, 0.0, 1.0))) >= 0.999899983;
        float3 bitangent = alongUp ? float3(0.0, 1.0, 0.0) : normalize(float3(n.x * n.z, n.z * n.y, n.x * -n.x - n.y * n.y));
        float2 tangent = alongUp ? float2(1.0, 0.0) : normalize(float3(n.y, -n.x, 0.0)).xy;
        float3 world = float3(bitangent.xy * proj.y + proj.z * n.xy + tangent * proj.x,
                              bitangent.z * proj.y + proj.z * n.z);

        float2 t = d4Sample(tex48, top).xy;
        float3 topNormal = float3((t.y * 1.91784859 + -1.24258649) + t.x * 0.567324400,
                                  (0.675262094 - t.x * 1.91784859) + t.y * 0.567324400, d4UnpackNormal(t).z);
        world = lerp(world, topNormal, saturate(pow(abs(n.z), 5.0)));

        D4Layer1 layer;
        layer.normal = d4ViewToTangent(mul((float3x3)d4View(), world), i);
        layer.strength = mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(lerp(d4Sample(tex11, p.yz).rgb, d4Sample(tex11, p.xz).rgb, towardsY), d4Sample(tex13, top).rgb,
                            towardsZ);
        layer.rough = lerp(lerp(d4Sample(tex112, p.yz).x, d4Sample(tex112, p.xz).x, towardsY), d4Sample(tex113, top).x,
                           towardsZ);
        layer.metal = mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, p.yz).x : mat(Metalness);

        D4Surface s = d4EnvLayered1Base(i, i.texcoord7().xy, layer).s;
        s.albedo = d4LayeredHsvFinish(s.albedo, i.texcoord8().xy);
        s.metal = saturate(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * towardsY) * layer.metal) * 1.20000005);
        return s;
    }
};
