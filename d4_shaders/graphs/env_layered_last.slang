// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The last layered environment shaders (P32), each the nearest built graph
// with what its program adds or drops.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// A two-layer program whose graph may lay a detail normal on layer 2, or have
/// no world dye (then its maps are not the program's, and are never read).
public interface IEnvLayered2LastProgram : IEnvLayered2Program
{
    /// Layer 2's tangent normal, from its map's.
    static float3 layer2Normal(float3 layerNormal, Interpolants i);
    static bool worldDye();
}

namespace diablo4::env
{
/// The detail normal (tex49 at @p uv) laid on @p normal: whiteout, normalised.
public float3 detailNormal(float3 normal, float2 uv)
{
    float3 detail = unpackNormal(sampleMap(tex49, uv).xy);
    return normalize(float3(detail.xy * normal.z + detail.z * normal.xy, detail.z * normal.z));
}

/// layered2Tinted, with the program's layer-2 normal and world dye.
public Surface layered2Last<P : IEnvLayered2LastProgram, X : IEnvLayered2Variant>(Interpolants i,
                                                                                         out float3 tinted)
{
    float2 uv = P.maskUv(i);

    float4 mask = sampleMap(tex108, uv);
    float3 baseNormal = unpackNormal(sampleMap(normal, paintstrokeUv(uv, mask.x)).xy);

    float2 uv2 = P.tile(P.layer2Uv(i, mat(LayeredTileableUvSwitchLayer2)), float2(mat(Layer2UScale), mat(Layer2VScale)),
                        mat(LayeredTiling2), i);
    float2 uv1 = P.tile(P.layer1Uv(i, mat(LayeredTileableUvSwitch)), float2(mat(Layer1UScale), mat(Layer1VScale)),
                        mat(LayeredTiling1), i);
    float4 albedo2 = sampleMap(tex13, uv2);
    float4 albedo1 = sampleMap(tex11, uv1);

    float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = layer2Facing(viewToWorld(tangentToView(baseNormal, i)));
    float mask1B = directionalMask1B(mask.z);
    float blend = layer2Blend(facing2, height2) * mask1B;

    float3 layer1N = unpackNormal(sampleMap(tex47, uv1).xy);
    float3 layer2N = P.layer2Normal(unpackNormal(sampleMap(tex48, uv2).xy), i);
    float strength = mat(EnvNormalBlendOverwriteStrength);
    float2 mixedXy = (layer1N.xy + baseNormal.xy) + blend * (layer2N.xy - layer1N.xy) - strength * baseNormal.xy;
    float mixedZ = ((layer1N.z - baseNormal.z) + blend * (layer2N.z - layer1N.z)) * strength + baseNormal.z;
    float3 surfaceNormal = normalize(float3(mixedXy, mixedZ));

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
    color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);

    if (P.worldDye())
    {
        float3 world = worldPosition(i);
        float3 geometryNormal = viewToWorld(i.viewNormal());
        float size = mat(EnvWorldSceneDyeSize);
        bool top = abs(geometryNormal.z) > 0.400000006;
        float dyeV = top ? size * world.x : world.z * 0.100000001 * size;
        float dyeU =
            -(top ? size * world.y : (abs(geometryNormal.y) >= 0.699999988 ? size * world.x : size * world.y) * 0.800000012);
        float2 dyeMaskUv = lerp(P.dyeMaskUv(i), float2(dyeU, dyeV), mat(EnvWorldDyeUseMaskWorldUVs));
        float dyeBlend = facingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), geometryNormal,
                                      mat(EnvWorldDyeBlendBias), mat(EnvWorldDyeBlendPower)) *
                         mat(EnvWorldDyeBlendOpacity) * sampleMap(worldDyeMask, dyeMaskUv).x;
        if (mat(EnvWorldDyeActive) > 0.5)
            color = lerp(color, sampleMap(worldDye, float2(dyeU, dyeV)).rgb * color, dyeBlend);
    }
    Layered2Tints tints;
    tints.edge = edge;
    tints.cavity = cavity;
    tints.directional = directional;
    color = X.afterDye(color, tints, i);

    if (P.hsvShift())
    {
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        if (X.hsvMasked())
            color = lerp(color, shifted, lerp(1.0, sampleMap(albedo, P.hsvMaskUv(i)).w, mat(UseAlphaColorAsHSVMask)));
        else
            color = shifted;
    }
    tinted = color;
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
    float layerRough = mat(LayeredRoughnessMultiplier) * lerp(sampleMap(tex112, uv1).x, sampleMap(tex113, uv2).x, blend);
    float rough = X.roughness(lerp(layerRough, saturate(edgeRough + layerRough), edgeRough), i);

    float threshold = ditherThreshold(i.position().xy);
    float metal = (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                  (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                      (mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness));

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
    s.alpha = X.alpha(blend, albedo1.w, albedo2.w, i);
    return s;
}

