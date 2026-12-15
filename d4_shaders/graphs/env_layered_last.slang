// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The last layered environment shaders (P32), each the nearest built graph
// with what its program adds or drops.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// A two-layer program whose graph may lay a detail normal on layer 2, or have
/// no world dye (then its maps are not the program's, and are never read).
public interface IEnvLayered2LastProgram : IEnvLayered2Program
{
    /// Layer 2's tangent normal, from its map's.
    static float3 layer2Normal(float3 n2, D4Interpolants i);
    static bool worldDye();
}

/// The detail normal (tex49 at @p uv) laid on @p n: whiteout, normalised.
public float3 d4DetailNormal(float3 n, float2 uv)
{
    float3 d = d4UnpackNormal(d4Sample(tex49, uv).xy);
    return normalize(float3(d.xy * n.z + d.z * n.xy, d.z * n.z));
}

/// d4EnvLayered2Tinted, with the program's layer-2 normal and world dye.
public D4Surface d4EnvLayered2Last<P : IEnvLayered2LastProgram, X : IEnvLayered2Variant>(D4Interpolants i,
                                                                                         out float3 tinted)
{
    float2 uv = P.maskUv(i);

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

    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = saturate(saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(baseNormal, i)))) +
         mat(LayeredDirectionalBias2)) * 2.0)))));
    float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                       ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
    float blend = saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) +
                                                       height2)) *
                           mat(LayeredDirectionalPower2)) * mask1B;

    float3 n1 = d4UnpackNormal(d4Sample(tex47, uv1).xy);
    float3 n2 = P.layer2Normal(d4UnpackNormal(d4Sample(tex48, uv2).xy), i);
    float strength = mat(EnvNormalBlendOverwriteStrength);
    float2 nxy = (n1.xy + baseNormal.xy) + blend * (n2.xy - n1.xy) - strength * baseNormal.xy;
    float nz = ((n1.z - baseNormal.z) + blend * (n2.z - n1.z)) * strength + baseNormal.z;
    float3 surfaceNormal = normalize(float3(nxy, nz));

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

    if (P.worldDye())
    {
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
    }
    D4Layered2Tints tints;
    tints.edge = edge;
    tints.cavity = cavity;
    tints.directional = directional;
    color = X.afterDye(color, tints, i);

    if (P.hsvShift())
    {
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        if (X.hsvMasked())
            color = lerp(color, shifted, lerp(1.0, d4Sample(albedo, P.hsvMaskUv(i)).w, mat(UseAlphaColorAsHSVMask)));
        else
            color = shifted;
    }
    tinted = color;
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
    float layerRough = mat(LayeredRoughnessMultiplier) * lerp(d4Sample(tex112, uv1).x, d4Sample(tex113, uv2).x, blend);
    float rough = X.roughness(lerp(layerRough, saturate(edgeRough + layerRough), edgeRough), i);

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

/// `scene_def_gbuff_layered_2_directional_blend_detailNormal`: the detail
/// normal (TEXCOORD8.xy) on layer 2, no world dye.
public struct Layered2DetailProgram : IEnvLayered2LastProgram
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().zw, i.texcoord9().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().zw, i.texcoord10().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    public static float3 layer2Normal(float3 n2, D4Interpolants i) { return d4DetailNormal(n2, i.texcoord8().xy); }
    [ForceInline] public static bool worldDye() { return false; }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// `_detailNormal_alphatest`: layer 1's second set and layer 2's move on (TEXCOORD9.zw, 10.xy and 10.zw).
public struct Layered2DetailAlphaTestProgram : IEnvLayered2LastProgram
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().zw, i.texcoord9().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord10().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    public static float3 layer2Normal(float3 n2, D4Interpolants i) { return d4DetailNormal(n2, i.texcoord8().xy); }
    [ForceInline] public static bool worldDye() { return false; }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// Layered2AlphaTested with its map (tex19) in TEXCOORD9.xy.
