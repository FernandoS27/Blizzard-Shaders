// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scene's and props' pulsing glow (`*_emissive_pulsing`): an emissive map
// whose glow a wave and a scrolling noise drive, its colour read along a
// gradient, laid over a detail normal.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The CBMatTex row of the pulse noise's (tex19) transform (the translator's, as read).
#ifndef D4_MATTEX_NOISE
#define D4_MATTEX_NOISE 0
#endif

/// The wave a glow pulses on, Min..Max: @p seed (each instance's or actor's
/// own) sets its speed.
float d4PulseWave(float seed)
{
    float rate = d4Time() * (seed * 1.5 + 0.5) * mat(SpeedEmissivePulsing);
    return (mat(Max) - mat(Min)) * 0.5 * (cos(rate) + 1.0) + mat(Min);
}

/// The pulse's noise: tex19 read twice, scrolling apart, multiplied and sharpened by Power.
float d4PulseNoise(float2 uv)
{
    float t = d4Time() * mat(Speed1);
    float2 a = uv - t * float2(0.899999976, 1.05299997);
    float2 b = t + uv * 1.10000002;
    float n = d4Sample(tex19, d4MatTexTransform(D4_MATTEX_NOISE, a)).x * 2.0 *
              d4Sample(tex19, d4MatTexTransform(D4_MATTEX_NOISE, b)).x;
    return saturate(pow(n, mat(Power)));
}

/// The emissive map, sharpened around SharpenMiddleValue where UseSharpen says.
float d4SharpenedMask(float mask)
{
    float width = min(mat(SharpenMiddleValue), mat(SharpenWidth));
    float sharp = saturate(((width - mat(SharpenMiddleValue)) + mask) / (width * 2.0));
    return mat(UseSharpen) > 0.5 ? sharp : mask;
}

/// The normal map with a detail normal (tex212) laid over it.
float3 d4DetailNormal(float3 n, float3 detail)
{
    return normalize(float3(n.xy * detail.z + n.z * detail.xy, n.z * detail.z));
}

/// The pulsing colour: the albedo towards `color` as the wave rises, then
/// towards the gradient's colour (tex89 along @p glow) as the glow does.
float3 d4PulseColor(float3 base, float wave, float glow)
{
    float3 color = lerp(base, mat(Color).xyz, mat(ColorLerp) * wave);
    float2 at = float2(glow, 0.0);
    float2 g = d4GradientScale();
    float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * glow);
    color = saturate(color * mat(EnvAlbedoBrightness));
    return lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
}