/// The untinted HSV shift of @p color, its value scaled by the brightness
/// before the hue's channels (the props' order).
float3 hsvShiftBright(float3 color)
{
    float3 hsv = hsvShift(rgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue));
    float hue6 = hsv.x * 6.0;
    float3 rgb = saturate(float3(abs(hue6 - 3.0) - 1.0, 2.0 - abs(hue6 - 2.0), 2.0 - abs(hue6 - 4.0)));
    return saturate((mat(EnvAlbedoBrightness) * hsv.z) * ((rgb - 1.0) * hsv.y + 1.0));
}

/// `_distanceRender`'s glow: the hatred glow mask, by EnvEmissiveMultiplier and
/// a night-to-day strength (gStatic[54].x [inferred]: how far it is day).
float dayNightGlow(Interpolants i)
{
    return lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), gStatic[54].x) * mat(EnvEmissiveMultiplier) *
           hatredGlowMask(i);
}

/// gStatic[46], [47] and [13] [inferred]: the pixel taken to the screen frame
/// the player's position (gStatic[13].xy) is given in.
float2 screenFromPlayer(float2 pixel) { return (gStatic[47].xy * pixel - gStatic[46].yw) / gStatic[46].xz - gStatic[13].xy; }

/// `_distanceRender`'s visibility: the distance from the player (DistanceType
/// 1: on screen; else in the world, its height left out where asked) between
/// FadeDistanceMin and Max, inverted where asked and raised; all of it where
/// there is no player.
float distanceRender(Interpolants i)
{
    float3 player = vertex::playerPosition();
    float3 world = worldPosition(i);
    float dx = world.x - player.x, dy = world.y - player.y;
    float dz = (scene::inverseView()[2].w - player.z) + viewToWorld(i.viewPosition()).z;
    float flat = dx * dx + dy * dy;
    float range = mat(FadeDistanceMax) - mat(FadeDistanceMin);
    float2 screen = screenFromPlayer(i.position().xy);
    float fade = saturate(((mat(IgnoreZForDistanceRender) > 0.5 ? sqrt(flat) : sqrt(flat + dz * dz)) -
                           mat(FadeDistanceMin)) / range);
    if (mat(DistanceType) != FadeDistance.World && mat(DistanceType) == FadeDistance.Screen)
        fade = saturate((sqrt(screen.x * screen.x + screen.y * screen.y) - mat(FadeDistanceMin)) / range);
    float shown = pow(mat(InvertDistanceFade) > 0.5 ? fade : 1.0 - fade, mat(FadeDistancePower));
    float noPlayer = sqrt(player.x * player.x + player.y * player.y + player.z * player.z) > 0.0 ? 0.0 : 1.0;
    return lerp(shown, 1.0, noPlayer);
}