public struct Layered2AlphaTestedAt9xy : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return true; }
    [ForceInline] public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i) { return color; }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i)
    {
        float a = saturate(mat(AlphaScalar) * lerp(alpha1, alpha2, saturate(mat(EnvAlphaBias) + blend)));
        return lerp(a, d4Sample(tex19, i.texcoord9().xy).x, mat(AlphaTextureInfluence));
    }
};

public struct EnvLayered2Detail : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 tinted;
        return d4EnvLayered2Last<Layered2DetailProgram, Layered2Standard>(i, tinted);
    }
};

public struct EnvLayered2DetailAlphaTest : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 tinted;
        return d4EnvLayered2Last<Layered2DetailAlphaTestProgram, Layered2AlphaTestedAt9xy>(i, tinted);
    }
};

/// `scene_def_gbuff_layered_directional_blend_low_quality`: the one-layer
/// blend whose edge and cavity tints are constant overrides (where
/// UseLowQualityCavityConstants says), with no emission.
public struct EnvLayered1LowQuality : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Layer1 layer = d4TiledLayer1(i.texcoord7().xy, i.texcoord8().xy);
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord7().xy, layer);
        float3 color = layer.albedo;
        if (mat(UseLowQualityCavityConstants) > 0.5)
            color = lerp(lerp(color, mat(LayeredEdgeColor).xyz, mat(LowQualityEdgeOverride)), mat(LayeredCavityColor).xyz,
                         mat(LowQualityCavityOverride));
        float directional =
            d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ)),
                         l.worldNormal, mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
            mat(LayeredDirectionalOpacity);
        color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                            : color);
        D4Surface s = l.s;
        s.albedo = d4Helltide(saturate(color * mat(EnvAlbedoBrightness)));
        return s;
    }
};

/// `scene_def_gbuff_layered_directional_blend_fuzzy_masking_nearMask`:
/// EnvLayered1FuzzyBox on the sets from TEXCOORD7, the near mask for the box's.
public struct EnvLayered1FuzzyNearMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4LayeredFuzzyAt(i, i.texcoord7().xy, i.texcoord8().xy);
        s.alpha = s.coverage * d4NearMask(i, d4DitherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};

/// `IGC_BLD1200_groundPetalFX_..._edgeTranslucency`: the ice blend whose
/// albedo withers to grey (0.2) as the cinematic's frame passes a petal's own
/// (tex87's x, at TEXCOORD8.xy, its y the withering's strength).
public struct EnvLayered1PetalEdgeTranslucency : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvLayered1EdgeTranslucency.evaluate(i);
        float f = EnvLayered1EdgeTranslucency.fresnel(i);
        D4Layered1 l = d4EnvLayered1Base(i, i.texcoord7().xy, d4Layer1At(d4Layer1Uv(i.texcoord7().xy, i.texcoord8().xy)));
        float3 c = saturate(mat(EnvAlbedoBrightness) *
                            saturate(lerp(l.tinted, mat(EnvFresnelColor).xyz, mat(EnvFresnelColorBoost) * f)));
        float2 petal = d4Sample(tex87, i.texcoord8().xy).xy;
        float wither = (1.0 - petal.x / clamp(mat(IGCScalarFrame), 0.0, 1.0)) * petal.y;
        // 20 is spelled one ulp up, as the program has it.
        float k = clamp(wither * 5.0 * (1.0 - clamp(1.0 - (wither - 0.2) * asfloat(0x41A00001u), 0.0, 1.0)), 0.0, 1.0);
        s.albedo = ((c - 0.2) + (saturate(d4LumaRec709(c)) - c) * (mat(EnvDoHelltideMods) * d4HelltideDesaturation())) * k +
                   0.2;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return EnvLayered1EdgeTranslucency.translucency(s, i); }
};

