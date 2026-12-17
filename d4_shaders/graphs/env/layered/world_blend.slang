// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Further variants of the layered environment shaders, each the nearest
// built graph with what its program adds or drops.

#include "prelude.slangh"
__include "graphs/env/layered/one_dir";
__include "graphs/env/layered/two_dir";
__include "graphs/env/layered/variants";

namespace diablo4::env
{
/// The world-position line's fade: 1 outside a band of world height.
float worldLineFade(Interpolants i)
{
    float height = (scene::inverseView()[2].w - draw::objectPosition().z) + viewToWorld(i.viewPosition()).z;
    float low = saturate(((mat(EnvWorldPositionLineLowWidth) + height) - mat(EnvWorldPositionLineLowHeight)) /
                         (mat(EnvWorldPositionLineLowWidth) * 2.0));
    float high = saturate(((mat(EnvWorldPositionLineWidth) + height) - mat(EnvWorldPositionLineHeight)) /
                          (mat(EnvWorldPositionLineWidth) * 2.0));
    return saturate(mat(EnvWorldPositionInfluence) *
                    (1.0 - saturate((1.0 - smoothCurve(low)) + smoothCurve(high))));
}

/// What the two-layer ice graph reads twice: the mask, the base normal, how far
/// the base faces layer 2's direction, and the layers' UVs.
struct Ice2
{
    float4 mask;
    float3 baseNormal;
    float facing;
    float2 uv1;
    float2 uv2;
};

Ice2 ice2(Interpolants i)
{
    Ice2 ice;
    float2 uv = Layered1Layout.plain(i).mask;
    ice.mask = sampleMap(env::layeredMaskMap, uv);
    ice.baseNormal = unpackNormal(sampleMap(normal, paintstrokeUv(uv, ice.mask.x)).xy);
    ice.facing = saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, viewToWorld(tangentToView(ice.baseNormal, i)))) +
         mat(LayeredDirectionalBias2)) * 2.0))));
    float2 sel = layerUv(mat(LayeredTileableUvSwitch), uv, Layered1Layout.plain(i).second);
    ice.uv1 = sel * float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
    ice.uv2 = mat(LayeredTiling2) * float2(mat(Layer2UScale), mat(Layer2VScale)) * sel;
    return ice;
}

/// The skittering's mip biases (the element map's, the atlas's) and its size map's ring step.
static const float kSkitterElementMipBias = 4.0, kSkitterAtlasMipBias = 3.0, kSkitterSizeStep = 0.125;

/// The light through, packed as SpeedTree's, its y at least 1/255.
float4 packIceLight(float3 light)
{
    return gbuffer::translucencyLanesLit(light);
}

/// UseDissolveEdge's band, the dissolve about to take it: its colour (flat, or
/// read along the gradient) laid on the albedo, and its glow added.
[ForceInline]
void dissolveEdge(inout Surface s, Dissolve dissolve)
{
    float edge = saturate(mat(DissolveEdgeHarshness) * (dissolve.progress - dissolve.value));
    float3 edgeColor = dissolveEdgeColor(edge);
    bool edgeOn = matOn(UseDissolveEdge);
    s.albedo = edgeOn ? lerp(edgeColor, s.albedo, edge) : s.albedo;
    s.emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + s.emission : s.emission;
}
} // namespace diablo4::env

/// `scene_def_gbuff_layered_2_worldPositionBlend`: the bounding-box variant's
/// blend with plain tiling (layer 1's sets TEXCOORD8, layer 2's TEXCOORD9), the
/// mask on TEXCOORD7, no HSV and no emission.
public struct EnvLayered2WorldBlend : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Layered2Layout sets = Layered2Layout.worldBlend(i);
        float2 uv1 = sets.layer1(mat(LayeredTileableUvSwitch)) * float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
        float2 uv2 = sets.layer2(mat(LayeredTileableUvSwitchLayer2)) * float2(mat(Layer2UScale), mat(Layer2VScale)) * mat(LayeredTiling2);
        float blend;
        Surface s = env::layered2Faded(i, sets.mask, uv1, uv2, env::worldLineFade(i), false, blend, false).s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        return s;
    }
};

/// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend`:
/// the one-layer blend glowing by an emissive mask (TEXCOORD11.xy), alpha 1
/// against the pass's reference.
public struct EnvLayered1VatRigid : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Layered1 layered = env::layered1Of(i, Layered1Layout.plain(i));
        Surface s = layered.s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = ditheredGlow(sampleMap(emissiveMaskMap, Layered1Layout.vatGlowMask(i)).x * mat(EmissiveMultiplier), layered.threshold);
        s.alpha = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_edgeTranslucency`: the
/// one-layer ice over two layers. Layer 2 lies where the base turns from its
/// direction (1 - facing), its roughness moved by the fresnel; the layer-2 masks
/// scale the metal, the glow and the light by the facing; the light through is
/// dimmed where the facing is above layer 2's height. No directional colour,
/// no edge metal.
public struct EnvLayered2EdgeTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Ice2 ice = env::ice2(i);
        float4 mask = ice.mask;
        float fresnel = EnvLayered1EdgeTranslucency.fresnel(i);
        float toLayer2 = 1.0 - ice.facing;
        float4 albedo1 = sampleMap(env::layer1AlbedoMap, ice.uv1), albedo2 = sampleMap(env::layer2AlbedoMap, ice.uv2);
        float3 layer1N = unpackNormal(sampleMap(env::layer1NormalMap, ice.uv1).xy);
        float3 layer2N = unpackNormal(sampleMap(env::layer2NormalMap, ice.uv2).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 mixedXy = (layer1N.xy + ice.baseNormal.xy) + (layer2N.xy - layer1N.xy) * toLayer2 - strength * ice.baseNormal.xy;
        float mixedZ = ((layer1N.z - ice.baseNormal.z) + (layer2N.z - layer1N.z) * toLayer2) * strength + ice.baseNormal.z;

        float edge = smoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                               (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                      mat(LayeredCavityColorOpacity));
        float3 color = lerp(albedo1.rgb, albedo2.rgb, toLayer2);
        color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        color = lerp(color, mat(EnvFresnelColor).xyz, mat(EnvFresnelColorBoost) * fresnel);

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
        float rough2 = saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), fresnel)) *
                       sampleMap(env::layer2RoughnessMap, ice.uv2).x;
        float layerRough = mat(LayeredRoughnessMultiplier) * lerp(sampleMap(env::layer1RoughnessMap, ice.uv1).x, rough2, toLayer2);
        float rough = lerp(layerRough, saturate(edgeRough + layerRough), edgeRough);

        float threshold = ditherThreshold(i.position().xy);
        float metal = (mat(EnvMetalnessMaskLayer2) * (ice.facing - 1.0) + 1.0) *
                      (matOn(EnvUseMetalnessTexture) ? sampleMap(metal, ice.uv1).x : mat(Metalness));
        float glow = lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), fresnel) *
                     (mat(EnvEmissiveMaskLayer2) * (ice.facing - 1.0) + 1.0) *
                     (1.0 - mat(EnvEmissiveMask1BInfluence) * mask.z) *
                     inverseExposure();

        Surface s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * saturate(color)));
        s.roughness = roughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(saturate(metal));
        s.ao = mask.y;
        s.normal = normalize(float3(mixedXy, mixedZ));
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Ice2 ice = env::ice2(i);
        float fresnel = EnvLayered1EdgeTranslucency.fresnel(i);
        float height2 = mat(LayeredDirectionalHeightIntensity2) * sampleMap(env::layer2AlbedoMap, ice.uv2).w;
        float blend = env::layer2Blend(saturate(ice.facing), height2);
        float3 light = saturate(lerp(mat(EnvIceTranslucencyColorInner).xyz, mat(EnvIceTranslucencyColorOutter).xyz, fresnel) +
                                mat(EnvIceTranslucencyBase)) *
                       (mat(TranslucencyScale) * (mat(EnvTranslucencyMaskLayer2) * (ice.facing - 1.0) + 1.0) *
                        (1.0 - mat(EnvTranslucencyMask1BInfluence) * ice.mask.z));
        return env::packIceLight(light - blend * light);
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_alphatest_vertAnim`: the
/// `_alphatest` program's sets one register further on.
public struct Layered2AlphaTestVertAnimProgram : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.alphaTestVertAnim(i); }
    [ForceInline] public override static bool emission() { return false; }
};

/// Layered2AlphaTested, its map where the program puts it (TEXCOORD9.zw).
public typealias Layered2AlphaTestedAt9 = Layered2AlphaTested;