/// The shadow's darkening: a map (tex97) wrapped about the bounds' vertical
/// axis and scrolled down, twice (around Y and around Z), the Y-wrapped one
/// pushed along the view in tangent space by a height (tex99); a rim (tex89,
/// both halves) picks between them. The value goes through a contrast curve,
/// and grazing angles darken less.
float layeredShade(Interpolants i)
{
    float3 inBounds = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
    float centredX = inBounds.x * 2.0 - 1.0, centredY = inBounds.y * 2.0 - 1.0, centredZ = inBounds.z * 2.0 - 1.0;
    float uAroundZ = angleTurns(centredY, centredX);
    float uAroundY = angleTurns(centredZ, centredX);
    float now = scene::time();
    float vDown = 1.0 - inBounds.z;
    float rim = saturate(sampleMap(tex89, float2(uAroundZ, vDown)).x + sampleMap(tex89, float2(uAroundZ + 0.5, vDown)).x);
    float height = (sampleMap(tex99, float2(uAroundZ - now * 0.0399999991, vDown)).x - 0.5) * 0.5;

    float3 tanView = tangentView(-i.viewPosition(), i);
    float invLen = rsqrt(dot(tanView, tanView));
    float2 pushed = float2(uAroundZ + (height * tanView.x) * invLen,
                           ((vDown - now * 0.0500000007) - (height * tanView.y) * invLen));
    float value = sampleMap(tex97, pushed).x * rim +
                  sampleMap(tex97, float2(uAroundY, (1.0 - inBounds.y) - now * 0.0500000007)).x * (1.0 - rim);

    float twice = value * 2.0;
    float curve = value >= 0.5
                      ? ((twice - 1.0) / (value * asfloat(0x3F924924u) + asfloat(0xBE124920u))) * 0.5 + 0.5
                      : (twice / (asfloat(0x40155555u) - value * asfloat(0x402AAAAAu))) * 0.5;
    // The view direction normalized twice, as the game's graph does.
    float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    return (1.0 - pow(1.0 - abs(nDotV), 1.5)) * (1.0 - curve);
}
} // namespace diablo4::env

/// `scene_def_gbuff_layered_2_directional_blend_detailNormal`: the detail
/// normal (TEXCOORD8.xy) on layer 2, no world dye.
public struct Layered2DetailProgram : IEnvLayered2LastProgram
{
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord8().zw, i.texcoord9().xy); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord9().zw, i.texcoord10().xy); }
    public static float2 dyeMaskUv(Interpolants i) { return float2(0.0, 0.0); }
    public static float3 layer2Normal(float3 layerNormal, Interpolants i) { return env::detailNormal(layerNormal, i.texcoord8().xy); }
    [ForceInline] public static bool worldDye() { return false; }
};

/// `_detailNormal_alphatest`: layer 1's second set and layer 2's move on (TEXCOORD9.zw, 10.xy and 10.zw).
public struct Layered2DetailAlphaTestProgram : IEnvLayered2LastProgram
{
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord8().zw, i.texcoord9().zw); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord10().xy, i.texcoord10().zw); }
    public static float2 dyeMaskUv(Interpolants i) { return float2(0.0, 0.0); }
    public static float3 layer2Normal(float3 layerNormal, Interpolants i) { return env::detailNormal(layerNormal, i.texcoord8().xy); }
    [ForceInline] public static bool worldDye() { return false; }
};

/// Layered2AlphaTested with its map (tex19) in TEXCOORD9.xy.
public struct Layered2AlphaTestedAt9xy : IEnvLayered2Variant
{
    public override static float alpha(float blend, float alpha1, float alpha2, Interpolants i)
    {
        float blended = saturate(mat(AlphaScalar) * lerp(alpha1, alpha2, saturate(mat(EnvAlphaBias) + blend)));
        return lerp(blended, sampleMap(tex19, i.texcoord9().xy).x, mat(AlphaTextureInfluence));
    }
};

public struct EnvLayered2Detail : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 tinted;
        return env::layered2Last<Layered2DetailProgram, Layered2Standard>(i, tinted);
    }
};

