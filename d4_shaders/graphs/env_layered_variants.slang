// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The layered blends' further variants: the two-layer one's programs' UV sets
// and the nodes they add (IEnvLayered2Variant), and the one-layer one's
// (prop, bounding-box, alpha-tested, fuzzy and ice) graphs.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// ---- the programs ----------------------------------------------------------------

/// `prop_def_gbuff_layered_2_directional_blend`: Layered2Plain's sets, the HSV
/// shift unmasked and the template's dither emission.
public struct Layered2PropProgram : IEnvLayered2Program
{
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord8().xy, i.texcoord8().zw); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord9().zw; }
    [ForceInline] public override static bool hsvShift() { return true; }
};

/// `_alphatest`: the alpha's map takes TEXCOORD8.zw, the translucency's TEXCOORD7.xy.
public struct Layered2AlphaTestProgram : IEnvLayered2Program
{
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord8().xy, i.texcoord9().xy); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord9().zw, i.texcoord10().zw); }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] public override static bool emission() { return false; }
};

/// `_vertAnim_vat_rigid_body_dynamic`: its vertex program's own sets come first.
public struct Layered2VatProgram : IEnvLayered2Program
{
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord11().xy, i.texcoord11().zw); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord12().zw, i.texcoord13().xy); }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord12().xy; }
};

/// `_vertAnim_wobble`: the translucency's colour map takes TEXCOORD9.xy.
public struct Layered2WobbleProgram : IEnvLayered2Program
{
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord9().zw, i.texcoord10().xy); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord10().zw, i.texcoord11().zw); }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] public override static bool emission() { return false; }
};

// ---- the variants ----------------------------------------------------------------

/// The HSV shift replaces the colour.
public struct Layered2Unmasked : IEnvLayered2Variant
{
    [ForceInline] public override static bool hsvMasked() { return false; }
};

/// `_emissive`: the edges, the cavities and the directional colour glow, each
/// by its own amount; the glow picks a colour off a ramp (tex89) laid over the
/// albedo, and is the emission, its faint values dithered.
public struct Layered2Emissive : IEnvLayered2Variant
{
    static float glow(env::Layered2Tints tints)
    {
        return saturate(mat(EnvEdgeEmissive) * tints.edge + mat(EnvCavityEmissive) * tints.cavity +
                        mat(EnvDirectionalEmissive) * (mat(EnvUseDirectionalColor) > 0.5 ? tints.directional : 0.0));
    }

    public override static float3 afterDye(float3 color, env::Layered2Tints tints, Interpolants i)
    {
        float g = saturate(glow(tints));
        float2 rampUv = float2(g, 0.0);
        float3 ramp = sampleMapWith(tex89, rampSampler, rampUv).rgb;
        return lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * g);
    }
    [ForceInline] public override static bool emissive() { return true; }
    public override static float emission(env::Layered2Tints tints, float threshold)
    {
        float g = glow(tints);
        return ditheredGlow(g, threshold);
    }
};

/// `_worldPositionVariation`: the vertex program's TEXCOORD11.x picks a colour
/// and a roughness scale between two.
public struct Layered2Variation : IEnvLayered2Variant
{
    public override static float3 afterDye(float3 color, env::Layered2Tints tints, Interpolants i)
    {
        return color * lerp(mat(EnvWorldSpaceVariationColor1).xyz, mat(EnvWorldSpaceVariationColor2).xyz, i.texcoord11().x);
    }
    public override static float roughness(float rough, Interpolants i)
    {
        return lerp(mat(EnvWorldSpaceVariationRoughness1), mat(EnvWorldSpaceVariationRoughness2), i.texcoord11().x) * rough;
    }
};

/// `_alphatest`'s alpha: the layers' albedo alphas by the blend (biased),
/// scaled, then towards a map (tex19).
public struct Layered2AlphaTested : IEnvLayered2Variant
{
    public override static float alpha(float blend, float alpha1, float alpha2, Interpolants i)
    {
        float a = saturate(mat(AlphaScalar) * lerp(alpha1, alpha2, saturate(mat(EnvAlphaBias) + blend)));
        return lerp(a, sampleMap(tex19, i.texcoord8().zw).x, mat(AlphaTextureInfluence));
    }
};

// ---- the graphs ------------------------------------------------------------------