/// The glow, day or night, its faint values dithered, divided by the exposure.
float d4PulseEmission(float glow, float threshold)
{
    glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
    glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
    return (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
}

/// The pulsing surface without the glow's colour and emission.
D4Surface d4PulseSurface(D4Interpolants i, float2 uv, float threshold)
{
    D4Surface s;
    s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
    s.ao = d4Sample(ao, uv).x;
    s.normal = d4DetailNormal(d4UnpackNormal(d4Sample(normal, uv).xy),
                              d4UnpackNormal(d4Sample(tex212, i.texcoord10().xy).xy));
    s.coverage = d4DitherVisible(i, threshold);
    return s;
}

/// `scene_def_gbuff_emissive_pulsing`: each instance pulses at its own speed (TEXCOORD8.w).
public struct EnvScenePulsing : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = d4Sample(albedo, uv);
        float wave = d4PulseWave(i.texcoord8().w);
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + d4PulseNoise(i.texcoord7().xy) * wave) *
                     d4SharpenedMask(d4Sample(tex86, uv).x);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s = d4PulseSurface(i, uv, threshold);
        s.albedo = d4PulseColor(base.rgb, wave, saturate(glow));
        s.emission = d4PulseEmission(glow, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// `prop_def_gbuff_emissive_pulsing` and its alpha-tested variant: each actor
/// pulses at its own speed, and takes the props' hit flash.
public struct EnvPropPulsing : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = d4Sample(albedo, uv);
        float wave = d4PulseWave(d4FrostScroll());
        float glow = d4SharpenedMask(d4Sample(tex86, uv).x) *
                     (mat(EmissiveMin) + d4PulseNoise(i.texcoord7().xy) * wave) * mat(EmissiveMultiplier);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s = d4PulseSurface(i, uv, threshold);
        s.albedo = d4PulseColor(base.rgb, wave, saturate(glow));
        s.emission = d4PulseEmission(glow, threshold);
        s.alpha = base.a;
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// The flicker, EnvFlickerMin..EnvFlickerIntensity: two sines, the second
/// shifted by each vertex's @p offset.
float d4EnvFlicker(float offset)
{
    float t = d4Time();
    float waves = sin(t * mat(EnvFlickerSpeedFinalMult) * mat(EnvFlickerSpeed)) +
                  sin(mat(EnvFlickerPositionalOffsetMult) * offset +
                      mat(EnvFlickerSpeed2) * mat(EnvFlickerSpeedFinalMult) * t);
    return (waves * 0.25 + 0.5) * (mat(EnvFlickerIntensity) - mat(EnvFlickerMin)) + mat(EnvFlickerMin);
}

/// How a basic emissive surface's glow follows its mask and the flicker, and
/// whether the exposure divides it.
public interface IEmissiveGlow
{
    static float glow(float mask, D4Interpolants i);
    static float exposed(float glow);
    /// The view normal the hit flash's rim reads.
    static float3 hitNormal(float3 n, D4Interpolants i);
}

/// The flicker where EnvStaticUseFlicker says, on the mask's square; the
/// exposure where ENVEmissiveExposureCompensation says.
public struct GlowStatic : IEmissiveGlow
{
    static float glow(float mask, D4Interpolants i)
    {
        float flicker = mat(EnvStaticUseFlicker) > 0.5 ? mask * mask * d4EnvFlicker(i.texcoord10().x) : 0.0;
        return flicker + mat(EnvEmissiveMultiplier) * mask;
    }
    static float exposed(float glow) { return mat(ENVEmissiveExposureCompensation) > 0.5 ? d4Unexposed(glow) : glow; }
    static float3 hitNormal(float3 n, D4Interpolants i) { return d4TangentToView(n, i); }
}

/// `*_emissive_flicker`: the flicker always, no exposure; its hit flash takes
/// the normal through the tangent frame twice.
public struct GlowFlicker : IEmissiveGlow
{
    static float glow(float mask, D4Interpolants i)
    {
        return mask * (mat(EnvEmissiveMultiplier) + mask * d4EnvFlicker(i.texcoord10().x));
    }
    static float exposed(float glow) { return glow; }
    static float3 hitNormal(float3 n, D4Interpolants i) { return d4TangentToView(d4TangentToView(n, i), i); }
}

/// The basic emissive surface: the world-dyed albedo with an emissive map
/// (that may flicker), its colour read along the gradient. RT2.y carries the
/// specular reflectance in its low bits; the normal stays in tangent space.
D4Surface d4BasicEmissive<G : IEmissiveGlow>(D4Interpolants i)
{
    float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
    float4 base = d4Sample(albedo, uv01.xy);
    float glow = G.glow(d4SharpenedMask(d4Sample(tex86, i.texcoord9().xy).x), i) *
                 lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x);

    float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float2 at = float2(saturate(glow), 0.0);
    float2 g = d4GradientScale();
    float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
    color = saturate(color * mat(EnvAlbedoBrightness));

    float threshold = d4DitherThreshold(i.position().xy);
    glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
    float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
    float visible = d4DitherVisible(i, threshold);
    float alpha = saturate(mat(AlphaScalar) * base.a);

    D4Surface s;
    s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
    s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = round(saturate(d4Sample(metal, uv).x * 1.20000005) * 7.0) * 0.125490203 +
              round(mat(SpecularReflectance) * 31.0) * 0.00392156886;
    s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
    s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
    s.emission = G.exposed(glow);
    s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
    s.alpha = alpha;
    return s;
}