public struct EnvLayered2DetailAlphaTest : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 tinted;
        return env::layered2Last<Layered2DetailAlphaTestProgram, Layered2AlphaTestedAt9xy>(i, tinted);
    }
};

/// `scene_def_gbuff_layered_directional_blend_low_quality`: the one-layer
/// blend whose edge and cavity tints are constant overrides (where
/// UseLowQualityCavityConstants says), with no emission.
public struct EnvLayered1LowQuality : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Layer1 layer = env::tiledLayer1(i.texcoord7().xy, i.texcoord8().xy);
        env::Layered1 layered = env::layered1Base(i, i.texcoord7().xy, layer);
        float3 color = layer.albedo;
        if (mat(UseLowQualityCavityConstants) > 0.5)
            color = lerp(lerp(color, mat(LayeredEdgeColor).xyz, mat(LowQualityEdgeOverride)), mat(LayeredCavityColor).xyz,
                         mat(LowQualityCavityOverride));
        float directional = env::directionalAmount(layered.worldNormal);
        color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                            : color);
        Surface s = layered.s;
        s.albedo = env::helltide(saturate(color * mat(EnvAlbedoBrightness)));
        return s;
    }
};

/// `scene_def_gbuff_layered_directional_blend_fuzzy_masking_nearMask`:
/// EnvLayered1FuzzyBox on the sets from TEXCOORD7, the near mask for the box's.
public struct EnvLayered1FuzzyNearMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layeredFuzzyAt(i, i.texcoord7().xy, i.texcoord8().xy);
        s.alpha = s.coverage * env::nearMask(i, ditherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};

/// `IGC_BLD1200_groundPetalFX_..._edgeTranslucency`: the ice blend whose
/// albedo withers to grey (0.2) as the cinematic's frame passes a petal's own
/// (tex87's x, at TEXCOORD8.xy, its y the withering's strength).
public struct EnvLayered1PetalEdgeTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvLayered1EdgeTranslucency.evaluate(i);
        float fresnel = EnvLayered1EdgeTranslucency.fresnel(i);
        env::Layered1 layered = env::layered1Base(i, i.texcoord7().xy, env::layer1At(env::layer1Uv(i.texcoord7().xy, i.texcoord8().xy)));
        float3 color = saturate(mat(EnvAlbedoBrightness) *
                                saturate(lerp(layered.tinted, mat(EnvFresnelColor).xyz, mat(EnvFresnelColorBoost) * fresnel)));
        float2 petal = sampleMap(tex87, i.texcoord8().xy).xy;
        float wither = (1.0 - petal.x / clamp(mat(IGCScalarFrame), 0.0, 1.0)) * petal.y;
        // 20 is spelled one ulp up, as the program has it.
        float colorKept = clamp(wither * 5.0 * (1.0 - clamp(1.0 - (wither - 0.2) * asfloat(0x41A00001u), 0.0, 1.0)), 0.0, 1.0);
        s.albedo = ((color - 0.2) + (saturate(lumaRec709(color)) - color) *
                    (mat(EnvDoHelltideMods) * scene::helltideDesaturation())) * colorKept +
                   0.2;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return EnvLayered1EdgeTranslucency.translucency(s, i); }
};

