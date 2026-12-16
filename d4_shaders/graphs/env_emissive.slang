// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scene's and props' pulsing glow (`*_emissive_pulsing`): an emissive map
// whose glow a wave and a scrolling noise drive, its colour read along a
// gradient, laid over a detail normal.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// The CBMatTex row of the pulse noise's (tex19) transform (the translator's, as read).
#ifndef D4_MATTEX_NOISE
#define D4_MATTEX_NOISE 0
#endif

namespace diablo4::env
{
/// The wave a glow pulses on, Min..Max: @p seed (each instance's or actor's
/// own) sets its speed.
float pulseWave(float seed)
{
    float rate = scene::time() * (seed * 1.5 + 0.5) * mat(SpeedEmissivePulsing);
    return (mat(Max) - mat(Min)) * 0.5 * (cos(rate) + 1.0) + mat(Min);
}

/// The pulse's noise: tex19 read twice, scrolling apart, multiplied and sharpened by Power.
float pulseNoise(float2 uv)
{
    float scroll = scene::time() * mat(Speed1);
    float2 uvFirst = uv - scroll * float2(0.899999976, 1.05299997);
    float2 uvSecond = scroll + uv * 1.10000002;
    float rawNoise = sampleMap(tex19, matTexTransform(D4_MATTEX_NOISE, uvFirst)).x * 2.0 *
                     sampleMap(tex19, matTexTransform(D4_MATTEX_NOISE, uvSecond)).x;
    return saturate(pow(rawNoise, mat(Power)));
}

/// The emissive map, sharpened around SharpenMiddleValue where UseSharpen says.
float sharpenedMask(float mask)
{
    float width = min(mat(SharpenMiddleValue), mat(SharpenWidth));
    float sharp = saturate(((width - mat(SharpenMiddleValue)) + mask) / (width * 2.0));
    return mat(UseSharpen) > 0.5 ? sharp : mask;
}

/// The normal map with a detail normal (tex212) laid over it.
float3 detailNormal(float3 normal, float3 detail)
{
    return normalize(float3(normal.xy * detail.z + normal.z * detail.xy, normal.z * detail.z));
}

/// The pulsing colour: the albedo towards `color` as the wave rises, then
/// towards the gradient's colour (tex89 along @p glow) as the glow does.
float3 pulseColor(float3 base, float wave, float glow)
{
    float3 color = lerp(base, mat(Color).xyz, mat(ColorLerp) * wave);
    float2 at = float2(glow, 0.0);
    float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * glow);
    color = saturate(color * mat(EnvAlbedoBrightness));
    return helltideDesaturate(color);
}