/// `scene_def_gbuff_basic_emissive` and its alpha-tested variant.
public struct EnvSceneEmissive : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4BasicEmissive<GlowStatic>(i);
        s.normal = d4TangentToView(s.normal, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_emissive` and `_emissive_flicker`: the same with the props' hit flash.
public struct EnvPropEmissive<G : IEmissiveGlow> : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4BasicEmissive<G>(i);
        d4PropHitFlashWith(s, G.hitNormal(s.normal, i), i);
        s.normal = d4TangentToView(s.normal, i);
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vtex_emissive`: the terrain's
/// virtual-texture blend (EnvLayered2Vtex) with layer 1 on the first UV sets,
/// no HSV shift, and a glow where the second direction faces, its colour read
/// along the gradient. Its exposure shares the page table's sampler.
public struct EnvLayered2VtexEmissive : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 mask = d4Sample(tex108, uv);
        float strokes = d4Sample(tex159, uv * mat(LayeredPaintstrokesTiling)).x;
        float edgeCurve = saturate((mask.x - 0.5) * 2.0);
        float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                               ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                         (3.0 - edgeCurve * 2.0) + uv.y
                               : uv.y;
        float3 baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);
        float4 uv23 = i.texcoord8();
        float2 uv1 = mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
                     d4LayerUv(mat(LayeredTileableUvSwitch), uv23.xy, uv23.zw);

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        bool vtexOn = d4VirtualTexture().w > 0.0;
        float2 vtUv = saturate(mul(float2x4(d4VirtualTextureU(), d4VirtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * d4VirtualTexture().xy;
        float2 g = d4GradientScale();
        float2 dx = g.x * d4DdxCoarse(scaled), dy = g.y * d4DdyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        D4VirtualTexel fine = d4VirtualTexel(vtUv, trunc(lod)), coarse = d4VirtualTexel(vtUv, trunc(lod) + 1.0);

        float height2 = mat(LayeredDirectionalHeightIntensity2);
        float facing2 = saturate(saturate(exp2(log2(saturate(
            (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(baseNormal, i)))) +
             mat(LayeredDirectionalBias2)) * 2.0)))));
        float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                           ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
        float blend = saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) +
                                                           height2)) *
                               mat(LayeredDirectionalPower2)) * mask1B;

        float3 vn = mul((float3x3)d4View(), d4CacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float4 t = i.viewTangent();
        float3 vt = mul(float3x3(t.xyz, cross(i.viewNormal(), t.xyz) * t.w, i.viewNormal()), vn);
        float3 n1 = d4UnpackNormal(d4Sample(tex47, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + baseNormal.xy) + blend * (vt.xy - n1.xy) - strength * baseNormal.xy;
        float nz = ((n1.z - baseNormal.z) + blend * (vt.z - n1.z)) * strength + baseNormal.z;
        float3 viewNormal = d4TangentToView(vtexOn ? normalize(float3(nxy, nz)) : baseNormal, i);

        // The second direction: a colour and the glow.
        float3 color1 = d4Sample(tex11, uv1).rgb;
        float3 vtColor = lerp(d4CacheAlbedo(fine.albedo), d4CacheAlbedo(coarse.albedo), mipBlend);
        float3 color = vtexOn ? lerp(color1, vtColor, blend) : color1;
        float directional =
            d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ)),
                         d4ViewToWorld(viewNormal), mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
            mat(LayeredDirectionalOpacity);
        bool directionalOn = mat(EnvUseDirectionalColor) > 0.5;
        float glow = mat(EnvDirectionalEmissive) * (directionalOn ? directional : 0.0) *
                     (1.0 / tex151.Sample(pageSampler, float2(0.0, 0.0)).x);
        color = saturate(directionalOn ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        color = saturate(lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow)) *
                         mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float rough1 = d4Sample(tex112, uv1).x;
        float rough = vtexOn ? lerp(rough1, lerp(fine.roughMetal.x, coarse.roughMetal.x, mipBlend), blend) : rough1;
        float metal1 = mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness);
        float metalValue = (vtexOn ? lerp(metal1, lerp(fine.roughMetal.y, coarse.roughMetal.y, mipBlend), blend) : metal1) +
                           (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0);
        float flags = vtexOn ? blend * ((fine.flagsAo.x - 0.5) + mipBlend * (coarse.flagsAo.x - fine.flagsAo.x)) + 0.5 : 0.5;
        float ao = vtexOn ? blend * ((fine.flagsAo.y - mask.y) + mipBlend * (coarse.flagsAo.y - fine.flagsAo.y)) + mask.y
                          : mask.y;

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(rough, mat(EnvRoughnessLerp));
        s.metal = round(saturate(flags) * 31.0) * 0.00392156886 +
                  round(saturate(saturate(metalValue) * 1.20000005) * 7.0) * 0.125490203;
        s.ao = saturate(lerp(1.0, ao, mat(EnvAOFromMask1Influence)));
        s.normal = viewNormal;
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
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

