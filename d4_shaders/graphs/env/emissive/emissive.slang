// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scene's and props' pulsing glow (`*_emissive_pulsing`): an emissive map
// whose glow a wave and a scrolling noise drive, its colour read along a
// gradient, laid over a detail normal.

#include "prelude.slangh"

/// The mult mask's sets: the object position on TEXCOORD7, the maps and the burn on 8,
/// the second mask and the emissive map on 9.
public struct MultMaskUvs
{
    public float3 objectPos;
    public float2 maps, burn, mask, emissive;

    public __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        split(i.texcoord8(), maps, burn);
        split(i.texcoord9(), mask, emissive);
    }
};

/// The emissive programs' flicker phase, past the props' sets.
public struct EmissiveLayout
{
    [ForceInline] public static float flickerPhase(Interpolants i) { return i.texcoord10().x; }
};

/// The pulsing programs' sets: the noise on TEXCOORD7, each instance's speed on 8.w,
/// the maps on 9, the detail normal on 10.
public struct PulsingUvs
{
    public float3 objectPos;
    public float2 noise, maps, detail;
    public float speed;

    public __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        noise = i.texcoord7().xy;
        speed = i.texcoord8().w;
        maps = i.texcoord9().xy;
        detail = i.texcoord10().xy;
    }
};

/// The noise glows' sets: the noise on TEXCOORD7, the maps on 8; the radial
/// dissolve's detail normal on 10.zw and its pivot on 13.
public struct NoiseGlowUvs
{
    public float2 noise, maps, detail;

    public __init(Interpolants i)
    {
        noise = i.texcoord7().xy;
        maps = i.texcoord8().xy;
        detail = i.texcoord10().zw;
    }

    [ForceInline] public static float3 pivot(Interpolants i) { return i.texcoord13().xyz; }
};