/// The untinted HSV shift of @p color, its value scaled by the brightness
/// before the hue's channels (the props' order).
float3 d4HsvShiftBright(float3 color)
{
    float3 hsv = d4HsvShift(d4RgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue));
    float h6 = hsv.x * 6.0;
    float3 rgb = saturate(float3(abs(h6 - 3.0) - 1.0, 2.0 - abs(h6 - 2.0), 2.0 - abs(h6 - 4.0)));
    return saturate((mat(EnvAlbedoBrightness) * hsv.z) * ((rgb - 1.0) * hsv.y + 1.0));
}

/// `prop_def_gbuff_layered_2_directional_blend_HSVcontrol`: the scene's
/// HSVcontrol graph under the props' hit flash, its occlusion uncapped.
public struct EnvLayered2PropHsvControl : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 dyed;
        D4Surface s = d4EnvLayered2Tinted<Layered2Plain<false>, Layered2Standard>(i, dyed);
        s.albedo = d4Helltide(d4HsvShiftBright(dyed));
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_edgeTranslucency`: the scene's
/// two-layer ice (EnvLayered2EdgeTranslucency) with the props' hit flash; its
/// alpha is 1 for the test.
public struct EnvLayered2PropEdgeTranslucency : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvLayered2EdgeTranslucency.evaluate(i);
        s.alpha = 1.0;
        d4PropHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return EnvLayered2EdgeTranslucency.translucency(s, i); }
};

/// `prop_def_gsoft_layered_2_WorldZGradient`: the scene's world-height fade
/// (EnvLayered2WorldZGradient) on the props' sets (one register earlier), no
/// HSV shift or dither cut, the mask's y as AO, the template's dither emission
/// and the props' hit flash.
public struct EnvLayered2PropWorldZGradient : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv1 = d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord9().xy, i.texcoord9().zw) * mat(LayeredTiling1);
        float2 uv2 = d4LayerUv(mat(LayeredTileableUvSwitchLayer2), i.texcoord10().xy, i.texcoord10().zw) * mat(LayeredTiling2);
        float fade = saturate(clamp(mat(SecondLayerOffset) +
                                        pow(abs(i.texcoord12().y - i.texcoord11().z), mat(SecondLayerFadePower)),
                                    0.0, 1.0));
        float blend;
        D4Layered1 l = d4EnvLayered2Faded(i, i.texcoord8().xy, uv1, uv2, fade, true, blend);
        D4Surface s = l.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.metal = saturate(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                                    (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness))) *
                           1.20000005);
        s.ao = l.mask.y;
        s.emission = l.threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = 1.0;
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// `_distanceRender`'s glow: the hatred glow mask, by EnvEmissiveMultiplier and
/// a night-to-day strength (gStatic[54].x [inferred]: how far it is day).
float d4DayNightGlow(D4Interpolants i)
{
    return lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), gStatic[54].x) * mat(EnvEmissiveMultiplier) *
           d4HatredGlowMask(i);
}

/// Layered2HatredEmissive's ramp, picked by the day-night glow.
public struct Layered2DayNightEmissive : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return true; }
    public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i)
    {
        float g = saturate(d4DayNightGlow(i));
        float2 rampUv = float2(g, 0.0);
        float3 ramp = tex89.SampleGrad(rampSampler, rampUv, d4DdxCoarse(rampUv) * d4GradientScale().x,
                                       d4DdyCoarse(rampUv) * d4GradientScale().y).rgb;
        return lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * g);
    }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    [ForceInline] public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i) { return 0.0; }
};

/// gStatic[46], [47] and [13] [inferred]: the pixel taken to the screen frame
/// the player's position (gStatic[13].xy) is given in.
float2 d4ScreenFromPlayer(float2 pixel) { return (gStatic[47].xy * pixel - gStatic[46].yw) / gStatic[46].xz - gStatic[13].xy; }

/// `_distanceRender`'s visibility: the distance from the player (DistanceType
/// 1: on screen; else in the world, its height left out where asked) between
/// FadeDistanceMin and Max, inverted where asked and raised; all of it where
/// there is no player.
float d4DistanceRender(D4Interpolants i)
{
    float3 player = d4PlayerPosition();
    float3 world = d4WorldPosition(i);
    float dx = world.x - player.x, dy = world.y - player.y;
    float dz = (d4InverseView()[2].w - player.z) + d4ViewToWorld(i.viewPosition()).z;
    float flat = dx * dx + dy * dy;
    float range = mat(FadeDistanceMax) - mat(FadeDistanceMin);
    float2 screen = d4ScreenFromPlayer(i.position().xy);
    float fade = saturate(((mat(IgnoreZForDistanceRender) > 0.5 ? sqrt(flat) : sqrt(flat + dz * dz)) -
                           mat(FadeDistanceMin)) / range);
    if (mat(DistanceType) != 0.0 && mat(DistanceType) == 1.0)
        fade = saturate((sqrt(screen.x * screen.x + screen.y * screen.y) - mat(FadeDistanceMin)) / range);
    float shown = pow(mat(InvertDistanceFade) > 0.5 ? fade : 1.0 - fade, mat(FadeDistancePower));
    float noPlayer = sqrt(player.x * player.x + player.y * player.y + player.z * player.z) > 0.0 ? 0.0 : 1.0;
    return lerp(shown, 1.0, noPlayer);
}

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble_distanceRender_distortion`:
/// the hatred emissive blend, its glow by the day-night strength, dithered out
/// by the distance from the player (tested as alpha) rather than by COLOR0.
public struct EnvLayered2DistanceRender : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2Ex<Layered2HatredProgram, Layered2DayNightEmissive>(i);
        float threshold = d4DitherThreshold(i.position().xy);
        s.emission = d4DitheredGlow(d4DayNightGlow(i), threshold);
        s.coverage = 1.0;
        s.alpha = d4DistanceRender(i) >= threshold ? 1.0 : 0.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_skittering`:
/// EnvLayered2Skittering on the hatred program's sets (one register further
/// on), the crawlers masked by its dye mask.
public struct EnvLayered2HatredSkittering : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2HatredProgram>(i);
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
        float m = (mask * bug.w) * d4Sample(worldDyeMask, Layered2HatredProgram.dyeMaskUv(i)).x;
        s.albedo = (m * (bug.rgb - s.albedo)) * on + s.albedo;
        s.emission = ((glow * mat(EmissiveSkittering)) * mask) * on + s.emission;
        return s;
    }
};

/// `*_layered_2_directional_blend_shadow`'s sets: the mask in TEXCOORD8.xy
/// (TEXCOORD7.xyz is the object-space position), the layers and dye mask after
/// it; the template's dither emission.
public struct Layered2ShadowProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord8().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord9().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// The shadow's darkening: a map (tex97) wrapped about the bounds' vertical
/// axis and scrolled down, twice (around Y and around Z), the Y-wrapped one
/// pushed along the view in tangent space by a height (tex99); a rim (tex89,
/// both halves) picks between them. The value goes through a contrast curve,
/// and grazing angles darken less.
float d4LayeredShade(D4Interpolants i)
{
    float3 b = (i.texcoord7().xyz - d4BoundsMin().xyz) / (d4BoundsMax().xyz - d4BoundsMin().xyz);
    float cx = b.x * 2.0 - 1.0, cy = b.y * 2.0 - 1.0, cz = b.z * 2.0 - 1.0;
    float u1 = atan2(cy, cx) * 0.159154937 + 0.5;
    float u2 = atan2(cz, cx) * 0.159154937 + 0.5;
    float t = d4Time();
    float v1 = 1.0 - b.z;
    float rim = saturate(d4Sample(tex89, float2(u1, v1)).x + d4Sample(tex89, float2(u1 + 0.5, v1)).x);
    float h = (d4Sample(tex99, float2(u1 - t * 0.0399999991, v1)).x - 0.5) * 0.5;

    float3 v = -i.viewPosition();
    float4 tangent = i.viewTangent();
    float3 n = i.viewNormal();
    float3 c = cross(n, tangent.xyz);
    float3 bitangent = c * tangent.w;
    float3 tv = float3(mad(tangent.z, v.z, mad(tangent.y, v.y, tangent.x * v.x)),
                       mad(bitangent.z, v.z, mad(bitangent.y, v.y, (tangent.w * v.x) * c.x)),
                       mad(n.z, v.z, mad(n.y, v.y, n.x * v.x)));
    float r = rsqrt(dot(tv, tv));
    float2 pushed = float2(u1 + (h * tv.x) * r, ((v1 - t * 0.0500000007) - (h * tv.y) * r));
    float value = d4Sample(tex97, pushed).x * rim +
                  d4Sample(tex97, float2(u2, (1.0 - b.y) - t * 0.0500000007)).x * (1.0 - rim);

    float twice = value * 2.0;
    float curve = value >= 0.5
                      ? ((twice - 1.0) / (value * asfloat(0x3F924924u) + asfloat(0xBE124920u))) * 0.5 + 0.5
                      : (twice / (asfloat(0x40155555u) - value * asfloat(0x402AAAAAu))) * 0.5;
    // The view direction normalized twice, as the game's graph does.
    float d = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    return (1.0 - pow(1.0 - abs(d), 1.5)) * (1.0 - curve);
}

/// `scene_def_gbuff_layered_2_directional_blend_shadow`: the two-layer blend,
/// darkened by d4LayeredShade; the mask's y as AO; its alpha is 1 for the test.
public struct EnvLayered2Shadow : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2ShadowProgram>(i);
        s.albedo = d4LayeredShade(i) * s.albedo;
        s.ao = d4Sample(tex108, i.texcoord8().xy).y;
        s.alpha = 1.0;
        return s;
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_shadow`: the scene's shadow
/// with a reveal: a front rings out from a target (the object's pivot,
/// TEXCOORD12.xyz, or a set position) over the appearance's age less COLOR0.x,
/// broken up by a world-projected map (tex97). What it reveals glows and is
/// kept (dithered by COLOR1.x); the rest is cut. Its occlusion is the template's.
public struct EnvLayered2PropShadow : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2ShadowProgram>(i);
        s.albedo = d4LayeredShade(i) * s.albedo;

        bool pivot = mat(EnvGradientUseObjectPivot) > 0.5;
        float3 target = float3(pivot ? i.texcoord12().x : mat(EnvGradientTargetPositionX),
                               pivot ? i.texcoord12().y : mat(EnvGradientTargetPositionY),
                               pivot ? i.texcoord12().z : mat(EnvGradientTargetPositionZ));
        float3 world = d4WorldPosition(i);
        float3 d = world - target;
        float ring = frac(sqrt(d.x * d.x + d.y * d.y + d.z * d.z) / max(mat(EnvGradientMaxDistance), 0.100000001));
        float front = clamp(abs(mat(EnvGradientTransitionSpeed) * ((d4AppearanceAge() - i.color0().x) + mat(EnvGradientSpeedBias))),
                            0.0, 1.0);
        float lo = max(ring - mat(EnvGradientTransitionWidth), 0.0);
        float k = saturate((front - lo) / (ring - lo));
        float edge = k * k * (3.0 - k * 2.0);
        float broken = d4Sample(tex97, float2(mat(WorldSpaceTextureScale) * world.x, mat(WorldSpaceTextureScale) * world.y)).x;
        float revealed = lerp(broken, 1.0, edge) * edge;
        bool invert = mat(EnvGradientInvertMask) > 0.5;
        float threshold = d4DitherThreshold(i.position().xy);
        s.emission = max(s.emission, pow(invert ? 1.0 - revealed : revealed, mat(EnvGradientEmisPower)) * mat(EnvGradientEmisStrength));
        s.coverage = (invert ? revealed : 1.0 - revealed) * (i.color1().x >= threshold ? 1.0 : 0.0);
        s.alpha = 1.0;
        return s;
    }
};