/// The props': the hit flash on the finished surface, the occlusion capped by AOBrightness.
public struct EnvLayered2Prop : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2Ex<Layered2PropProgram, Layered2Unmasked>(i);
        s.ao = min(s.ao, mat(AOBrightness));
        env::propHitFlashOn(s, i);
        return s;
    }
};

public struct EnvLayered2Emissive : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2Ex<Layered2Plain<false>, Layered2Emissive>(i); }
};

public struct EnvLayered2Variation : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2Ex<Layered2Plain<false>, Layered2Variation>(i); }
};

public struct EnvLayered2Vat : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2VatProgram>(i);
        s.ao = min(s.ao, mat(AOBrightness));
        return s;
    }
};

/// `_alphatest`: the alpha tested, and a tinted translucency map (where
/// EnvStaticUseTranslucencyMap says) packed into the targets' w as SpeedTree's is.
public struct EnvLayered2AlphaTest : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2Ex<Layered2AlphaTestProgram, Layered2AlphaTested>(i); }

    public static float4 translucency(Surface s, Interpolants i) { return env::translucencyMapW(i.texcoord7().xy); }
};

namespace diablo4::env
{
/// The alpha-tested programs' translucency: a map (tex104 at @p uv), tinted,
/// where EnvStaticUseTranslucencyMap says; its gamma-encoded x and z in 4 bits
/// over flags (12 and 4 of 255), y whole.
float4 translucencyMapW(float2 uv)
{
    bool on = mat(EnvStaticUseTranslucencyMap) > 0.5;
    float4 w = float4(0.0, float(on) * gbuffer::kShadingIdStep, 0.0, 0.0);
    if (on)
        w.xzw = gbuffer::translucencyLanes(mat(TranslucencyTint).xyz * sampleMap(tex104, uv).rgb).xzw;
    return w;
}

/// The layer's UV tiled by the bounding box the vertex program passes in TEXCOORD7.w.
float2 layer1UvBox(float2 first, float2 second, Interpolants i)
{
    return layerTileBox(layerUv(mat(LayeredTileableUvSwitch), first, second),
                          float2(mat(Layer1UScale), mat(Layer1VScale)), mat(LayeredTiling1), i);
}

/// `prop_def_gbuff_layered_directional_blend` and its variants: the hit flash
/// on the finished surface; @p dither adds the template's dither emission.
Surface layered1Prop(Interpolants i, float2 uv, Layer1 layer, bool dither)
{
    Layered1 l = layered1Base(i, uv, layer);
    Surface s = l.s;
    s.albedo = helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
    s.emission = dither && l.threshold <= 0.0 ? kGlowFloor : 0.0;
    propHitFlashOn(s, i);
    return s;
}

/// A second layer laid where @p fade rises above its height (layer 2's albedo
/// .w), scaled by the mask's z as the directional blend's is, over the
/// one-layer blend's base. @p layerStrengths: each layer's normal overwrites
/// the base by its own amount. The layer's metal is already masked by the blend.
/// @p clampRough as layered1Base's.
Layered1 layered2Faded(Interpolants i, float2 uv, float2 uv1, float2 uv2, float fade, bool layerStrengths,
                              out float blend, bool clampRough = true)
{
    float4 mask = sampleMap(tex108, uv);
    float4 albedo1 = sampleMap(tex11, uv1), albedo2 = sampleMap(tex13, uv2);
    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float mask1B = directionalMask1B(mask.z);
    blend = layer2Blend(fade, height2) * mask1B;

    Layer1 layer;
    layer.normal = lerp(unpackNormal(sampleMap(tex47, uv1).xy), unpackNormal(sampleMap(tex48, uv2).xy), blend);
    layer.strength = layerStrengths ? lerp(mat(EnvNormal1OverwriteMultiplier), mat(EnvNormal2OverwriteMultiplier), blend) *
                                          mat(EnvNormalBlendOverwriteStrength)
                                    : mat(EnvNormalBlendOverwriteStrength);
    layer.albedo = lerp(albedo1.rgb, albedo2.rgb, blend);
    layer.rough = lerp(sampleMap(tex112, uv1).x, sampleMap(tex113, uv2).x, blend);
    layer.metal = (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                  (mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness));
    return layered1Base(i, uv, layer, clampRough);
}

/// The scene's HSV shift on the finished colour, masked by an albedo's alpha at
/// @p maskUv, then the brightness and Helltide.
float3 layeredHsvFinish(float3 color, float2 maskUv)
{
    float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift), mat(HSVSaturation),
                                           mat(HSVValue)));
    color = lerp(color, shifted, lerp(1.0, sampleMap(albedo, maskUv).w, mat(UseAlphaColorAsHSVMask)));
    return helltide(saturate(mat(EnvAlbedoBrightness) * color));
}
} // namespace diablo4::env

