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
                    (1.0 - saturate((1.0 - d4SmoothCurve(low)) + d4SmoothCurve(high))));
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
        D4Layered1 layered = d4EnvLayered1Base(i, i.texcoord7().xy, d4TiledLayer1(i.texcoord7().xy, i.texcoord8().xy));
        D4Surface s = layered.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = d4DitheredGlow(d4Sample(tex86, i.texcoord11().xy).x * mat(EmissiveMultiplier), layered.threshold);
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
    D4Ice2 ice;
    float2 uv = i.texcoord7().xy;
    ice.mask = d4Sample(tex108, uv);
    ice.baseNormal = d4UnpackNormal(d4Sample(normal, d4PaintstrokeUv(uv, ice.mask.x)).xy);
    ice.facing = saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(ice.baseNormal, i)))) +
         mat(LayeredDirectionalBias2)) * 2.0))));
    float2 layerUv = d4LayerUv(mat(LayeredTileableUvSwitch), uv, i.texcoord8().xy);
    ice.uv1 = layerUv * float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
    ice.uv2 = mat(LayeredTiling2) * float2(mat(Layer2UScale), mat(Layer2VScale)) * layerUv;
    return ice;
}

/// The light through, packed as SpeedTree's, its y at least 1/255.
float4 d4PackIceLight(float3 light)
{
    return d4TranslucencyLanesLit(light);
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
        D4Ice2 ice = d4Ice2(i);
        float4 mask = ice.mask;
        float fresnel = EnvLayered1EdgeTranslucency.fresnel(i);
        float toLayer2 = 1.0 - ice.facing;
        float4 albedo1 = d4Sample(tex11, ice.uv1), albedo2 = d4Sample(tex13, ice.uv2);
        float3 layer1N = d4UnpackNormal(d4Sample(tex47, ice.uv1).xy);
        float3 layer2N = d4UnpackNormal(d4Sample(tex48, ice.uv2).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 mixedXy = (layer1N.xy + ice.baseNormal.xy) + (layer2N.xy - layer1N.xy) * toLayer2 - strength * ice.baseNormal.xy;
        float mixedZ = ((layer1N.z - ice.baseNormal.z) + (layer2N.z - layer1N.z) * toLayer2) * strength + ice.baseNormal.z;

        float edge = d4SmoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = d4SmoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                               (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                      mat(LayeredCavityColorOpacity));
        float3 color = lerp(albedo1.rgb, albedo2.rgb, toLayer2);
        color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        color = lerp(color, mat(EnvFresnelColor).xyz, mat(EnvFresnelColorBoost) * fresnel);

        float cavityCurve = saturate(mask.x * 2.0);
        float edgeRough = saturate(
            saturate(d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                             (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                    mat(LayeredEdgeRoughMultiplier)) +
                     d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                             (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                    mat(LayeredEdgeRoughMultiplier1))) +
            d4SmoothScaled(saturate(((2.0 - mask.y) - d4SmoothCurve(cavityCurve) -
                                     mat(LayeredCavityRoughMin)) /
                                    (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                           mat(LayeredCavityRoughMultiplier)));
        float rough2 = saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), fresnel)) *
                       d4Sample(tex113, ice.uv2).x;
        float layerRough = mat(LayeredRoughnessMultiplier) * lerp(d4Sample(tex112, ice.uv1).x, rough2, toLayer2);
        float rough = lerp(layerRough, saturate(edgeRough + layerRough), edgeRough);

        float threshold = d4DitherThreshold(i.position().xy);
        float metal = (mat(EnvMetalnessMaskLayer2) * (ice.facing - 1.0) + 1.0) *
                      (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, ice.uv1).x : mat(Metalness));
        float glow = lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), fresnel) *
                     (mat(EnvEmissiveMaskLayer2) * (ice.facing - 1.0) + 1.0) *
                     (1.0 - mat(EnvEmissiveMask1BInfluence) * mask.z) *
                     (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);

        D4Surface s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * saturate(color)));
        s.roughness = d4RoughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = d4BoostedMetal(saturate(metal));
        s.ao = mask.y;
        s.normal = normalize(float3(mixedXy, mixedZ));
        s.emission = d4DitheredGlow(glow, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        D4Ice2 ice = d4Ice2(i);
        float fresnel = EnvLayered1EdgeTranslucency.fresnel(i);
        float height2 = mat(LayeredDirectionalHeightIntensity2) * d4Sample(tex13, ice.uv2).w;
        float blend = d4Layer2Blend(saturate(ice.facing), height2);
        float3 light = saturate(lerp(mat(EnvIceTranslucencyColorInner).xyz, mat(EnvIceTranslucencyColorOutter).xyz, fresnel) +
                                mat(EnvIceTranslucencyBase)) *
                       (mat(TranslucencyScale) * (mat(EnvTranslucencyMaskLayer2) * (ice.facing - 1.0) + 1.0) *
                        (1.0 - mat(EnvTranslucencyMask1BInfluence) * ice.mask.z));
        return d4PackIceLight(light - blend * light);
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_alphatest_vertAnim`: the
/// `_alphatest` program's sets one register further on.
public struct Layered2AlphaTestVertAnimProgram : IEnvLayered2Program
{
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().zw, i.texcoord11().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] public override static bool emission() { return false; }
};

/// Layered2AlphaTested with its map (tex19) in TEXCOORD9.zw.
public struct Layered2AlphaTestedAt9 : IEnvLayered2Variant
{
    public override static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i)
    {
        float blended = saturate(mat(AlphaScalar) * lerp(alpha1, alpha2, saturate(mat(EnvAlphaBias) + blend)));
        return lerp(blended, d4Sample(tex19, i.texcoord9().zw).x, mat(AlphaTextureInfluence));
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
    public override static float2 maskUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord11().zw, i.texcoord12().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord12().xy; }
};

/// UseDissolveEdge's band, the dissolve about to take it: its colour (flat, or
/// read along the gradient) laid on the albedo, and its glow added.
[ForceInline]
void d4DissolveEdge(inout D4Surface s, D4Dissolve dissolve)
{
    float edge = saturate(mat(DissolveEdgeHarshness) * (dissolve.progress - dissolve.value));
    float3 edgeColor = d4DissolveEdgeColor(edge);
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
        D4Dissolve dissolve = d4Dissolve(i, i.texcoord10().zw);
        d4DissolveEdge(s, dissolve);
        s.ao = min(s.ao, mat(AOBrightness));
        s.alpha = d4DitherVisible(i, d4DitherThreshold(i.position().xy)) * (dissolve.value < dissolve.progress ? 1.0 : 0.0);
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertanim_breathing`:
/// Layered2Plain's sets with the template's dither emission.
public struct Layered2BreathingProgram : IEnvLayered2Program
{
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().xy, i.texcoord8().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord9().zw; }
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
        D4Layered1 layered = d4EnvLayered1Base(i, i.texcoord7().xy, d4Layer1At(uv1));
        D4Surface s = layered.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = layered.threshold <= 0.0 ? kD4GlowFloor : 0.0;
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
        D4Layered1 layered = d4EnvLayered1Base(i, i.texcoord7().xy, d4Layer1At(uv1));
        D4Surface s = layered.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = layered.threshold <= 0.0 ? kD4GlowFloor : 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `_HSVcontrol`: the HSV shift replaces the dyed colour, untinted.
public struct Layered2HsvUntinted : IEnvLayered2Variant
{
    [ForceInline] public override static bool hsvMasked() { return false; }
    public override static float3 afterDye(float3 color, D4Layered2Tints tints, D4Interpolants i)
    {
        return d4HsvToRgb(d4HsvShift(d4RgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
    }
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
        float3 color;
        d4EnvLayered2Tinted<Layered2Plain<false>, Layered2Standard>(i, color);
        bool on = mat(EnvStaticUseTranslucencyMap) > 0.5;
        float4 packed = float4(0.0, float(on) * kD4ShadingIdStep, 0.0, 0.0);
        if (on)
        {
            float3 light = mat(TranslucencyTint).xyz * d4Sample(tex104, i.texcoord7().xy).rgb;
            packed.xzw = d4TranslucencyLanes(mat(EnvTranslucencyScreenInfluence) * ((1.0 - light) - (1.0 - light) * (1.0 - color)) +
                                             light).xzw;
        }
        return packed;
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
        D4Layered1 layered = d4EnvLayered1Base(i, i.texcoord9().xy, d4TiledLayer1(i.texcoord9().xy, i.texcoord10().xy));
        D4Surface s = layered.s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.emission = d4DitheredGlow(d4Sample(tex86, i.texcoord13().zw).x * mat(EmissiveMultiplier), layered.threshold);
        D4Dissolve dissolve = d4Dissolve(i, i.texcoord13().xy);
        d4DissolveEdge(s, dissolve);
        s.alpha = dissolve.value < dissolve.progress ? 1.0 : 0.0;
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
        float now = d4Time();
        float2 uv = mat(SkitteringScale) * i.texcoord7().xy;
        float ring = ceil(sqrt(uv.x * uv.x + uv.y * uv.y));
        float2 flowUv = mat(SkitteringDistortionScale) * i.texcoord7().xy + now * mat(SkitteringDistortionSpeed);
        float2 flow = ((d4Sample(tex106, flowUv).xy - 0.5) * 2.0) * mat(SkitteringDistortionStrength);
        float angle = (ring * mat(SkitteringRotationScatter) + now * mat(SkitteringRotationSpeed)) * 0.0174532942;
        float sinA = sin(angle), cosA = cos(angle);
        float2 cell = (flow - 0.5) + float2(fmod(uv.x, 1.0), fmod(uv.y, 1.0));
        float2 at = float2(dot(cell, float2(cosA, -sinA)), dot(cell, float2(sinA, cosA))) + 0.5;
        float4 element = tex105.SampleBias(skitterSampler, at, gStatic[107].w - 4.0);
        float mask = d4SampleWith(tex16, skitterSampler, at).x;
        float2 sizeAt = float2(ring * 0.125, 0.0);
        float size = d4SampleWith(tex99, d4Sampler1, sizeAt).x *
                         mat(SkitteringSizeVariation) + 1.0;
        float along = now * mat(SkitteringSpeed) + mat(SkitteringAlongPathTiling) * element.y;
        float2 atlasUv = float2(mat(SkitteringElementSize) * element.x, mat(SkitteringElementSize) * along) * size;
        float glow = tex202.SampleBias(skitterColorSampler, atlasUv, gStatic[107].w - 3.0).x;
        float4 bug = worldDye.SampleBias(skitterColorSampler, atlasUv, gStatic[107].w - 3.0);
        float on = max(float(sign(fmod(along, 1.0) - (1.0 - mat(SkitteringAmount)))), 0.0);
        float bugMask = (mask * bug.w) * d4Sample(worldDyeMask, i.texcoord9().zw).x;
        s.albedo = (bugMask * (bug.rgb - s.albedo)) * on + s.albedo;
        s.emission = ((glow * mat(EmissiveSkittering)) * mask) * on + s.emission;
        return s;
    }
};