public struct EnvLayered2AlphaTestVertAnim : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::layered2Ex<Layered2AlphaTestVertAnimProgram, Layered2AlphaTestedAt9>(i);
    }

    public static float4 translucency(Surface s, Interpolants i) { return env::translucencyMapW(Layered2AlphaTestVertAnimProgram.uvs(i).translucency); }
};

/// `prop_def_gbuff_layered_2_directional_blend_dissolve`: the mask in
/// TEXCOORD9.xy, the layers' sets after it, the dissolve's map in TEXCOORD10.zw.
public struct Layered2DissolveProgram : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.dissolve(i); }
};

/// The props' two-layer blend under the props' dissolve (graphs/env/prop/dissolve):
/// the edge's colour and glow where UseDissolveEdge says, the occlusion capped by
/// AOBrightness, the alpha the dissolve's keep by the vertex fade.
public struct EnvLayered2PropDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2DissolveProgram>(i);
        env::Dissolve dissolve = env::dissolve(i, Layered2Layout.dissolveUv(i));
        env::dissolveEdge(s, dissolve);
        s.ao = min(s.ao, mat(AOBrightness));
        s.alpha = ditherVisible(i, ditherThreshold(i.position().xy)) * (dissolve.value < dissolve.progress ? 1.0 : 0.0);
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertanim_breathing`:
/// Layered2Plain's sets with the template's dither emission.
public struct Layered2BreathingProgram : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.plain(i); }
};

/// The two-layer blend; its occlusion is the mask's y as it is.
public struct EnvLayered2Breathing : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2BreathingProgram>(i);
        s.ao = sampleMap(env::layeredMaskMap, Layered2BreathingProgram.uvs(i).mask).y;
        return s;
    }
};

/// `scene_def_gbuff_layered_directional_blend_alphattest_vertAnim`: the
/// one-layer alpha test with the alpha's map (tex19) on TEXCOORD7.xy, laid
/// before the scale; the template's dither emission.
public struct EnvLayered1AlphaTestVertAnim : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv1 = Layered1Layout.plain(i).layerUv();
        env::Layered1 layered = env::layered1Base(i, Layered1Layout.plain(i).mask, env::layer1At(uv1));
        Surface s = layered.s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = layered.threshold <= 0.0 ? kGlowFloor : 0.0;
        s.alpha = saturate(mat(AlphaScalar) * lerp(sampleMap(env::layer1AlbedoMap, uv1).w, sampleMap(env::alphaTestMap, Layered1Layout.plain(i).mask).x,
                                                   mat(AlphaTextureInfluence)));
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return env::translucencyMapW(Layered1Layout.plain(i).mask); }
};

/// `scene_def_gbuff_layered_directional_blend_vertanim_worms`: the layer on
/// TEXCOORD9.xy, scaled then tiled; the template's dither emission, alpha 1
/// against the pass's reference.
public struct EnvLayered1Worms : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv1 = env::layerTile(Layered1Layout.wormsLayer(i), float2(mat(Layer1UScale), mat(Layer1VScale)), mat(LayeredTiling1));
        env::Layered1 layered = env::layered1Base(i, Layered1Layout.plain(i).mask, env::layer1At(uv1));
        Surface s = layered.s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = layered.threshold <= 0.0 ? kGlowFloor : 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `_HSVcontrol`: the HSV shift replaces the dyed colour, untinted.
public struct Layered2HsvUntinted : IEnvLayered2Variant
{
    [ForceInline] public override static bool hsvMasked() { return false; }
    public override static float3 afterDye(float3 color, env::Layered2Tints tints, Interpolants i)
    {
        return hsvToRgb(hsvShift(rgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_HSVcontrol`.
public struct EnvLayered2HsvControl : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2Ex<Layered2Plain<false>, Layered2HsvUntinted>(i); }
};

/// `scene_def_gbuff_layered_2_directional_blend_translucency`: the plain blend;
/// its translucency map, tinted, screened over the colour as it is before its
/// brightness by EnvTranslucencyScreenInfluence, packed as env::translucencyMapW.
public struct EnvLayered2ScreenTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2Plain<false>>(i); }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float3 color;
        env::layered2Tinted<Layered2Plain<false>, Layered2Standard>(i, color);
        bool on = matOn(EnvStaticUseTranslucencyMap);
        float4 packed = float4(0.0, float(on) * gbuffer::kShadingIdStep, 0.0, 0.0);
        if (on)
        {
            float3 light = mat(TranslucencyTint).xyz * sampleMap(env::translucencyMap, Layered2Layout.plain(i).mask).rgb;
            packed.xzw = gbuffer::translucencyLanes(mat(EnvTranslucencyScreenInfluence) * ((1.0 - light) - (1.0 - light) * (1.0 - color)) +
                                             light).xzw;
        }
        return packed;
    }
};

/// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_layered_directional_blend_dissolve`:
/// EnvLayered1VatRigid with its sets at TEXCOORD9 and 10 (the dissolve's position
/// and sphere take 7 and 8), under the props' dissolve: its map at
/// TEXCOORD13.xy, the glow's at .zw.
public struct EnvLayered1VatRigidDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Layered1 layered = env::layered1Of(i, Layered1Layout.at9(i));
        Surface s = layered.s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = ditheredGlow(sampleMap(emissiveMaskMap, Layered1Layout.vatDissolveGlowMask(i)).x * mat(EmissiveMultiplier), layered.threshold);
        env::Dissolve dissolve = env::dissolve(i, Layered2Layout.vatDissolveUv(i));
        env::dissolveEdge(s, dissolve);
        s.alpha = dissolve.value < dissolve.progress ? 1.0 : 0.0;
        return s;
    }
};

// ---- skittering ------------------------------------------------------------------

/// `scene_def_gbuff_layered_2_directional_blend_skittering` and its hatred
/// twin: program @p P's blend, and creatures crawling over it. Its mask's set,
/// scaled, falls into rings; each cell turns by its ring (and with time) and is
/// pushed by a scrolling distortion; the element map there picks a frame along
/// the atlas, which a looping run shows for SkitteringAmount of its length. The
/// atlas's colour, masked by the element and the dye mask, replaces the
/// albedo, and its glow map adds emission.
public struct EnvLayered2SkitteringOf<P : IEnvLayered2Program> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<P>(i);
        float now = scene::time();
        float2 uv = mat(SkitteringScale) * P.uvs(i).mask;
        float ring = ceil(sqrt(uv.x * uv.x + uv.y * uv.y));
        float2 flowUv = mat(SkitteringDistortionScale) * P.uvs(i).mask + now * mat(SkitteringDistortionSpeed);
        float2 flow = ((sampleMap(env::skitterFlowMap, flowUv).xy - 0.5) * 2.0) * mat(SkitteringDistortionStrength);
        float angle = (ring * mat(SkitteringRotationScatter) + now * mat(SkitteringRotationSpeed)) * kDegreesToRadians;
        float sinA = sin(angle), cosA = cos(angle);
        float2 cell = (flow - 0.5) + float2(fmod(uv.x, 1.0), fmod(uv.y, 1.0));
        float2 at = float2(dot(cell, float2(cosA, -sinA)), dot(cell, float2(sinA, cosA))) + 0.5;
        float4 element = env::skitterElementMap.SampleBias(skitterSampler, at, scene::mipBias() - env::kSkitterElementMipBias);
        float mask = sampleMapWith(env::skitterMaskMap, skitterSampler, at).x;
        float2 sizeAt = float2(ring * env::kSkitterSizeStep, 0.0);
        float size = sampleMapWith(env::skitterSizeMap, d4Sampler1, sizeAt).x *
                         mat(SkitteringSizeVariation) + 1.0;
        float along = now * mat(SkitteringSpeed) + mat(SkitteringAlongPathTiling) * element.y;
        float2 atlasUv = float2(mat(SkitteringElementSize) * element.x, mat(SkitteringElementSize) * along) * size;
        float glow = env::skitterColorMap.SampleBias(skitterColorSampler, atlasUv, scene::mipBias() - env::kSkitterAtlasMipBias).x;
        float4 bug = worldDye.SampleBias(skitterColorSampler, atlasUv, scene::mipBias() - env::kSkitterAtlasMipBias);
        float on = max(float(sign(fmod(along, 1.0) - (1.0 - mat(SkitteringAmount)))), 0.0);
        float bugMask = (mask * bug.w) * sampleMap(worldDyeMask, P.uvs(i).dyeMask).x;
        s.albedo = (bugMask * (bug.rgb - s.albedo)) * on + s.albedo;
        s.emission = ((glow * mat(EmissiveSkittering)) * mask) * on + s.emission;
        return s;
    }
};
public typealias EnvLayered2Skittering = EnvLayered2SkitteringOf<Layered2BreathingProgram>;