/// `_vertAnim_wobble`: the physical translucency, its colour map in TEXCOORD9.xy.
public struct EnvLayered2Wobble : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2WobbleProgram>(i); }
    public static float4 translucency(Surface s, Interpolants i) { return env::layered2Translucency(s, i.texcoord9().xy); }
};

/// `_albedoOnly_vertAnim_wobble`: the dye mask takes TEXCOORD10.xy.
public struct EnvLayered2AlbedoOnlyWobble : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2AlbedoOnly(i, i.texcoord10().xy); }
};

// ---- the one-layer blend's variants ----------------------------------------------

public struct EnvLayered1Prop : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::layered1Prop(i, i.texcoord7().xy, env::tiledLayer1(i.texcoord7().xy, i.texcoord8().xy), true);
    }
};

/// `_vertanim_vrig_erratic`: the sets one further on.
public struct EnvLayered1PropErratic : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::layered1Prop(i, i.texcoord8().xy, env::tiledLayer1(i.texcoord8().xy, i.texcoord9().xy), true);
    }
};

/// `_tilingScaleBB`: tiled by the bounding box, no dither emission.
public struct EnvLayered1PropBox : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::layered1Prop(i, i.texcoord8().xy, env::layer1At(env::layer1UvBox(i.texcoord8().xy, i.texcoord9().xy, i)),
                                 false);
    }
};

/// `scene_def_gbuff_layered_directional_blend_tilingScaleBB`: tiled by the
/// bounding box; the HSV shift on the tinted colour, masked by an albedo's
/// alpha (TEXCOORD10.xy).
public struct EnvLayered1Box : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s =
            env::layered1Base(i, i.texcoord8().xy, env::layer1At(env::layer1UvBox(i.texcoord8().xy, i.texcoord9().xy, i))).s;
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(s.albedo * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        s.albedo = lerp(s.albedo, shifted, lerp(1.0, sampleMap(albedo, i.texcoord10().xy).w, mat(UseAlphaColorAsHSVMask)));
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        return s;
    }
};

/// `_alphatest`: the layer's albedo alpha, scaled, then towards a map (tex19
/// at TEXCOORD9.xy); the translucency map takes the mask's set.
public struct EnvLayered1AlphaTest : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv1 = env::layer1Uv(i.texcoord7().xy, i.texcoord8().xy);
        Surface s = env::layered1Base(i, i.texcoord7().xy, env::layer1At(uv1)).s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        // The graph lays the mask's AO a second time, by the same influence.
        s.ao = saturate(lerp(1.0, s.ao, mat(EnvAOFromMask1Influence)));
        float alpha = saturate(mat(AlphaScalar) * sampleMap(tex11, uv1).w);
        s.alpha = lerp(alpha, sampleMap(tex19, i.texcoord9().xy).x, mat(AlphaTextureInfluence));
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return env::translucencyMapW(i.texcoord7().xy); }
};

/// `_fuzzy`: a velvet sheen. How far the surface turns from the eye (towards
/// none by EnvFuzzyShadingDirectionalInfluence) darkens the core and lights the
/// rim, and pulls the colour towards a core and an edge colour; metal keeps its own.
public struct EnvLayered1Fuzzy : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Layer1 layer = env::tiledLayer1(i.texcoord7().xy, i.texcoord8().xy);
        env::Layered1 l = env::layered1Base(i, i.texcoord7().xy, layer);
        Surface s = l.s;
        float3 c = s.albedo;
        float ndv = dot(normalize(-i.viewPosition()), tangentToView(s.normal, i));
        float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
        float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));

        float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
        float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
        float3 tinted = (coreShift + c) + (edgeShift - coreShift) * rim;
        float3 lit = (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing)) * c;
        float3 color = lerp(lit, tinted, mat(EnvColorOverrideInfluence));
        color = lerp(color, c, saturate(layer.metal + (l.mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0)));
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * color));
        return s;
    }
};