namespace diablo4::env
{
/// The basic emissive surface: the world-dyed albedo with an emissive map
/// (that may flicker), its colour read along the gradient. RT2.y carries the
/// specular reflectance in its low bits; the normal stays in tangent space.
Surface basicEmissive<G : IEmissiveGlow>(Interpolants i)
{
    Uvs uv = PropLayoutAt7.uvs(i);
    float4 base = sampleMap(albedo, uv.albedo);
    float glow = G.glow(sharpenedMask(sampleMap(emissiveMaskMap, uv.emissive).x), i) * dayNightEmissive();

    float3 color = dyedAlbedo(base.rgb, uv.dyeMask, i);
    float3 ramp = sampleMapWith(rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
    color = saturate(color * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    glow = ditheredGlow(glow, threshold);
    float2 mapsUv = uv.standard();
    float visible = ditherVisible(i, threshold);
    float alpha = saturate(mat(AlphaScalar) * base.a);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, mapsUv).x, mat(EnvRoughnessLerp));
    s.metal = gbuffer::encodeMetalOver(boostedMetal(sampleMap(metal, mapsUv).x), mat(SpecularReflectance));
    s.ao = sampleMap(ao, uv.occlusion(mapsUv)).x;
    s.normal = unpackNormal(sampleMap(normal, mapsUv).xy);
    s.emission = G.exposed(glow);
    s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
    s.alpha = alpha;
    return s;
}

/// The charred glow of `*_emissive_mult_mask`: an emissive map (scaled by the
/// vertex colour's w) where a pulsing distance from a local point, the
/// occlusion and the downward slope leave it. It darkens the albedo towards
/// EnvAlbedoDarkeningColor (squared where tex14 says), lays its colour along
/// the gradient, and glows dithered over the exposure. @p darkening is the
/// darkening's strength; the occlusion is the map's, the alpha the albedo's.
/// Its metal is 0: a program without the metalness map must not sample it, or
/// WGSL keeps the dead sample on another map's binding.
Surface multMaskBare(Interpolants i, out float darkening)
{
    MultMaskUvs uv = MultMaskUvs(i);
    float edge = charredEdge(uv.objectPos, kCharPulseRate);
    float occlusion = sampleMap(ao, uv.maps).x;
    float mask1bRaw = sampleMap(emissiveMask2Map, uv.mask).x;
    float mask1b = (1.0 - mask1bRaw) * mat(EnvEmissiveMask1BInfluence) + mask1bRaw;
    float burn = saturate(mask1b * 2.0 * sampleMap(burnMap, uv.burn).x);
    float aoTerm = matOn(EnvStaticSimpleAO) ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
    float3 n = unpackNormal(sampleMap(normal, uv.maps).xy);
    float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
    float spread = charredSpread(edge, burn, aoTerm, occlusion, down);
    float emissive = sampleMap(emissiveMaskMap, uv.emissive).x * i.color0().w;
    float glow = pow(spread, mat(CharredPower)) * emissive;
    darkening = downDarkening(down) * emissive;

    float4 base = sampleMap(albedo, uv.maps);
    float3 dark = lerp(mat(EnvAlbedoDarkeningColor).xyz, base.rgb, darkening);
    float3 ramp = sampleMapWith(rampMap, gradientSampler, float2(glow, 0.0)).xyz;
    float3 color = lerp(base.rgb, dark * dark, sampleMap(darkSquaredMap, uv.maps).x);
    color = saturate(lerp(color, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    glow = saturate(glow);
    glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv.maps).x, mat(EnvRoughnessLerp));
    s.metal = 0.0;
    s.ao = occlusion;
    s.normal = n;
    s.emission = inverseExposure() * glow;
    s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
    s.alpha = base.a;
    return s;
}

/// The fresnel-noise glow (`*_basic_vertanim_noise`): a fresnel glow (the emissive
/// map's colour taken as its normal, inverted where FresnelInverse says) broken by a
/// scrolling noise, raised by a vertex colour channel, its colour read along the
/// gradient and its day/night strength over the exposure.
Surface fresnelNoise(Interpolants i)
{
    NoiseGlowUvs at = NoiseGlowUvs(i);
    float2 uv = at.maps;
    float fresnel = mapFresnel(uv, i);

    float rawNoise = scrollingNoise(at.noise);
    float noise = saturate(pow(rawNoise, mat(Power)));
    float channel = 0.0;
    if (mat(VertexColorChannel) == ColorChannel.Red)
        channel = i.color0().x;
    else if (mat(VertexColorChannel) == ColorChannel.Green)
        channel = i.color0().y;
    else if (mat(VertexColorChannel) == ColorChannel.Blue)
        channel = i.color0().z;
    float add = clamp(mat(EmissiveAddMultiplier) * (mat(Bias) + (1.0 - channel) * 0.5), 0.0,
                      mat(EmissiveAddMultiplier));
    float glow = (matOn(VertexColorEmissive) ? add : 0.0) +
                 sampleMap(emissiveMaskMap, uv).x * (mat(EmissiveMin) + noise * fresnel) * mat(EmissiveMultiplier);

    float3 ramp = sampleMapWith(rampMap, gradientSampler, float2(saturate(glow * mat(ColorGradientUScalar)), 0.0)).xyz;
    float3 color = lerp(sampleMap(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
    color = saturate(mat(EnvAlbedoBrightness) * color);

    float threshold = ditherThreshold(i.position().xy);
    float emission = dayNightEmissive() * glow;
    emission = emission > kGlowFloor ? emission : (emission * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(sampleMap(metal, uv).x);
    s.ao = sampleMap(ao, uv).x;
    s.normal = unpackNormal(sampleMap(normal, uv).xy);
    s.emission = unexposed(emission);
    s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
    s.alpha = 1.0;
    return s;
}

/// multMaskBare with the metalness map.
Surface multMask(Interpolants i, out float darkening)
{
    Surface s = multMaskBare(i, darkening);
    s.metal = boostedMetal(sampleMap(metal, MultMaskUvs(i).maps).x);
    return s;
}

} // namespace diablo4::env

/// `scene_def_gbuff_emissive_pulsing`: each instance pulses at its own speed (TEXCOORD8.w).
public struct EnvScenePulsing : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        PulsingUvs at = PulsingUvs(i);
        float2 uv = at.maps;
        float4 base = sampleMap(albedo, uv);
        float wave = env::pulseWave(at.speed);
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + env::pulseNoise(at.noise) * wave) *
                     env::sharpenedMask(sampleMap(emissiveMaskMap, uv).x);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, at.detail, threshold);
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.emission = env::pulseEmission(glow, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// `prop_def_gbuff_emissive_pulsing` and its alpha-tested variant: each actor
/// pulses at its own speed, and takes the props' hit flash.
public struct EnvPropPulsing : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        PulsingUvs at = PulsingUvs(i);
        float2 uv = at.maps;
        float4 base = sampleMap(albedo, uv);
        float wave = env::pulseWave(actor::frostScroll());
        float glow = env::sharpenedMask(sampleMap(emissiveMaskMap, uv).x) *
                     (mat(EmissiveMin) + env::pulseNoise(at.noise) * wave) * mat(EmissiveMultiplier);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, at.detail, threshold);
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.emission = env::pulseEmission(glow, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// How a basic emissive surface's glow follows its mask and the flicker, and
/// whether the exposure divides it.
public interface IEmissiveGlow
{
    static float glow(float mask, Interpolants i);
    static float exposed(float glow);
    /// The view normal the hit flash's rim reads.
    static float3 hitNormal(float3 normal, Interpolants i);
}

/// The flicker where EnvStaticUseFlicker says, on the mask's square; the
/// exposure where ENVEmissiveExposureCompensation says.
public struct GlowStatic : IEmissiveGlow
{
    static float glow(float mask, Interpolants i)
    {
        float flicker = matOn(EnvStaticUseFlicker) ? mask * mask * env::flicker(EmissiveLayout.flickerPhase(i)) : 0.0;
        return flicker + mat(EnvEmissiveMultiplier) * mask;
    }
    static float exposed(float glow) { return matOn(ENVEmissiveExposureCompensation) ? unexposed(glow) : glow; }
    static float3 hitNormal(float3 normal, Interpolants i) { return tangentToView(normal, i); }
}

/// `*_emissive_flicker`: the flicker always, no exposure; its hit flash takes
/// the normal through the tangent frame twice.
public struct GlowFlicker : IEmissiveGlow
{
    static float glow(float mask, Interpolants i)
    {
        return mask * (mat(EnvEmissiveMultiplier) + mask * env::flicker(EmissiveLayout.flickerPhase(i)));
    }
    static float exposed(float glow) { return glow; }
    static float3 hitNormal(float3 normal, Interpolants i) { return tangentToView(tangentToView(normal, i), i); }
}

/// `scene_def_gbuff_basic_emissive` and its alpha-tested variant.
public struct EnvSceneEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::basicEmissive<GlowStatic>(i);
        s.normal = tangentToView(s.normal, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_emissive` and `_emissive_flicker`: the same with the props' hit flash.
public struct EnvPropEmissive<G : IEmissiveGlow> : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::basicEmissive<G>(i);
        env::propHitFlashWith(s, G.hitNormal(s.normal, i), i);
        s.normal = tangentToView(s.normal, i);
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vtex_emissive`: the terrain's
/// virtual-texture blend (EnvLayered2Vtex) with layer 1 on the first UV sets,
/// no HSV shift, and a glow where the second direction faces, its colour read
/// along the gradient. Its exposure shares the page table's sampler.
/// The layered vtex glow's sets: the mask on TEXCOORD7, the layer's two on 8.
struct Layered2VtexEmissiveUvs
{
    float2 mask, layer, tileable;

    __init(Interpolants i)
    {
        mask = i.texcoord7().xy;
        split(i.texcoord8(), layer, tileable);
    }
};

public struct EnvLayered2VtexEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Layered2VtexEmissiveUvs at = Layered2VtexEmissiveUvs(i);
        float2 uv = at.mask;
        float4 mask = sampleMap(env::layeredMaskMap, uv);
        float3 baseNormal = unpackNormal(sampleMap(normal, env::paintstrokeUv(uv, mask.x)).xy);
        float2 uv1 = mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
                     env::layerUv(mat(LayeredTileableUvSwitch), at.layer, at.tileable);

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        bool vtexOn = appearance::virtualTexture().w > 0.0;
        float2 vtUv = saturate(mul(float2x4(appearance::virtualTextureU(), appearance::virtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * appearance::virtualTexture().xy;
        float2 gradScale = scene::gradientScale();
        float2 dx = gradScale.x * ddxCoarse(scaled), dy = gradScale.y * ddyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        env::VirtualTexel fine = env::virtualTexel(vtUv, trunc(lod)), coarse = env::virtualTexel(vtUv, trunc(lod) + 1.0);

        float height2 = mat(LayeredDirectionalHeightIntensity2);
        float facing2 = env::layer2Facing(viewToWorld(tangentToView(baseNormal, i)));
        float mask1B = env::directionalMask1B(mask.z);
        float blend = env::layer2Blend(facing2, height2) * mask1B;

        float3 vtexViewN = mul((float3x3)scene::view(), env::cacheNormal(lerp(fine.normal(), coarse.normal(), mipBlend)));
        float3 vtexTanN = viewToTangent(vtexViewN, i);
        float3 layer1N = unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 mixedXy = (layer1N.xy + baseNormal.xy) + blend * (vtexTanN.xy - layer1N.xy) - strength * baseNormal.xy;
        float mixedZ = ((layer1N.z - baseNormal.z) + blend * (vtexTanN.z - layer1N.z)) * strength + baseNormal.z;
        float3 viewNormal = tangentToView(vtexOn ? normalize(float3(mixedXy, mixedZ)) : baseNormal, i);

        // The second direction: a colour and the glow.
        float3 color1 = sampleMap(env::layer1AlbedoMap, uv1).rgb;
        float3 vtColor = lerp(env::cacheAlbedo(fine.albedo()), env::cacheAlbedo(coarse.albedo()), mipBlend);
        float3 color = vtexOn ? lerp(color1, vtColor, blend) : color1;
        float directional = env::directionalAmount(viewToWorld(viewNormal));
        bool directionalOn = matOn(EnvUseDirectionalColor);
        float glow = mat(EnvDirectionalEmissive) * (directionalOn ? directional : 0.0) *
                     (1.0 / exposureMap.Sample(pageSampler, float2(0.0, 0.0)).x);
        color = saturate(directionalOn ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        color = saturate(lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow)) *
                         mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float rough1 = sampleMap(env::layer1RoughnessMap, uv1).x;
        float rough = vtexOn ? lerp(rough1, lerp(fine.roughMetal().x, coarse.roughMetal().x, mipBlend), blend) : rough1;
        float metal1 = matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness);
        float metalValue = (vtexOn ? lerp(metal1, lerp(fine.roughMetal().y, coarse.roughMetal().y, mipBlend), blend) : metal1) +
                           (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0);
        float flags = vtexOn ? blend * ((fine.flagsAo().x - 0.5) + mipBlend * (coarse.flagsAo().x - fine.flagsAo().x)) + 0.5 : 0.5;
        float ao = vtexOn ? blend * ((fine.flagsAo().y - mask.y) + mipBlend * (coarse.flagsAo().y - fine.flagsAo().y)) + mask.y
                          : mask.y;

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(rough, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetalOver(boostedMetal(saturate(metalValue)), saturate(flags));
        s.ao = saturate(lerp(1.0, ao, mat(EnvAOFromMask1Influence)));
        s.normal = viewNormal;
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }
};

/// `scene_def_gbuff_emissive_mult_mask`: the occlusion, unless EnvStaticSimpleAO,
/// where the darkening is; the alpha scaled.
public struct EnvSceneMultMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float darkening;
        Surface s = env::multMask(i, darkening);
        s.ao = matOn(EnvStaticSimpleAO) ? s.ao : saturate(darkening * env::kDarkeningAoSlope + env::kDarkeningAoBase);
        s.alpha = mat(AlphaMultipler) * s.alpha;
        return s;
    }
};

/// `prop_def_gbuff_emissive_mult_mask` and its alpha test: with the hit flash.
public struct EnvPropMultMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float darkening;
        Surface s = env::multMask(i, darkening);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_vertanim_noise`: a fresnel glow (the emissive map's
/// colour taken as its normal, inverted where FresnelInverse says) broken by a
/// scrolling noise, raised by a vertex colour channel, its colour read along
/// the gradient and its day/night strength over the exposure; the hit flash over it.
public struct EnvPropFresnelNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::fresnelNoise(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `*_vertanim_noise_ws_radial_dissolve`: the fresnel-noise glow on a sharpened
/// emissive mask, and a ring running out from a world point (or the object's
/// pivot) as the appearance ages, broken by a world-space map: where it has
/// passed the surface goes (or stays, EnvGradientInvertMask) and its edge
/// glows. A detail normal map on TEXCOORD10.zw.
public struct EnvRadialDissolve : IGraph
{
    /// The ring's least distance.
    static const float kMinRingDistance = 0.1;

    public static Surface evaluate(Interpolants i)
    {
        NoiseGlowUvs at = NoiseGlowUvs(i);
        float2 uv = at.maps;
        float fresnel = env::mapFresnel(uv, i);
        float glow = env::sharpenedMask(sampleMap(emissiveMaskMap, uv).x) *
                     (mat(EmissiveMin) + env::pulseNoise(at.noise) * fresnel) * mat(EmissiveMultiplier);

        float3 world = worldPosition(i);
        float3 target = matOn(EnvGradientUseObjectPivot) ? NoiseGlowUvs.pivot(i)
            : float3(mat(EnvGradientTargetPositionX), mat(EnvGradientTargetPositionY), mat(EnvGradientTargetPositionZ));
        float3 toTarget = world - target;
        float ring = frac(sqrt((toTarget.x * toTarget.x + toTarget.y * toTarget.y) + toTarget.z * toTarget.z) /
                          max(mat(EnvGradientMaxDistance), kMinRingDistance));
        float front = clamp(abs(mat(EnvGradientTransitionSpeed) *
                                (appearance::age() - i.color0().x + mat(EnvGradientSpeedBias))), 0.0, 1.0);
        float lo = max(ring - mat(EnvGradientTransitionWidth), 0.0);
        float progress = saturate((front - lo) / (ring - lo));
        float edge = smoothCurve(progress);
        float worldMap = sampleMap(env::worldSpaceMap, world.xy * mat(WorldSpaceTextureScale)).x;
        float passed = ((1.0 - worldMap) * edge + worldMap) * edge;

        float3 color = lerp(sampleMap(albedo, uv).rgb, mat(Color).xyz, mat(ColorLerp) * fresnel);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float shown = matOn(EnvGradientInvertMask) ? 1.0 - passed : passed;
        float emission = max(dayNightEmissive() * glow,
                             pow(shown, mat(EnvGradientEmisPower)) * mat(EnvGradientEmisStrength));
        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color1().x >= threshold ? 1.0 : 0.0;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, uv).x;
        s.normal = env::detailNormal(unpackNormal(sampleMap(normal, uv).xy),
                                  unpackNormal(sampleMap(detailNormalMap1, at.detail).xy));
        s.emission = ditheredGlow(emission, threshold);
        s.coverage = 1.0;
        s.alpha = visible * (matOn(EnvGradientInvertMask) ? passed : 1.0 - passed);
        return s;
    }
};