/// The charred glow of `*_emissive_mult_mask`: an emissive map (scaled by the
/// vertex colour's w) where a pulsing distance from a local point, the
/// occlusion and the downward slope leave it. It darkens the albedo towards
/// EnvAlbedoDarkeningColor (squared where tex14 says), lays its colour along
/// the gradient, and glows dithered over the exposure. @p darkening is the
/// darkening's strength; the occlusion is the map's, the alpha the albedo's.
/// Its metal is 0: a program without the metalness map must not sample it, or
/// WGSL keeps the dead sample on another map's binding.
D4Surface d4MultMaskBare(D4Interpolants i, out float darkening)
{
    float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
    float pulse = cos(d4Time() * 2.0) * 0.200000003 + 0.800000012;
    float3 p = pulse * i.texcoord7().xyz * mat(EdgeGlowMultiplier);
    float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - p;
    float edge = 1.0 - saturate(sqrt((d.z * d.z + d.y * d.y) + d.x * d.x));
    float occlusion = d4Sample(ao, uv8.xy).x;
    float m12 = d4Sample(tex12, uv9.xy).x;
    float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
    float burn = saturate(mask1b * 2.0 * d4Sample(tex19, uv8.zw).x);
    float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
    float3 n = d4UnpackNormal(d4Sample(normal, uv8.xy).xy);
    float down = 1.0 - d4ViewToWorld(d4TangentToView(n, i)).z;
    float charred = mad(edge, burn * 2.0 - 1.0, aoTerm + edge) * 0.5 + 0.5;
    float spread = saturate(charred * (mat(EnvEmissiveMask1BInfluence) * (occlusion - 1.0) + 1.0) *
                            exp2(log2(down) * 3.0));
    float emissive = d4Sample(tex86, uv9.zw).x * i.color0().w;
    float glow = pow(spread, mat(CharredPower)) * emissive;
    darkening = saturate(exp2(log2(down * 1.5) * 5.0)) * emissive;

    float4 base = d4Sample(albedo, uv8.xy);
    float3 dark = lerp(mat(EnvAlbedoDarkeningColor).xyz, base.rgb, darkening);
    float2 at = float2(glow, 0.0);
    float2 g = d4GradientScale();
    float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
    float3 color = lerp(base.rgb, dark * dark, d4Sample(tex14, uv8.xy).x);
    color = saturate(lerp(color, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

    float threshold = d4DitherThreshold(i.position().xy);
    glow = saturate(glow);
    glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);

    D4Surface s;
    s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
    s.roughness = d4RoughnessLerp(d4Sample(roughness, uv8.xy).x, mat(EnvRoughnessLerp));
    s.metal = 0.0;
    s.ao = occlusion;
    s.normal = n;
    s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
    s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
    s.alpha = base.a;
    return s;
}

/// d4MultMaskBare with the metalness map.
D4Surface d4MultMask(D4Interpolants i, out float darkening)
{
    D4Surface s = d4MultMaskBare(i, darkening);
    s.metal = saturate(d4Sample(metal, i.texcoord8().xy).x * 1.20000005);
    return s;
}

/// `scene_def_gbuff_emissive_mult_mask`: the occlusion, unless EnvStaticSimpleAO,
/// where the darkening is; the alpha scaled.
public struct EnvSceneMultMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float darkening;
        D4Surface s = d4MultMask(i, darkening);
        s.ao = mat(EnvStaticSimpleAO) > 0.5 ? s.ao : saturate(darkening * 50.0 + 0.25);
        s.alpha = mat(AlphaMultipler) * s.alpha;
        return s;
    }
};

