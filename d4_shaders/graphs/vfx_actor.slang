// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root 3, `vfx_actor_gbuffer`: the lit VFX uber graph on actor meshes, drawn into
// the G-buffer. A shape (alpha 1) cut by a dissolve map and a noise, a colour read
// along a gradient, recoloured (HSV, saturation, damage ramp, a hostile player's
// tint), and an emissive fresnel. The `pbrTex` form dithers its coverage; the
// alpha-tested forms (`_alphatest`, `_vertexAnim`) scale it by the exposure and
// test it against a threshold, and turn toward Helltide's water.
//
// The vertex program packs the UV sets two to a TEXCOORD from 8; the mapper defines
// each set's place, D4_VFX_PAIR_<role>=k (TEXCOORD 8 + k/2, xy for even k), and the
// vertex fresnel's TEXCOORD, D4_VFX_FRESNEL.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifdef D4_VK_BINDINGS
#define D4_VFX_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_VFX_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
/// The damage remap's ramp, read by saturation and value.
#ifndef D4_T_tex91
#define D4_T_tex91 t0
#endif
D4_VFX_ROLE(91)

// The noise and colour maps' sampler, and the shape's (read with a bias).
#ifndef D4_S_vfxNoiseSampler
#define D4_S_vfxNoiseSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_vfxNoiseSampler, 2)]]
#endif
SamplerState vfxNoiseSampler : register(D4_S_vfxNoiseSampler);
#ifndef D4_S_vfxShapeSampler
#define D4_S_vfxShapeSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_vfxShapeSampler, 2)]]
#endif
SamplerState vfxShapeSampler : register(D4_S_vfxShapeSampler);

#ifndef D4_VFX_PAIR_normal
#define D4_VFX_PAIR_normal 0
#endif
#ifndef D4_VFX_PAIR_roughness
#define D4_VFX_PAIR_roughness 0
#endif
#ifndef D4_VFX_PAIR_noise1
#define D4_VFX_PAIR_noise1 0
#endif
#ifndef D4_VFX_PAIR_noise2
#define D4_VFX_PAIR_noise2 0
#endif
#ifndef D4_VFX_PAIR_metal
#define D4_VFX_PAIR_metal 0
#endif
#ifndef D4_VFX_PAIR_mask
#define D4_VFX_PAIR_mask 0
#endif
#ifndef D4_VFX_PAIR_ao
#define D4_VFX_PAIR_ao 0
#endif
#ifndef D4_VFX_PAIR_distortion
#define D4_VFX_PAIR_distortion 0
#endif
#ifndef D4_VFX_PAIR_distortion2
#define D4_VFX_PAIR_distortion2 0
#endif
#ifndef D4_VFX_PAIR_color
#define D4_VFX_PAIR_color 0
#endif
#ifndef D4_VFX_PAIR_shape
#define D4_VFX_PAIR_shape 0
#endif
#ifndef D4_VFX_PAIR_shapeAlt
#define D4_VFX_PAIR_shapeAlt 0
#endif
#ifndef D4_VFX_PAIR_colorMask
#define D4_VFX_PAIR_colorMask 0
#endif
#ifndef D4_VFX_PAIR_dissolve
#define D4_VFX_PAIR_dissolve 0
#endif
#ifndef D4_VFX_FRESNEL
#define D4_VFX_FRESNEL 14
#endif
// A rope or trail picks each map's set per meter or not: the per-meter sets' places.
#ifndef D4_VFX_PAIR_dissolvePM
#define D4_VFX_PAIR_dissolvePM 0
#endif
#ifndef D4_VFX_PAIR_normalPM
#define D4_VFX_PAIR_normalPM 0
#endif
#ifndef D4_VFX_PAIR_roughnessPM
#define D4_VFX_PAIR_roughnessPM 0
#endif
#ifndef D4_VFX_PAIR_noise1PM
#define D4_VFX_PAIR_noise1PM 0
#endif
#ifndef D4_VFX_PAIR_noise2PM
#define D4_VFX_PAIR_noise2PM 0
#endif
#ifndef D4_VFX_PAIR_maskPM
#define D4_VFX_PAIR_maskPM 0
#endif
#ifndef D4_VFX_PAIR_colorPM
#define D4_VFX_PAIR_colorPM 0
#endif
#ifndef D4_VFX_PAIR_shapePM
#define D4_VFX_PAIR_shapePM 0
#endif
#ifndef D4_VFX_PAIR_distortionPM
#define D4_VFX_PAIR_distortionPM 0
#endif