/// The glow, day or night, its faint values dithered, divided by the exposure.
float pulseEmission(float glow, float threshold)
{
    glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow;
    glow = ditheredGlow(glow, threshold);
    return (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
}

/// The pulsing surface without the glow's colour and emission.
Surface pulseSurface(Interpolants i, float2 uv, float threshold)
{
    Surface s;
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(sampleMap(metal, uv).x);
    s.ao = sampleMap(ao, uv).x;
    s.normal = detailNormal(unpackNormal(sampleMap(normal, uv).xy),
                              unpackNormal(sampleMap(tex212, i.texcoord10().xy).xy));
    s.coverage = ditherVisible(i, threshold);
    return s;
}

/// The flicker, EnvFlickerMin..EnvFlickerIntensity: two sines, the second
/// shifted by each vertex's @p offset.
float flicker(float offset)
{
    float now = scene::time();
    float waves = sin(now * mat(EnvFlickerSpeedFinalMult) * mat(EnvFlickerSpeed)) +
                  sin(mat(EnvFlickerPositionalOffsetMult) * offset +
                      mat(EnvFlickerSpeed2) * mat(EnvFlickerSpeedFinalMult) * now);
    return (waves * 0.25 + 0.5) * (mat(EnvFlickerIntensity) - mat(EnvFlickerMin)) + mat(EnvFlickerMin);
}

/// The basic emissive surface: the world-dyed albedo with an emissive map
/// (that may flicker), its colour read along the gradient. RT2.y carries the
/// specular reflectance in its low bits; the normal stays in tangent space.
Surface basicEmissive<G : IEmissiveGlow>(Interpolants i)
{
    float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
    float4 base = sampleMap(albedo, uv01.xy);
    float glow = G.glow(sharpenedMask(sampleMap(tex86, i.texcoord9().xy).x), i) *
                 lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x);

    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float2 at = float2(saturate(glow), 0.0);
    float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
    color = saturate(color * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    glow = ditheredGlow(glow, threshold);
    float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
    float visible = ditherVisible(i, threshold);
    float alpha = saturate(mat(AlphaScalar) * base.a);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = gbuffer::encodeMetalOver(boostedMetal(sampleMap(metal, uv).x), mat(SpecularReflectance));
    s.ao = sampleMap(ao, occlusionUv(uv, uv23.xy, uv01.zw)).x;
    s.normal = unpackNormal(sampleMap(normal, uv).xy);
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
    float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
    float pulse = cos(scene::time() * 2.0) * 0.200000003 + 0.800000012;
    float3 pulsed = pulse * i.texcoord7().xyz * mat(EdgeGlowMultiplier);
    float3 toPoint = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - pulsed;
    float edge = 1.0 - saturate(sqrt((toPoint.z * toPoint.z + toPoint.y * toPoint.y) + toPoint.x * toPoint.x));
    float occlusion = sampleMap(ao, uv8.xy).x;
    float mask1bRaw = sampleMap(tex12, uv9.xy).x;
    float mask1b = (1.0 - mask1bRaw) * mat(EnvEmissiveMask1BInfluence) + mask1bRaw;
    float burn = saturate(mask1b * 2.0 * sampleMap(tex19, uv8.zw).x);
    float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
    float3 n = unpackNormal(sampleMap(normal, uv8.xy).xy);
    float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
    float charred = mad(edge, burn * 2.0 - 1.0, aoTerm + edge) * 0.5 + 0.5;
    float spread = saturate(charred * (mat(EnvEmissiveMask1BInfluence) * (occlusion - 1.0) + 1.0) *
                            powExp2(down, 3.0));
    float emissive = sampleMap(tex86, uv9.zw).x * i.color0().w;
    float glow = pow(spread, mat(CharredPower)) * emissive;
    darkening = downDarkening(down) * emissive;

    float4 base = sampleMap(albedo, uv8.xy);
    float3 dark = lerp(mat(EnvAlbedoDarkeningColor).xyz, base.rgb, darkening);
    float2 at = float2(glow, 0.0);
    float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
    float3 color = lerp(base.rgb, dark * dark, sampleMap(tex14, uv8.xy).x);
    color = saturate(lerp(color, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    glow = saturate(glow);
    glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv8.xy).x, mat(EnvRoughnessLerp));
    s.metal = 0.0;
    s.ao = occlusion;
    s.normal = n;
    s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
    s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
    s.alpha = base.a;
    return s;
}

/// multMaskBare with the metalness map.
Surface multMask(Interpolants i, out float darkening)
{
    Surface s = multMaskBare(i, darkening);
    s.metal = boostedMetal(sampleMap(metal, i.texcoord8().xy).x);
    return s;
}

/// The fresnel the noise glows take, its normal the emissive map's colour (as
/// the game reads it), both sides where FresnelDoubleSided, inverted where
/// FresnelInverse.
float mapFresnel(float2 uv, Interpolants i)
{
    float3 view = normalize(-i.viewPosition());
    float nDotV = dot(normalize(view), normalize(tangentToView(sampleMap(tex86, uv).rgb, i)));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    float fresnel = saturate(pow((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
    return invertBy(fresnel, asSwitch(mat(FresnelInverse)));
}
} // namespace diablo4::env

/// `scene_def_gbuff_emissive_pulsing`: each instance pulses at its own speed (TEXCOORD8.w).
public struct EnvScenePulsing : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = sampleMap(albedo, uv);
        float wave = env::pulseWave(i.texcoord8().w);
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + env::pulseNoise(i.texcoord7().xy) * wave) *
                     env::sharpenedMask(sampleMap(tex86, uv).x);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, threshold);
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
        float2 uv = i.texcoord9().xy;
        float4 base = sampleMap(albedo, uv);
        float wave = env::pulseWave(actor::frostScroll());
        float glow = env::sharpenedMask(sampleMap(tex86, uv).x) *
                     (mat(EmissiveMin) + env::pulseNoise(i.texcoord7().xy) * wave) * mat(EmissiveMultiplier);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, threshold);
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
        float flicker = mat(EnvStaticUseFlicker) > 0.5 ? mask * mask * env::flicker(i.texcoord10().x) : 0.0;
        return flicker + mat(EnvEmissiveMultiplier) * mask;
    }
    static float exposed(float glow) { return mat(ENVEmissiveExposureCompensation) > 0.5 ? env::unexposed(glow) : glow; }
    static float3 hitNormal(float3 normal, Interpolants i) { return tangentToView(normal, i); }
}