/// `prop_def_gbuff_emissive_mult_mask` and its alpha test: with the hit flash.
public struct EnvPropMultMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float darkening;
        D4Surface s = d4MultMask(i, darkening);
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// The fresnel the noise glows take, its normal the emissive map's colour (as
/// the game reads it), both sides where FresnelDoubleSided, inverted where
/// FresnelInverse.
float d4MapFresnel(float2 uv, D4Interpolants i)
{
    float3 view = normalize(-i.viewPosition());
    float d = dot(normalize(view), normalize(d4TangentToView(d4Sample(tex86, uv).rgb, i)));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    float fresnel = saturate(pow((1.0 - d) - (abs(d) - d) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
    return saturate(ceil(mat(FresnelInverse))) * (fresnel * -2.0 + 1.0) + fresnel;
}

/// `prop_def_gbuff_basic_vertanim_noise`: a fresnel glow (the emissive map's
/// colour taken as its normal, inverted where FresnelInverse says) broken by a
/// scrolling noise, raised by a vertex colour channel, its colour read along
/// the gradient and its day/night strength over the exposure; the hit flash over it.
public struct EnvPropFresnelNoise : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy, uv7 = i.texcoord7().xy;
        float fresnel = d4MapFresnel(uv, i);

        float t = d4Time() * mat(Speed1);
        float n = d4Sample(tex19, uv7 - t * float2(0.899999976, 1.05299997)).x * 2.0 *
                  d4Sample(tex19, t + uv7 * 1.10000002).x;
        float noise = saturate(pow(n, mat(Power)));
        float channel = 0.0;
        if (mat(VertexColorChannel) == 0.0)
            channel = i.color0().x;
        else if (mat(VertexColorChannel) == 1.0)
            channel = i.color0().y;
        else if (mat(VertexColorChannel) == 2.0)
            channel = i.color0().z;
        float add = clamp(mat(EmissiveAddMultiplier) * (mat(Bias) + (1.0 - channel) * 0.5), 0.0,
                          mat(EmissiveAddMultiplier));
        float glow = (mat(VertexColorEmissive) > 0.5 ? add : 0.0) +
                     d4Sample(tex86, uv).x * (mat(EmissiveMin) + noise * fresnel) * mat(EmissiveMultiplier);

        float2 at = float2(saturate(glow * mat(ColorGradientUScalar)), 0.0);
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        float3 color = lerp(d4Sample(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = d4DitherThreshold(i.position().xy);
        float e = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
        e = e > 0.00499999989 ? e : (e * 200.0 >= threshold ? 0.00499999989 : 0.0);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, uv).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = d4Unexposed(e);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// `*_vertanim_noise_ws_radial_dissolve`: the fresnel-noise glow on a sharpened
/// emissive mask, and a ring running out from a world point (or the object's
/// pivot) as the appearance ages, broken by a world-space map: where it has
/// passed the surface goes (or stays, EnvGradientInvertMask) and its edge
/// glows. A detail normal map on TEXCOORD10.zw.
public struct EnvRadialDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float fresnel = d4MapFresnel(uv, i);
        float glow = d4SharpenedMask(d4Sample(tex86, uv).x) *
                     (mat(EmissiveMin) + d4PulseNoise(i.texcoord7().xy) * fresnel) * mat(EmissiveMultiplier);

        float3 world = d4WorldPosition(i);
        float3 target = mat(EnvGradientUseObjectPivot) > 0.5 ? i.texcoord13().xyz
            : float3(mat(EnvGradientTargetPositionX), mat(EnvGradientTargetPositionY), mat(EnvGradientTargetPositionZ));
        float3 d = world - target;
        float ring = frac(sqrt((d.x * d.x + d.y * d.y) + d.z * d.z) / max(mat(EnvGradientMaxDistance), 0.100000001));
        float front = clamp(abs(mat(EnvGradientTransitionSpeed) *
                                (d4AppearanceAge() - i.color0().x + mat(EnvGradientSpeedBias))), 0.0, 1.0);
        float lo = max(ring - mat(EnvGradientTransitionWidth), 0.0);
        float k = saturate((front - lo) / (ring - lo));
        float edge = k * k * (3.0 - k * 2.0);
        float worldMap = d4Sample(tex97, world.xy * mat(WorldSpaceTextureScale)).x;
        float passed = ((1.0 - worldMap) * edge + worldMap) * edge;

        float3 color = lerp(d4Sample(albedo, uv).rgb, mat(Color).xyz, mat(ColorLerp) * fresnel);
        float2 at = float2(saturate(glow), 0.0);
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float shown = mat(EnvGradientInvertMask) > 0.5 ? 1.0 - passed : passed;
        float e = max(lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow,
                      pow(shown, mat(EnvGradientEmisPower)) * mat(EnvGradientEmisStrength));
        float threshold = d4DitherThreshold(i.position().xy);
        float visible = i.color1().x >= threshold ? 1.0 : 0.0;

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, uv).x;
        s.normal = d4DetailNormal(d4UnpackNormal(d4Sample(normal, uv).xy),
                                  d4UnpackNormal(d4Sample(tex212, i.texcoord10().zw).xy));
        s.emission = e > 0.00499999989 ? e : (e * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = 1.0;
        s.alpha = visible * (mat(EnvGradientInvertMask) > 0.5 ? passed : 1.0 - passed);
        return s;
    }
};