/// `_edgeTranslucency` (ice): a fresnel (of either face where FresnelDoubleSided
/// says) moves the roughness, the glow and the light passing through from
/// their inner values to their outer ones and lays a colour; mask.z (by its
/// influences) dims the glow and the light. No directional colour, no edge metal.
public struct EnvLayered1EdgeTranslucency : ITranslucentGraph
{
    static float fresnel(Interpolants i)
    {
        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float either = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        return saturate(pow((1.0 - nDotV) - (abs(nDotV) - nDotV) * either, mat(EnvFresnelPower)) * mat(EnvFresnelSlope));
    }

    public static Surface evaluate(Interpolants i)
    {
        float2 uv1 = env::layer1Uv(i.texcoord7().xy, i.texcoord8().xy);
        float f = fresnel(i);
        env::Layer1 layer = env::layer1At(uv1);
        layer.rough = layer.rough * saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), f));
        env::Layered1 l = env::layered1Base(i, i.texcoord7().xy, layer);
        Surface s = l.s;

        float3 color = lerp(l.tinted, mat(EnvFresnelColor).xyz, mat(EnvFresnelColorBoost) * f);
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * saturate(color)));
        s.metal = boostedMetal(saturate(layer.metal));
        s.ao = l.mask.y;
        float glow = lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), f) * (1.0 - mat(EnvEmissiveMask1BInfluence) * l.mask.z) *
                     (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        s.emission = ditheredGlow(glow, l.threshold);
        return s;
    }

    /// The light through: inner to outer colour over a base, packed as SpeedTree's,
    /// its y at least 1/255.
    public static float4 translucency(Surface s, Interpolants i)
    {
        float f = fresnel(i);
        float mask = sampleMap(tex108, i.texcoord7().xy).z;
        float3 light = saturate(lerp(mat(EnvIceTranslucencyColorInner).xyz, mat(EnvIceTranslucencyColorOutter).xyz, f) +
                                mat(EnvIceTranslucencyBase)) *
                       (mat(TranslucencyScale) * (1.0 - mat(EnvTranslucencyMask1BInfluence) * mask));
        return gbuffer::translucencyLanesLit(light);
    }
};

// ---- the two-layer blends over the one-layer base ---------------------------------

/// `scene_def_gbuff_layered_2_WorldZGradient`: the second layer fades in with
/// the distance between two heights the vertex program passes (TEXCOORD13.y and
/// TEXCOORD12.z [inferred: the point's and the gradient's]); no edge metal.
public struct EnvLayered2WorldZGradient : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv1 = env::layerUv(mat(LayeredTileableUvSwitch), i.texcoord9().zw, i.texcoord10().xy) * mat(LayeredTiling1);
        float2 uv2 = env::layerUv(mat(LayeredTileableUvSwitchLayer2), i.texcoord10().zw, i.texcoord11().xy) * mat(LayeredTiling2);
        float fade = saturate(clamp(mat(SecondLayerOffset) +
                                        pow(abs(i.texcoord13().y - i.texcoord12().z), mat(SecondLayerFadePower)),
                                    0.0, 1.0));
        float blend;
        env::Layered1 l = env::layered2Faded(i, i.texcoord8().xy, uv1, uv2, fade, true, blend);
        Surface s = l.s;
        s.albedo = env::layeredHsvFinish(s.albedo, i.texcoord9().xy);
        s.metal = saturate(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                                    (mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness))) *
                           1.20000005);
        return s;
    }
};