[ForceInline]
float4 vfxTexcoord(D4Interpolants i, int n)
{
    switch (n)
    {
    case 8: return i.texcoord8();
    case 9: return i.texcoord9();
    case 10: return i.texcoord10();
    case 11: return i.texcoord11();
    case 12: return i.texcoord12();
    case 13: return i.texcoord13();
    case 14: return i.texcoord14();
    case 15: return i.texcoord15();
    case 16: return i.texcoord16();
    case 17: return i.texcoord17();
    default: return float4(0.0, 0.0, 0.0, 0.0);
    }
}

/// UV set @p k of the packed list.
[ForceInline]
float2 vfxPair(D4Interpolants i, int k)
{
    float4 t = vfxTexcoord(i, 8 + k / 2);
    return (k & 1) != 0 ? t.zw : t.xy;
}

/// Where an effect's per-actor values come from, and whether it inherits the armour's dye.
public interface IVfxActor
{
    /// The emissive mask's scale (x), the UV distortion's strength (y), the colour
    /// gradient V's scale (z).
    static float3 values(D4Interpolants i);
    /// The UV offset of distortion map value @p d (-1..1).
    static float2 distortion(float3 values, float2 d);
    static float3 dye(float3 color);
}

/// A rigid effect: the values ride TEXCOORD7; no dye.
public struct VfxActorVertex : IVfxActor
{
    public static float3 values(D4Interpolants i) { return i.texcoord7().xyz; }
    public static float2 distortion(float3 values, float2 d)
    {
        return float2(((d.x * values.y) * mat(UVDistortion1UStrength)) * mat(UVDistortionGlobalStrength),
                      ((mat(UVDistortion1VStrength) * values.y) * d.y) * mat(UVDistortionGlobalStrength));
    }
    public static float3 dye(float3 color) { return color; }
};

/// A skinned effect (`_skinEnabled`): the actor's values, and the armour dye's ramp
/// (8 or 9, by VFX Dye Gradient) laid along the colour's luma.
public struct VfxActorSkinned : IVfxActor
{
    public static float3 values(D4Interpolants i) { return d4ActorVfxValues(); }
    public static float2 distortion(float3 values, float2 d)
    {
        return float2(((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength)) * values.y,
                      ((d.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength)) * values.y);
    }
    public static float3 dye(float3 color)
    {
        float luma = d4LumaRec709(color);
        uint ramp = uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + 8.5) * 3u;
        float t = luma * 2.0;
        float3 dyed;
        if (luma > 0.5)
            dyed = (d4DyeRamp(ramp + 2u).xyz - d4DyeRamp(ramp + 1u).xyz) * (t - 1.0) + d4DyeRamp(ramp + 1u).xyz;
        else
            dyed = (d4DyeRamp(ramp + 1u).xyz - d4DyeRamp(ramp).xyz) * t + d4DyeRamp(ramp).xyz;
        float l = d4LumaRec709(dyed);
        float3 tinted = ((l - color) + mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - l)) * ceil(l) + color;
        return mat(InheritArmorDyeColorNonStatic) > 0.5 ? tinted : color;
    }
};

/// The UV distortion (`105`, and `106` in `_vertexAnim`): a map's offset, moving the
/// dissolve, noise, shape, colour and normal sets each by its own strength.
public interface IVfxDistortion
{
    static float2 offset<A : IVfxActor>(D4Interpolants i, float3 values);
    static float2 move(float2 uv, float2 offset, float strength);
}

public struct VfxDistortionOff : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(D4Interpolants i, float3 values) { return float2(0.0, 0.0); }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv; }
};