/// `*_emissive_flicker`: the flicker always, no exposure; its hit flash takes
/// the normal through the tangent frame twice.
public struct GlowFlicker : IEmissiveGlow
{
    static float glow(float mask, Interpolants i)
    {
        return mask * (mat(EnvEmissiveMultiplier) + mask * env::flicker(i.texcoord10().x));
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
public struct EnvLayered2VtexEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 mask = sampleMap(tex108, uv);
        float3 baseNormal = unpackNormal(sampleMap(normal, env::paintstrokeUv(uv, mask.x)).xy);
        float4 uv23 = i.texcoord8();
        float2 uv1 = mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
                     env::layerUv(mat(LayeredTileableUvSwitch), uv23.xy, uv23.zw);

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

        float3 vtexViewN = mul((float3x3)scene::view(), env::cacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float3 vtexTanN = viewToTangent(vtexViewN, i);
        float3 layer1N = unpackNormal(sampleMap(tex47, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 mixedXy = (layer1N.xy + baseNormal.xy) + blend * (vtexTanN.xy - layer1N.xy) - strength * baseNormal.xy;
        float mixedZ = ((layer1N.z - baseNormal.z) + blend * (vtexTanN.z - layer1N.z)) * strength + baseNormal.z;
        float3 viewNormal = tangentToView(vtexOn ? normalize(float3(mixedXy, mixedZ)) : baseNormal, i);

        // The second direction: a colour and the glow.
        float3 color1 = sampleMap(tex11, uv1).rgb;
        float3 vtColor = lerp(env::cacheAlbedo(fine.albedo), env::cacheAlbedo(coarse.albedo), mipBlend);
        float3 color = vtexOn ? lerp(color1, vtColor, blend) : color1;
        float directional = env::directionalAmount(viewToWorld(viewNormal));
        bool directionalOn = mat(EnvUseDirectionalColor) > 0.5;
        float glow = mat(EnvDirectionalEmissive) * (directionalOn ? directional : 0.0) *
                     (1.0 / tex151.Sample(pageSampler, float2(0.0, 0.0)).x);
        color = saturate(directionalOn ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
        color = saturate(lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow)) *
                         mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float rough1 = sampleMap(tex112, uv1).x;
        float rough = vtexOn ? lerp(rough1, lerp(fine.roughMetal.x, coarse.roughMetal.x, mipBlend), blend) : rough1;
        float metal1 = mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness);
        float metalValue = (vtexOn ? lerp(metal1, lerp(fine.roughMetal.y, coarse.roughMetal.y, mipBlend), blend) : metal1) +
                           (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0);
        float flags = vtexOn ? blend * ((fine.flagsAo.x - 0.5) + mipBlend * (coarse.flagsAo.x - fine.flagsAo.x)) + 0.5 : 0.5;
        float ao = vtexOn ? blend * ((fine.flagsAo.y - mask.y) + mipBlend * (coarse.flagsAo.y - fine.flagsAo.y)) + mask.y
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

// Material slot 14: where the mult-mask darkening is squared.
#ifndef D4_T_tex14
#define D4_T_tex14 t0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex14, 1)]]
#endif
Texture2D<float4> tex14 : register(D4_T_tex14);

/// `scene_def_gbuff_emissive_mult_mask`: the occlusion, unless EnvStaticSimpleAO,
/// where the darkening is; the alpha scaled.
public struct EnvSceneMultMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float darkening;
        Surface s = env::multMask(i, darkening);
        s.ao = mat(EnvStaticSimpleAO) > 0.5 ? s.ao : saturate(darkening * 50.0 + 0.25);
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
        float2 uv = i.texcoord8().xy, uv7 = i.texcoord7().xy;
        float fresnel = env::mapFresnel(uv, i);

        float scroll = scene::time() * mat(Speed1);
        float rawNoise = sampleMap(tex19, uv7 - scroll * float2(0.899999976, 1.05299997)).x * 2.0 *
                         sampleMap(tex19, scroll + uv7 * 1.10000002).x;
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
        float glow = (mat(VertexColorEmissive) > 0.5 ? add : 0.0) +
                     sampleMap(tex86, uv).x * (mat(EmissiveMin) + noise * fresnel) * mat(EmissiveMultiplier);

        float2 at = float2(saturate(glow * mat(ColorGradientUScalar)), 0.0);
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
        float3 color = lerp(sampleMap(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = ditherThreshold(i.position().xy);
        float emission = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow;
        emission = emission > kGlowFloor ? emission : (emission * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, uv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = env::unexposed(emission);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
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
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float fresnel = env::mapFresnel(uv, i);
        float glow = env::sharpenedMask(sampleMap(tex86, uv).x) *
                     (mat(EmissiveMin) + env::pulseNoise(i.texcoord7().xy) * fresnel) * mat(EmissiveMultiplier);

        float3 world = worldPosition(i);
        float3 target = mat(EnvGradientUseObjectPivot) > 0.5 ? i.texcoord13().xyz
            : float3(mat(EnvGradientTargetPositionX), mat(EnvGradientTargetPositionY), mat(EnvGradientTargetPositionZ));
        float3 toTarget = world - target;
        float ring = frac(sqrt((toTarget.x * toTarget.x + toTarget.y * toTarget.y) + toTarget.z * toTarget.z) /
                          max(mat(EnvGradientMaxDistance), 0.100000001));
        float front = clamp(abs(mat(EnvGradientTransitionSpeed) *
                                (appearance::age() - i.color0().x + mat(EnvGradientSpeedBias))), 0.0, 1.0);
        float lo = max(ring - mat(EnvGradientTransitionWidth), 0.0);
        float progress = saturate((front - lo) / (ring - lo));
        float edge = smoothCurve(progress);
        float worldMap = sampleMap(tex97, world.xy * mat(WorldSpaceTextureScale)).x;
        float passed = ((1.0 - worldMap) * edge + worldMap) * edge;

        float3 color = lerp(sampleMap(albedo, uv).rgb, mat(Color).xyz, mat(ColorLerp) * fresnel);
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float shown = mat(EnvGradientInvertMask) > 0.5 ? 1.0 - passed : passed;
        float emission = max(lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow,
                             pow(shown, mat(EnvGradientEmisPower)) * mat(EnvGradientEmisStrength));
        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color1().x >= threshold ? 1.0 : 0.0;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, uv).x;
        s.normal = env::detailNormal(unpackNormal(sampleMap(normal, uv).xy),
                                  unpackNormal(sampleMap(tex212, i.texcoord10().zw).xy));
        s.emission = ditheredGlow(emission, threshold);
        s.coverage = 1.0;
        s.alpha = visible * (mat(EnvGradientInvertMask) > 0.5 ? passed : 1.0 - passed);
        return s;
    }
};