/// `scene_def_gbuff_layered_2_worldPositionBlend_tilingScaleBB`: the second
/// layer shows outside a band of world height (the world-position line's),
/// tiled by the bounding box; the template's dither emission.
public struct EnvLayered2WorldBlendBox : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv1 = env::layerTileBox(env::layerUv(mat(LayeredTileableUvSwitch), i.texcoord8().zw, i.texcoord9().zw),
                                    float2(mat(Layer1UScale), mat(Layer1VScale)), mat(LayeredTiling1), i);
        float2 uv2 = env::layerTileBox(env::layerUv(mat(LayeredTileableUvSwitchLayer2), i.texcoord10().xy, i.texcoord10().zw),
                                    float2(mat(Layer2UScale), mat(Layer2VScale)), mat(LayeredTiling2), i);
        float height = (scene::inverseView()[2].w - draw::objectPosition().z) + viewToWorld(i.viewPosition()).z;
        float low = saturate(((mat(EnvWorldPositionLineLowWidth) + height) - mat(EnvWorldPositionLineLowHeight)) /
                             (mat(EnvWorldPositionLineLowWidth) * 2.0));
        float high = saturate(((mat(EnvWorldPositionLineWidth) + height) - mat(EnvWorldPositionLineHeight)) /
                              (mat(EnvWorldPositionLineWidth) * 2.0));
        float fade = saturate(mat(EnvWorldPositionInfluence) *
                              (1.0 - saturate((1.0 - smoothCurve(low)) + smoothCurve(high))));
        float blend;
        env::Layered1 l = env::layered2Faded(i, i.texcoord9().xy, uv1, uv2, fade, false, blend, false);
        Surface s = l.s;
        s.albedo = env::layeredHsvFinish(s.albedo, i.texcoord8().xy);
        s.emission = l.threshold <= 0.0 ? kGlowFloor : 0.0;
        return s;
    }
};

/// `*_layered_bidirectionalXY_directionalZ`: the bidirectional blend's layer on
/// the world's YZ and XZ planes (the masks' power fixed at 5), and a second
/// (tex48, tex13, tex113) on the XY plane where the surface faces up or down.
/// The top layer's normal is turned by 5 radians, the turn folded into its
/// unpacking. The HSV shift as the scene's, masked by an albedo (TEXCOORD8.xy).
public struct EnvLayered1BidirectionalZ : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 q = 1.0 - mat(EnvWorldProjectionTiling) * worldPosition(i);
        float3 p = q * mat(LayeredTiling1);
        float2 top = mat(LayeredTiling2) * q.yx;
        float3 n = viewToWorld(i.viewNormal());
        float towardsX = saturate(pow(abs(n.x), 5.0));
        float towardsY = pow(abs(dot(n, float3(0.0, 1.0, 0.0))), 5.0);
        float towardsZ = pow(abs(dot(n, float3(0.0, 0.0, 1.0))), 5.0);

        float3 nA = unpackNormal(sampleMap(tex47, p.yz).xy);
        float3 nB = unpackNormal(sampleMap(tex47, p.xz).xy);
        float bx = nB.x * (dot(n, float3(0.0, 1.0, 0.0)) >= 0.0 ? -1.0 : 1.0);
        float3 proj = float3(lerp(bx, nA.x * (dot(n, float3(1.0, 0.0, 0.0)) >= 0.0 ? 1.0 : -1.0), towardsX),
                             towardsX * (nB.y - nA.y) - nB.y, lerp(nB.z, nA.z, towardsX));
        bool alongUp = alongUp(n);
        float3 bitangent = alongUp ? float3(0.0, 1.0, 0.0) : normalize(float3(n.x * n.z, n.z * n.y, n.x * -n.x - n.y * n.y));
        float2 tangent = alongUp ? float2(1.0, 0.0) : normalize(float3(n.y, -n.x, 0.0)).xy;
        float3 world = float3(bitangent.xy * proj.y + proj.z * n.xy + tangent * proj.x,
                              bitangent.z * proj.y + proj.z * n.z);

        float2 t = sampleMap(tex48, top).xy;
        float3 topNormal = float3((t.y * 1.91784859 + -1.24258649) + t.x * 0.567324400,
                                  (0.675262094 - t.x * 1.91784859) + t.y * 0.567324400, unpackNormal(t).z);
        world = lerp(world, topNormal, saturate(pow(abs(n.z), 5.0)));

        env::Layer1 layer;
        layer.normal = viewToTangent(mul((float3x3)scene::view(), world), i);
        layer.strength = mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(lerp(sampleMap(tex11, p.yz).rgb, sampleMap(tex11, p.xz).rgb, towardsY), sampleMap(tex13, top).rgb,
                            towardsZ);
        layer.rough = lerp(lerp(sampleMap(tex112, p.yz).x, sampleMap(tex112, p.xz).x, towardsY), sampleMap(tex113, top).x,
                           towardsZ);
        layer.metal = mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, p.yz).x : mat(Metalness);

        Surface s = env::layered1Base(i, i.texcoord7().xy, layer).s;
        s.albedo = env::layeredHsvFinish(s.albedo, i.texcoord8().xy);
        s.metal = boostedMetal(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * towardsY) * layer.metal));
        return s;
    }
};