/// A distortion map, -1..1, by U and V strengths.
public struct VfxDistortionMapped : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(D4Interpolants i, float3 values)
    {
        float2 d = d4SampleWith(tex105, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy * 2.0 - 1.0;
        return A.distortion(values, d);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// Two distortion maps (`_vertexAnim`), each by its own U and V strengths, summed.
public struct VfxDistortionTwoMaps : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(D4Interpolants i, float3 values)
    {
        float2 d2 = d4SampleWith(tex106, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion2)).xy * 2.0 - 1.0;
        float2 d1 = d4SampleWith(tex105, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy * 2.0 - 1.0;
        float2 sum = float2(mat(UVDistortion1UStrength) * d1.x + mat(UVDistortion2UStrength) * d2.x,
                            mat(UVDistortion1VStrength) * d1.y + mat(UVDistortion2VStrength) * d2.y);
        return (mat(UVDistortionGlobalStrength) * values.y) * sum;
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// The alpha noise: noise 1 alone, or noise 1 and 2 (`98`) blended by Noise Uber Blend Mode.
public interface IVfxNoise
{
    static float second<D : IVfxDistortion>(D4Interpolants i, float2 offset);
    /// Noise 2 at @p uv (0 without it).
    static float sample(float2 uv);
    /// The noise the shape takes, from both maps' values.
    static float shape(float first, float second);
    /// The noise the alpha takes, from both lerped toward white.
    static float alpha(float first, float second);
}

/// Noise 1 and 2 by mode: 0 added, 2 subtracted, 4 overlaid, else multiplied.
float vfxNoiseBlend(float first, float second)
{
    float screen = 1.0 - ((1.0 - second) * 2.0) * (1.0 - first);
    float weighted = first * mat(Noise1AlphaMultiply);
    float multiplied = (second * 2.0) * weighted;
    float overlay = ((multiplied - weighted) + (screen - multiplied) * weighted) * mat(Noise2AlphaMultiply) + weighted;
    float second2 = second * mat(Noise2AlphaMultiply);
    float mode = mat(NoiseUberBlendMode);
    if (mode == 0.0)
        return weighted + second2;
    if (mode == 2.0)
        return weighted - second2;
    if (mode == 4.0)
        return overlay;
    return (first * second) * mat(AlphaNoiseMultiplier);
}

public struct VfxNoiseOne : IVfxNoise
{
    public static float second<D : IVfxDistortion>(D4Interpolants i, float2 offset) { return 0.0; }
    public static float sample(float2 uv) { return 0.0; }
    public static float shape(float first, float second) { return first; }
    public static float alpha(float first, float second) { return saturate(first); }
};

public struct VfxNoiseTwo : IVfxNoise
{
    public static float second<D : IVfxDistortion>(D4Interpolants i, float2 offset)
    {
        return sample(D.move(vfxPair(i, D4_VFX_PAIR_noise2), offset, mat(UVDistortionNoise2Strength)));
    }
    public static float sample(float2 uv) { return d4SampleWith(tex98, vfxNoiseSampler, uv).x; }
    public static float shape(float first, float second) { return saturate(vfxNoiseBlend(first, second)); }
    public static float alpha(float first, float second) { return saturate(vfxNoiseBlend(first, second)); }
};

/// The dissolve's keep, 0..1: the dissolve value against the dissolve map raised to a
/// power, sharpened by the harshness.
float vfxDissolve(D4Interpolants i, float dissolveMap)
{
    float amount = (mat(AlphaDissolve) * i.texcoord3().x) * (mat(InvertSoftAlpha2) > 0.5 ? 0.0 : 1.0);
    float ramp = amount * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0;
    return saturate(mat(AlphaDissolveHarshness) * (ramp + saturate(exp2(log2(dissolveMap) * mat(AlphaDissolvePowerMax)))));
}

/// A point of the colour gradient kept half a texel (at its mip) inside the map.
float2 vfxGradientClamp(float2 uv)
{
    uint w, h;
    tex11.GetDimensions(w, h);
    float2 size = float2(float(int(w)), float(int(h)));
    float2 dx = d4DdxCoarse(uv) * size, dy = d4DdyCoarse(uv) * size;
    float mip = max(0.0, log2(max(dot(dx, dx), dot(dy, dy))) * 0.5);
    float2 margin = (mad(mip, 4.0, 1.0) * 0.5) * (1.0 / size);
    return min(1.0 - margin, max(margin, uv));
}

/// The colour's recolour: hue shift, saturation, intensity, the armour dye and the damage
/// ramp.
float3 vfxRecolor<A : IVfxActor>(float3 color)
{
    float3 hsv = d4RgbToHsv(color);
    float3 rgb = d4HsvToRgb(float3(frac(hsv.x + mat(HSVHueShift)), hsv.y, hsv.z));
    float luma = d4LumaRec709(rgb);
    float3 base = saturate(saturate((rgb - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
    base = A.dye(base);
    float3 sv = d4RgbToHsv(base);
    float4 remap = d4SampleWith(tex91, rampSampler, float2(sv.y, sv.z));
    return mat(EnableDamageRemap) > 0.5 ? (remap.xyz - base) * remap.w + base : base;
}

/// A hostile player's tint: hue toward their colour, saturation held between the
/// colour's own and theirs, value scaled by theirs.
float3 vfxHostileTint(float3 color)
{
    float3 hsv = d4RgbToHsv(color);
    float3 enemy = d4RgbToHsv(d4HostileColor());
    float pvp = d4PvpTint();
    float value = pvp * ((enemy.z * 0.75 + 0.25) * hsv.z - hsv.z) + hsv.z;
    float saturation = (min(max(0.600000024 - hsv.z * 0.600000024, hsv.y), enemy.y) - hsv.y) * pvp + hsv.y;
    float hue = pvp * (enemy.x - hsv.x) + hsv.x;
    return d4HsvToRgb(float3(hue, saturation, value));
}


/// The shape node both forms share: alpha 1 (clipped where empty), the dissolve, the
/// noises and the colour gradient's point before its clamp.
struct VfxShape
{
    float shape;
    float dissolve;
    float noise1;
    float noise2;
    float2 gradient;
};

VfxShape vfxShape<N : IVfxNoise, D : IVfxDistortion>(D4Interpolants i, float3 values, float2 offset)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = d4SampleWith(tex94, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = d4SampleWith(tex97, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == 1.0 ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = tex12.SampleBias(vfxShapeSampler, shapeUv, gStatic[107].w - 2.0).x;
    d4Clip(v.shape - 0.00100000005);

    v.dissolve = vfxDissolve(i, dissolveMap);
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    float colorMask = d4Sample(tex93, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float under = 1.0 - mat(ColorGradientV) * values.z;
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
    return v;
}

/// The emissive mask, scaled by the actor's value.
float vfxEmissiveMask(D4Interpolants i, float3 values)
{
    return d4Sample(tex86, vfxPair(i, D4_VFX_PAIR_mask)).x * values.x;
}

/// The emissive fresnel: the vertex's, plus an offset, blended with the mask.
float vfxGlow(float mask, float vertexFresnel)
{
    float fresnel = mat(FresnelAddEmissive) + vertexFresnel;
    float blended = mat(FresnelEmissiveBlendMode) == 0.0 ? fresnel * mask :
                    (mat(FresnelEmissiveBlendMode) == 1.0 ? fresnel + mask : 0.0);
    return mat(ZSwitchActorFresnelEmissiveMethod) == 0.0 ? mask :
           (mat(ZSwitchActorFresnelEmissiveMethod) == 2.0 ? blended : 0.0);
}

/// The alphas of noise 1 and 2, each lerped toward white.
float vfxAlphaNoise<N : IVfxNoise>(VfxShape v)
{
    float white1 = (1.0 - v.noise1) * mat(Noise1AlphaLerpToWhite) + v.noise1;
    float white2 = (1.0 - v.noise2) * mat(Noise2AlphaLerpToWhite) + v.noise2;
    return N.alpha(white1, white2);
}

/// The uber graph's dithered form (`vfx_actor_gBuffer_uber_lit_pbr_pbrTex[_skinEnabled]`).
public struct VfxActorUber<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = vfxGlow(vfxEmissiveMask(i, values), vfxTexcoord(i, D4_VFX_FRESNEL).x);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        colorUv = mat(ZSwitchActorColorMethod) == 2.0 ? gradient : colorUv;
        float3 color = d4SampleWith(tex11, vfxNoiseSampler, colorUv).xyz;
        color = (mat(FresnelEmissiveColor).xyz - color) * (mat(FresnelEmissiveColor).w * glow) + color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float alpha = saturate(saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve *
                               mat(AlphaBrightnessGlobal));
        float threshold = d4DitherThreshold(i.position().xy);
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / d4Exposure(tex151, exposureSampler) :
                         glowExposed;

        D4Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = d4Sample(tex112, vfxPair(i, D4_VFX_PAIR_roughness)).x;
        s.metal = d4Sample(tex116, vfxPair(i, D4_VFX_PAIR_metal)).x;
        s.ao = d4Sample(tex120, vfxPair(i, D4_VFX_PAIR_ao)).x;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        s.normal = d4UnpackNormal(d4Sample(tex47, normalUv).xy);
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// What the alpha-tested forms take from the vertex fresnel, and their roughness and metal.
public interface IVfxTestedForm
{
    /// The fresnel's scales of the gradient's U (x) and of the colour (y).
    static float2 fresnelColor(float4 f);
    static float fresnelAlpha(float4 f);
    static float fresnelEmissive(float4 f);
    static float roughness(D4Interpolants i);
    static float metal(D4Interpolants i);
    /// The shape's alpha the vertex alpha and Helltide's water read.
    static float shaped(D4Interpolants i, float shaped);
    /// The coverage out of the faded alpha.
    static float coverage(D4Interpolants i, float alpha);
}

/// `_alphatest`: the fresnel's alpha (x) and emissive (y); roughness and metal maps.
public struct VfxFormAlphaTest : IVfxTestedForm
{
    public static float2 fresnelColor(float4 f) { return float2(1.0, 1.0); }
    public static float fresnelAlpha(float4 f) { return mat(ZSwitchActorFresnelAlphaMethod) == 0.0 ? 1.0 : f.x; }
    public static float fresnelEmissive(float4 f) { return f.y; }
    public static float roughness(D4Interpolants i) { return d4Sample(tex112, vfxPair(i, D4_VFX_PAIR_roughness)).x; }
    public static float metal(D4Interpolants i) { return d4Sample(tex116, vfxPair(i, D4_VFX_PAIR_metal)).x; }
    public static float shaped(D4Interpolants i, float shaped) { return shaped; }
    public static float coverage(D4Interpolants i, float alpha) { return alpha; }
};

/// `vfx_actor_gbuff_dithered_uber_lit_pbr`: `_alphatest`'s fresnel, the shape's alpha
/// dithered; the material's roughness and metalness.
public struct VfxFormShapeDithered : IVfxTestedForm
{
    public static float2 fresnelColor(float4 f) { return float2(1.0, 1.0); }
    public static float fresnelAlpha(float4 f) { return VfxFormAlphaTest.fresnelAlpha(f); }
    public static float fresnelEmissive(float4 f) { return f.y; }
    public static float roughness(D4Interpolants i) { return mat(Roughness); }
    public static float metal(D4Interpolants i) { return mat(Metalness); }
    public static float shaped(D4Interpolants i, float shaped)
    {
        return shaped >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0;
    }
    public static float coverage(D4Interpolants i, float alpha) { return alpha; }
};

/// `vfx_actor_gbuffer_uber_lit_dithered`: `_alphatest`'s, its coverage dithered.
public struct VfxFormDithered : IVfxTestedForm
{
    public static float2 fresnelColor(float4 f) { return float2(1.0, 1.0); }
    public static float fresnelAlpha(float4 f) { return VfxFormAlphaTest.fresnelAlpha(f); }
    public static float fresnelEmissive(float4 f) { return f.y; }
    public static float roughness(D4Interpolants i) { return VfxFormAlphaTest.roughness(i); }
    public static float metal(D4Interpolants i) { return VfxFormAlphaTest.metal(i); }
    public static float shaped(D4Interpolants i, float shaped) { return shaped; }
    public static float coverage(D4Interpolants i, float alpha)
    {
        return alpha >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0;
    }
};

/// `_vertexAnim`: the fresnel's gradient and colour scales (x, y) where Fresnel Toggle is
/// on, its alpha (z) and emissive (w); the material's roughness and metal.
public struct VfxFormVertexAnim : IVfxTestedForm
{
    public static float2 fresnelColor(float4 f) { return mat(FresnelToggle) > 0.5 ? f.xy : float2(1.0, 1.0); }
    public static float fresnelAlpha(float4 f) { return mat(ZSwitchActorFresnelAlphaMethod) == 0.0 ? 1.0 : f.z; }
    public static float fresnelEmissive(float4 f) { return f.w; }
    public static float roughness(D4Interpolants i) { return mat(Roughness); }
    public static float metal(D4Interpolants i) { return mat(MultiMatMetallic00); }
    public static float shaped(D4Interpolants i, float shaped) { return shaped; }
    public static float coverage(D4Interpolants i, float alpha) { return alpha; }
};

/// The uber graph's alpha-tested forms (`vfx_actor_gbuffer_uber_lit_pbr_alphatest`,
/// `_vertexAnim_skinEnabled`).
public struct VfxActorUberTested<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                 M : IVfxDissolveNormal> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
        float4 vertexFresnel = vfxTexcoord(i, D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = vfxGlow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == 2.0;
        float3 color = d4SampleWith(tex11, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        // The shape's alpha before the vertex's (Helltide's water reads it), then the
        // vertex alpha, the druid's, and the exposure's lerp from Low to High EV Alpha.
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = T.shaped(i, unlit * T.fresnelAlpha(vertexFresnel));
        float alpha = mat(UseVertexAlpha) > 0.5 ? shaped * i.color0().w : shaped;
        alpha = alpha * (mat(InvertSoftAlpha) > 0.5 ? 0.0 : 1.0);
        alpha = mat(UseAlphaSoftFadeOutDistance) > 0.5 ? 0.0 : alpha;
        float exposure = d4Exposure(tex151, exposureSampler);
        float ev = saturate((min(max(exposure, 0.125), 2.0) - 0.125) * 0.533333361);
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / exposure : glowExposed;

        // Helltide's water: the albedo toward its colour, darkened where the shape is, and
        // the roughness from the shape's alpha toward 0.1.
        float wet = saturate(max(d4HelltideWetness(), d4NamedGlobal(847879739u)));
        bool water = mat(RecolorForHelltideWater) > 0.5;
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = d4HelltideWaterColor();

        D4Surface s;
        s.albedo = water ? ((sea - albedo) + (sea * asfloat(0xBECCCCCCu)) * shaped) * wet + albedo : albedo;
        s.roughness = water ? wet * (0.100000001 - shaped) + shaped : T.roughness(i);
        s.metal = T.metal(i);
        s.ao = 1.0;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        float3 n = M.normal(d4UnpackNormal(d4Sample(tex47, normalUv).xy), unlit);
        n = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
        s.normal = rsqrt(dot(n, n)) * n;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = T.coverage(i, alpha * mat(RemotePlayerAlphaFadeValue));
        return s;
    }
};

/// A simulation form's coverage and finish.
public interface IVfxSimulationForm
{
    static float alpha(D4Interpolants i);
    static float3 albedo(float3 albedo);
    static float roughness();
}

/// `vfx_actor_gBuffer_simulation_lit_pbr`: dithered by the vertex's alpha and the remote
/// player's fade.
public struct VfxSimulationDithered : IVfxSimulationForm
{
    public static float alpha(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        float dithered = i.color1().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(dithered * mat(AlphaBrightnessGlobal));
        return ((dithered * dithered) * alpha) * (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
    }
    public static float3 albedo(float3 albedo) { return albedo; }
    public static float roughness() { return mat(Roughness); }
};

/// Helltide's wetness, 0..1.
float vfxWet() { return saturate(max(d4HelltideWetness(), d4NamedGlobal(847879739u))); }

/// Helltide's water, plainly: the albedo toward its colour by the wetness.
float3 vfxWaterAlbedo(float3 albedo)
{
    return mat(RecolorForHelltideWater) > 0.5 ? (d4HelltideWaterColor() - albedo) * vfxWet() + albedo : albedo;
}

/// ... and the roughness 0.1 by the wetness.
float vfxWaterRoughness(float roughness)
{
    return mat(RecolorForHelltideWater) > 0.5 ? vfxWet() * 0.100000001 : roughness;
}

/// `vfx_actor_blend_simulation_lit_pbr`: the vertex's alpha tested as it is, and Helltide's
/// water.
public struct VfxSimulationBlend : IVfxSimulationForm
{
    public static float alpha(D4Interpolants i) { return i.color1().x; }
    public static float3 albedo(float3 albedo) { return vfxWaterAlbedo(albedo); }
    public static float roughness() { return vfxWaterRoughness(mat(Roughness)); }
};

/// The simulation forms: no maps; two colours lerped by the vertex fresnel, the vertex's
/// view normal, a translucency.
public struct VfxActorSimulation<P : IVfxSimulationForm> : IVfxTranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 vertexFresnel = i.texcoord8();
        float scale = mat(FresnelToggle) > 0.5 ? vertexFresnel.x : 1.0;
        float3 color = (mat(Color2).xyz - mat(Color).xyz) * scale + mat(Color).xyz;
        color = (mat(FakeReflectionUsesAlphaAsMask) > 0.5 ? i.color1().x : 1.0) * color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(mat(Emissive) * d4ActorVfxValues().x, vertexFresnel.y);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / d4Exposure(tex151, exposureSampler) :
                         glowExposed;

        D4Surface s;
        s.albedo = P.albedo(vfxHostileTint(recolored));
        s.roughness = P.roughness();
        s.metal = mat(Metalness);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = P.alpha(i);
        return s;
    }
    public static float translucency() { return mat(Translucency); }
};

/// Map @p base's UV set, or its per-meter set where @p perMeter is on.
float2 vfxRopeUv(D4Interpolants i, float perMeter, int pm, int base)
{
    return perMeter > 0.5 ? vfxPair(i, pm) : vfxPair(i, base);
}

/// A rope's UV distortion (`105`): the map's offset by U and V strengths and the
/// vertex's strength (TEXCOORD7.y).
public interface IVfxRopeDistortion
{
    static float2 offset(D4Interpolants i);
    static float2 move(float2 uv, float2 offset, float strength);
    /// The shape's move, fused.
    static float2 moveFused(float2 uv, float2 offset, float strength);
}

public struct VfxRopeDistortionOff : IVfxRopeDistortion
{
    public static float2 offset(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv; }
    public static float2 moveFused(float2 uv, float2 offset, float strength) { return uv; }
};

public struct VfxRopeDistortionMapped : IVfxRopeDistortion
{
    public static float2 offset(D4Interpolants i)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVUVDistortion1), D4_VFX_PAIR_distortionPM, D4_VFX_PAIR_distortion);
        float2 d = d4SampleWith(tex105, vfxNoiseSampler, uv).xy * 2.0 - 1.0;
        float strength = i.texcoord7().y;
        return float2((d.x * strength) * mat(UVDistortion1UStrength), (mat(UVDistortion1VStrength) * strength) * d.y);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv + offset * strength; }
    public static float2 moveFused(float2 uv, float2 offset, float strength) { return mad(offset, strength, uv); }
};

/// A rope's colour: its map, scaled by the colour fresnel; or (`_colorGradient`
/// permutations) read along a gradient whose U is the shape's alpha, scaled by the
/// colour fresnel, and V the vertex's (TEXCOORD7.z).
public interface IVfxRopeColor
{
    static float3 color<D : IVfxRopeDistortion>(D4Interpolants i, float2 offset, float fresnel, float shaped,
                                                float dissolve);
}

public struct VfxRopeColorMapped : IVfxRopeColor
{
    public static float3 color<D : IVfxRopeDistortion>(D4Interpolants i, float2 offset, float fresnel, float shaped,
                                                       float dissolve)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVColor1), D4_VFX_PAIR_colorPM, D4_VFX_PAIR_color);
        float3 c = d4SampleWith(tex11, vfxNoiseSampler, D.move(uv, offset, mat(UVDistortionColorStrength))).xyz;
        return (fresnel * i.color0().xyz) * c;
    }
};

public struct VfxRopeColorGradient : IVfxRopeColor
{
    public static float3 color<D : IVfxRopeDistortion>(D4Interpolants i, float2 offset, float fresnel, float shaped,
                                                       float dissolve)
    {
        float u = fresnel * ((shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped);
        float2 uv = vfxGradientClamp(float2(u, 1.0 - i.texcoord7().z));
        return d4SampleWith(tex11, vfxNoiseSampler, uv).xyz * i.color0().xyz;
    }
};

/// The rope's fresnel term before its power: 1 - N·V, folded for a double-sided draw.
float vfxRopeFacing(D4Interpolants i)
{
    float3 v = -i.viewPosition();
    v = rsqrt(dot(v, v)) * v;
    v = rsqrt(dot(v, v)) * v;
    float3 n = rsqrt(dot(i.viewNormal(), i.viewNormal())) * i.viewNormal();
    float d = dot(v, n);
    return (1.0 - d) - (abs(d) - d) * (mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0);
}

/// A fresnel by power and slope; by the method, inverted by @p inverse, else 1.
float vfxRopeFresnel(float facing, float power, float slope, float inverse)
{
    float f = saturate(exp2(log2(facing) * power) * slope);
    return mat(ZSwitchRopeOrTrailFresnelMethod) == 2.0 ? inverse * (f * -2.0 + 1.0) + f : 1.0;
}

/// What a form's normal takes from its alpha before the fresnel.
public interface IVfxDissolveNormal
{
    static float3 normal(float3 n, float alpha);
}

public struct VfxNormalPlain : IVfxDissolveNormal
{
    public static float3 normal(float3 n, float alpha) { return n; }
};

/// `_dissolveNormal`: the map's z flattened where the alpha falls toward its edge (Normal
/// Blend Thickness and Sharpness), turned back to the map's length.
public struct VfxNormalDissolve : IVfxDissolveNormal
{
    public static float3 normal(float3 n, float alpha)
    {
        float edge = saturate((mat(AlphaBrightnessGlobal) * alpha - 0.5) / mat(NormalBlendThickness));
        float3 m = float3(n.xy, saturate(exp2(log2(edge) * mat(NormalBlendSharpness))) * n.z);
        return (rsqrt(dot(m, m)) * m) * sqrt((n.y * n.y + n.z * n.z) + n.x * n.x);
    }
};

/// The rope or trail form (`vfx_ropeOrTrail_gbuffer_uber_lit_pbr_pbrTex`, `_dissolveNormal_`):
/// each map on its own or per-meter UV set, a fresnel from the view, the armour dye laid along
/// the shape's alpha, the exposure's alpha and a threshold.
public struct VfxRopeUber<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxRopeColor, M : IVfxDissolveNormal> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 offset = D.offset(i);
        float2 dissolveUv = vfxRopeUv(i, mat(PerMeterUVDissolveMask), D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = d4SampleWith(tex94, vfxNoiseSampler,
                                         D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 noise1Uv = vfxRopeUv(i, mat(PerMeterUVNoise1), D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = d4SampleWith(tex97, vfxNoiseSampler, D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x;
        float2 noise2Uv = vfxRopeUv(i, mat(PerMeterUVNoise2), D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength)));
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = mat(PerMeterUVAlpha1) > 0.5 ? d4SampleWith(tex12, d4Sampler0, shapeUv).x :
                                                    d4SampleWith(tex12, rampSampler, shapeUv).x;
        d4Clip(shape - 0.00100000005);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor),
                                            mat(FresnelInverseColor));
        float amount = (1.0 / mat(AlphaDissolveHarshness) + 1.0) * i.texcoord3().x - 1.0;
        float dissolve = saturate(mat(AlphaDissolveHarshness) *
                                  (amount + saturate(exp2(log2(dissolveMap) * mat(AlphaDissolvePowerMax)))));
        float shaped = saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier));
        float3 color = C.color<D>(i, offset, colorFresnel, shaped, dissolve);

        // Saturation and intensity, the armour dye along the shape's alpha, the damage ramp.
        float luma = d4LumaRec709(color);
        float3 base = saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
        float t = shaped * dissolve;
        uint ramp = uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + 8.5) * 3u;
        float3 dyed;
        if (t > 0.5)
            dyed = (d4DyeRamp(ramp + 2u).xyz - d4DyeRamp(ramp + 1u).xyz) * (t * 2.0 - 1.0) + d4DyeRamp(ramp + 1u).xyz;
        else
            dyed = (d4DyeRamp(ramp + 1u).xyz - d4DyeRamp(ramp).xyz) * (t * 2.0) + d4DyeRamp(ramp).xyz;
        float dyeLuma = d4LumaRec709(dyed);
        float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                        ceil(dyeLuma) + base;
        base = mat(InheritArmorDyeColor) > 0.5 ? tinted : base;
        float3 sv = d4RgbToHsv(base);
        float4 remap = d4SampleWith(tex91, rampSampler, float2(sv.y, sv.z));
        base = mat(EnableDamageRemap) > 0.5 ? (remap.xyz - base) * remap.w + base : base;

        float white1 = (1.0 - noise1) * mat(Noise1AlphaLerpToWhite) + noise1;
        float white2 = (1.0 - noise2) * mat(Noise2AlphaLerpToWhite) + noise2;
        float shapedAlpha = saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(white1, white2)) * dissolve;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = d4Exposure(tex151, exposureSampler);
        float ev = saturate((min(max(exposure, 0.125), 2.0) - 0.125) * 0.533333361);
        alpha = saturate(alpha * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float2 maskUv = vfxRopeUv(i, mat(PerMeterUVEmissive), D4_VFX_PAIR_maskPM, D4_VFX_PAIR_mask);
        float glow = d4Sample(tex86, D.move(maskUv, offset, mat(UVDistortionEmissiveMapStrength))).x * i.texcoord7().x;
        float2 normalUv = vfxRopeUv(i, mat(PerMeterUVNormal), D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        float3 n = M.normal(d4UnpackNormal(d4Sample(tex47, D.move(normalUv, offset, mat(UVDistortionNormal1Strength))).xy),
                            shapedAlpha);
        float2 roughnessUv = vfxRopeUv(i, mat(PerMeterUVRoughness), D4_VFX_PAIR_roughnessPM, D4_VFX_PAIR_roughness);
        float roughness = d4Sample(tex112, D.move(roughnessUv, offset, mat(UVDistortionRoughness1Strength))).x;

        D4Surface s;
        s.albedo = vfxHostileTint(base);
        s.roughness = mat(Roughness) * roughness;
        s.metal = mat(Metalness);
        s.ao = 1.0;
        s.normal = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
        s.emission = mat(RemotePlayerAlphaFadeValue) * (glow / exposure);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};