/// `prop_def_gbuff_layered_2_directional_blend_HSVcontrol`: the scene's
/// HSVcontrol graph under the props' hit flash, its occlusion uncapped.
public struct EnvLayered2PropHsvControl : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 dyed;
        Surface s = env::layered2Tinted<Layered2Plain<false>, Layered2Standard>(i, dyed);
        s.albedo = env::helltide(env::hsvShiftBright(dyed));
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_edgeTranslucency`: the scene's
/// two-layer ice (EnvLayered2EdgeTranslucency) with the props' hit flash; its
/// alpha is 1 for the test.
public struct EnvLayered2PropEdgeTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvLayered2EdgeTranslucency.evaluate(i);
        s.alpha = 1.0;
        env::propHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return EnvLayered2EdgeTranslucency.translucency(s, i); }
};

/// `prop_def_gsoft_layered_2_WorldZGradient`: the scene's world-height fade
/// (EnvLayered2WorldZGradient) on the props' sets (one register earlier), no
/// HSV shift or dither cut, the mask's y as AO, the template's dither emission
/// and the props' hit flash.
public struct EnvLayered2PropWorldZGradient : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv1 = env::layerUv(mat(LayeredTileableUvSwitch), i.texcoord9().xy, i.texcoord9().zw) * mat(LayeredTiling1);
        float2 uv2 = env::layerUv(mat(LayeredTileableUvSwitchLayer2), i.texcoord10().xy, i.texcoord10().zw) * mat(LayeredTiling2);
        float fade = saturate(clamp(mat(SecondLayerOffset) +
                                        pow(abs(i.texcoord12().y - i.texcoord11().z), mat(SecondLayerFadePower)),
                                    0.0, 1.0));
        float blend;
        env::Layered1 layered = env::layered2Faded(i, i.texcoord8().xy, uv1, uv2, fade, true, blend);
        Surface s = layered.s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.metal = saturate(saturate((1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                                    (mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness))) *
                           1.20000005);
        s.ao = layered.mask.y;
        s.emission = layered.threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = 1.0;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// Layered2HatredEmissive's ramp, picked by the day-night glow.
public struct Layered2DayNightEmissive : IEnvLayered2Variant
{
    public override static float3 afterDye(float3 color, env::Layered2Tints tints, Interpolants i)
    {
        float glow = saturate(env::dayNightGlow(i));
        float2 rampUv = float2(glow, 0.0);
        float3 ramp = sampleMapWith(tex89, rampSampler, rampUv).rgb;
        return lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * glow);
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_wobble_distanceRender_distortion`:
/// the hatred emissive blend, its glow by the day-night strength, dithered out
/// by the distance from the player (tested as alpha) rather than by COLOR0.
public struct EnvLayered2DistanceRender : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2Ex<Layered2HatredProgram, Layered2DayNightEmissive>(i);
        float threshold = ditherThreshold(i.position().xy);
        s.emission = ditheredGlow(env::dayNightGlow(i), threshold);
        s.coverage = 1.0;
        s.alpha = env::distanceRender(i) >= threshold ? 1.0 : 0.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_skittering`:
/// EnvLayered2Skittering on the hatred program's sets (one register further
/// on), the crawlers masked by its dye mask.
public struct EnvLayered2HatredSkittering : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2HatredProgram>(i);
        float now = scene::time();
        float2 uv = mat(SkitteringScale) * i.texcoord7().xy;
        float ring = ceil(sqrt(uv.x * uv.x + uv.y * uv.y));
        float2 flowUv = mat(SkitteringDistortionScale) * i.texcoord7().xy + now * mat(SkitteringDistortionSpeed);
        float2 flow = ((sampleMap(tex106, flowUv).xy - 0.5) * 2.0) * mat(SkitteringDistortionStrength);
        float angle = (ring * mat(SkitteringRotationScatter) + now * mat(SkitteringRotationSpeed)) * 0.0174532942;
        float sinA = sin(angle), cosA = cos(angle);
        float2 cell = (flow - 0.5) + float2(fmod(uv.x, 1.0), fmod(uv.y, 1.0));
        float2 at = float2(dot(cell, float2(cosA, -sinA)), dot(cell, float2(sinA, cosA))) + 0.5;
        float4 element = tex105.SampleBias(skitterSampler, at, gStatic[107].w - 4.0);
        float mask = sampleMapWith(tex16, skitterSampler, at).x;
        float2 sizeAt = float2(ring * 0.125, 0.0);
        float size = sampleMapWith(tex99, d4Sampler1, sizeAt).x *
                         mat(SkitteringSizeVariation) + 1.0;
        float along = now * mat(SkitteringSpeed) + mat(SkitteringAlongPathTiling) * element.y;
        float2 atlasUv = float2(mat(SkitteringElementSize) * element.x, mat(SkitteringElementSize) * along) * size;
        float glow = tex202.SampleBias(skitterColorSampler, atlasUv, gStatic[107].w - 3.0).x;
        float4 bug = worldDye.SampleBias(skitterColorSampler, atlasUv, gStatic[107].w - 3.0);
        float on = max(float(sign(fmod(along, 1.0) - (1.0 - mat(SkitteringAmount)))), 0.0);
        float bugMask = (mask * bug.w) * sampleMap(worldDyeMask, Layered2HatredProgram.dyeMaskUv(i)).x;
        s.albedo = (bugMask * (bug.rgb - s.albedo)) * on + s.albedo;
        s.emission = ((glow * mat(EmissiveSkittering)) * mask) * on + s.emission;
        return s;
    }
};

/// `*_layered_2_directional_blend_shadow`'s sets: the mask in TEXCOORD8.xy
/// (TEXCOORD7.xyz is the object-space position), the layers and dye mask after
/// it; the template's dither emission.
public struct Layered2ShadowProgram : IEnvLayered2Program
{
    public override static float2 maskUv(Interpolants i) { return i.texcoord8().xy; }
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord9().xy, i.texcoord9().zw); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord10().zw; }
};

/// `scene_def_gbuff_layered_2_directional_blend_shadow`: the two-layer blend,
/// darkened by env::layeredShade; the mask's y as AO; its alpha is 1 for the test.
public struct EnvLayered2Shadow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2ShadowProgram>(i);
        s.albedo = env::layeredShade(i) * s.albedo;
        s.ao = sampleMap(tex108, i.texcoord8().xy).y;
        s.alpha = 1.0;
        return s;
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_shadow`: the scene's shadow
/// with a reveal: a front rings out from a target (the object's pivot,
/// TEXCOORD12.xyz, or a set position) over the appearance's age less COLOR0.x,
/// broken up by a world-projected map (tex97). What it reveals glows and is
/// kept (dithered by COLOR1.x); the rest is cut. Its occlusion is the template's.
public struct EnvLayered2PropShadow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2ShadowProgram>(i);
        s.albedo = env::layeredShade(i) * s.albedo;

        bool pivot = mat(EnvGradientUseObjectPivot) > 0.5;
        float3 target = float3(pivot ? i.texcoord12().x : mat(EnvGradientTargetPositionX),
                               pivot ? i.texcoord12().y : mat(EnvGradientTargetPositionY),
                               pivot ? i.texcoord12().z : mat(EnvGradientTargetPositionZ));
        float3 world = worldPosition(i);
        float3 toTarget = world - target;
        float ring = frac(sqrt(toTarget.x * toTarget.x + toTarget.y * toTarget.y + toTarget.z * toTarget.z) /
                          max(mat(EnvGradientMaxDistance), 0.100000001));
        float front = clamp(abs(mat(EnvGradientTransitionSpeed) * ((appearance::age() - i.color0().x) + mat(EnvGradientSpeedBias))),
                            0.0, 1.0);
        float lo = max(ring - mat(EnvGradientTransitionWidth), 0.0);
        float progress = saturate((front - lo) / (ring - lo));
        float edge = smoothCurve(progress);
        float broken = sampleMap(tex97, float2(mat(WorldSpaceTextureScale) * world.x, mat(WorldSpaceTextureScale) * world.y)).x;
        float revealed = lerp(broken, 1.0, edge) * edge;
        bool invert = mat(EnvGradientInvertMask) > 0.5;
        float threshold = ditherThreshold(i.position().xy);
        s.emission = max(s.emission, pow(invert ? 1.0 - revealed : revealed, mat(EnvGradientEmisPower)) * mat(EnvGradientEmisStrength));
        s.coverage = (invert ? revealed : 1.0 - revealed) * (i.color1().x >= threshold ? 1.0 : 0.0);
        s.alpha = 1.0;
        return s;
    }
};
