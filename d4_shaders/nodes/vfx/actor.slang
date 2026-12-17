// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the VFX graphs share (graphs/vfx/): the packed UV sets, where an effect's values come
// from, its distortion, noises, dissolve, shape, recolour, glow and Helltide's water, and the
// policies the uber graphs are generic over.

#include "prelude.slangh"

namespace diablo4::vfx
{
/// Helltide's water darkens the albedo by 0.4 of the sea's colour where the shape is
/// (-0.4 by its bits), and takes the roughness toward 0.1.
public static const float kWaterDarken = asfloat(0xBECCCCCCu);
public static const float kWaterRoughness = 0.1;
/// The armour dye's ramps 8 and 9: VFX Dye Gradient, 0..1, rounded onto them.
public static const float kDyeRampBase = 8.5;
/// The colour gradient's margin: half of 1 + 4 mip texels.
static const float kGradientMipTexels = 4.0;
/// A hostile player's tint: their value scales the colour's from a quarter up, and
/// the saturation is held over 0.6 less 0.6 of the value.
static const float kHostileValueScale = 0.75;
static const float kHostileValueFloor = 0.25;
static const float kHostileSaturation = 0.6;

/// The goop rope's tube (graphs/vfx/goop.slang, spelled again in hollow_tendrils.slang):
/// the rim's noise pulled to 0.5 at the slice's sides by sin⁵, the deform's floor 5 taper²,
/// the rim's slope (pi / 128 by 4 / pi of the span), the spin a quarter turn on, the
/// detail turned up by (1 - rim)³, the surface glow 10 map³, the fresnel faded by
/// (1 - depth)⁵ and the body's power 1.5 the length mask's.
public static const float kTubeSidesPower = 5.0;
public static const float kTubeTaperDeform = 5.0;
public static const float kTubeSlope = 0.024543693;
public static const float kTubeSlopeSpan = 1.2732395;
public static const float kTubeQuarterTurn = 0.25;
public static const float kTubeDetailUpPower = 3.0;
public static const float kTubeGlowPower = 3.0;
public static const float kTubeGlowScale = 10.0;
public static const float kTubeDepthFresnelPower = 5.0;
public static const float kTubeBodyPower = 1.5;
} // namespace diablo4::vfx

/// UV set @p pairIndex of the packed list.
[ForceInline]
float2 vfxPair(Interpolants i, int pairIndex)
{
    float4 packed = i.texcoord(8 + pairIndex / 2);
    return (pairIndex & 1) != 0 ? packed.zw : packed.xy;
}

/// The places every effect program shares: the vertex's dissolve value, and a rigid
/// effect's values (IVfxActor.values).
public struct VfxLayout
{
    [ForceInline] public static float dissolveAmount(Interpolants i) { return i.texcoord3().x; }
    [ForceInline] public static float3 rigidValues(Interpolants i) { return i.texcoord7().xyz; }
};

/// Where an effect's per-actor values come from, and whether it inherits the armour's dye.
public interface IVfxActor
{
    /// The emissive mask's scale (x), the UV distortion's strength (y), the colour
    /// gradient V's scale (z).
    static float3 values(Interpolants i);
    /// The UV offset of distortion map value @p mapValue (-1..1).
    static float2 distortion(float3 values, float2 mapValue);
    static float3 dye(float3 color);
}

/// A rigid effect: the values ride TEXCOORD7; no dye.
public struct VfxActorVertex : IVfxActor
{
    public static float3 values(Interpolants i) { return VfxLayout.rigidValues(i); }
    public static float2 distortion(float3 values, float2 mapValue)
    {
        return float2(((mapValue.x * values.y) * mat(UVDistortion1UStrength)) * mat(UVDistortionGlobalStrength),
                      ((mat(UVDistortion1VStrength) * values.y) * mapValue.y) * mat(UVDistortionGlobalStrength));
    }
    public static float3 dye(float3 color) { return color; }
};

/// A skinned effect (`_skinEnabled`): the actor's values, and the armour dye's ramp
/// (8 or 9, by VFX Dye Gradient) laid along the colour's luma.
public struct VfxActorSkinned : IVfxActor
{
    public static float3 values(Interpolants i) { return actor::vfxValues(); }
    public static float2 distortion(float3 values, float2 mapValue)
    {
        return float2(((mat(UVDistortion1UStrength) * mapValue.x) * mat(UVDistortionGlobalStrength)) * values.y,
                      ((mapValue.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength)) * values.y);
    }
    public static float3 dye(float3 color)
    {
        float luma = lumaRec709(color);
        uint ramp = uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + vfx::kDyeRampBase) * 3u;
        float rampT = luma * 2.0;
        float3 dyed;
        if (luma > 0.5)
            dyed = (actor::dyeRamp(ramp + 2u).xyz - actor::dyeRamp(ramp + 1u).xyz) * (rampT - 1.0) + actor::dyeRamp(ramp + 1u).xyz;
        else
            dyed = (actor::dyeRamp(ramp + 1u).xyz - actor::dyeRamp(ramp).xyz) * rampT + actor::dyeRamp(ramp).xyz;
        float dyedLuma = lumaRec709(dyed);
        float3 tinted = ((dyedLuma - color) + mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyedLuma)) *
                        ceil(dyedLuma) + color;
        return matOn(InheritArmorDyeColorNonStatic) ? tinted : color;
    }
};

/// The UV distortion (`105`, and `106` in `_vertexAnim`): a map's offset, moving the
/// dissolve, noise, shape, colour and normal sets each by its own strength.
public interface IVfxDistortion
{
    static float2 offset<A : IVfxActor>(Interpolants i, float3 values);
    static float2 move(float2 uv, float2 offset, float strength);
}

public struct VfxDistortionOff : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(Interpolants i, float3 values) { return float2(0.0, 0.0); }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv; }
};

/// A distortion map, -1..1, by U and V strengths.
public struct VfxDistortionMapped : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(Interpolants i, float3 values)
    {
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy);
        return A.distortion(values, mapped);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// Two distortion maps (`_vertexAnim`), each by its own U and V strengths, summed.
public struct VfxDistortionTwoMaps : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(Interpolants i, float3 values)
    {
        float2 map2 = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion2)).xy);
        float2 map1 = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy);
        float2 sum = float2(mat(UVDistortion1UStrength) * map1.x + mat(UVDistortion2UStrength) * map2.x,
                            mat(UVDistortion1VStrength) * map1.y + mat(UVDistortion2VStrength) * map2.y);
        return (mat(UVDistortionGlobalStrength) * values.y) * sum;
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// The alpha noise: noise 1 alone, or noise 1 and 2 (`98`) blended by Noise Uber Blend Mode.
public interface IVfxNoise
{
    static float second<D : IVfxDistortion>(Interpolants i, float2 offset);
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
    float secondWeighted = second * mat(Noise2AlphaMultiply);
    float mode = mat(NoiseUberBlendMode);
    if (mode == NoiseBlend.Add)
        return weighted + secondWeighted;
    if (mode == NoiseBlend.Subtract)
        return weighted - secondWeighted;
    if (mode == NoiseBlend.Overlay)
        return overlay;
    return (first * second) * mat(AlphaNoiseMultiplier);
}

public struct VfxNoiseOne : IVfxNoise
{
    public static float second<D : IVfxDistortion>(Interpolants i, float2 offset) { return 0.0; }
    public static float sample(float2 uv) { return 0.0; }
    public static float shape(float first, float second) { return first; }
    public static float alpha(float first, float second) { return saturate(first); }
};

public struct VfxNoiseTwo : IVfxNoise
{
    public static float second<D : IVfxDistortion>(Interpolants i, float2 offset)
    {
        return sample(D.move(vfxPair(i, D4_VFX_PAIR_noise2), offset, mat(UVDistortionNoise2Strength)));
    }
    public static float sample(float2 uv) { return sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, uv).x; }
    public static float shape(float first, float second) { return saturate(vfxNoiseBlend(first, second)); }
    public static float alpha(float first, float second) { return saturate(vfxNoiseBlend(first, second)); }
};

/// The dissolve's keep, 0..1: the dissolve value against the dissolve map raised to a
/// power, sharpened by the harshness.
float vfxDissolve(Interpolants i, float dissolveMap)
{
    float amount = (mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * (matOn(InvertSoftAlpha2) ? 0.0 : 1.0);
    float ramp = amount * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0;
    return saturate(mat(AlphaDissolveHarshness) * (ramp + saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)))));
}

/// A point of the colour gradient kept half a texel (at its mip) inside the map.
float2 vfxGradientClamp(float2 uv)
{
    uint w, h;
    vfx::colorMap.GetDimensions(w, h);
    float2 size = float2(float(int(w)), float(int(h)));
    float2 dx = ddxCoarse(uv) * size, dy = ddyCoarse(uv) * size;
    float mip = max(0.0, log2(max(dot(dx, dx), dot(dy, dy))) * 0.5);
    float2 margin = (mad(mip, vfx::kGradientMipTexels, 1.0) * 0.5) * (1.0 / size);
    return min(1.0 - margin, max(margin, uv));
}

/// The colour's recolour: hue shift, saturation, intensity, the armour dye and the damage
/// ramp.
float3 vfxRecolor<A : IVfxActor>(float3 color)
{
    float3 hsv = rgbToHsv(color);
    float3 rgb = hsvToRgb(float3(frac(hsv.x + mat(HSVHueShift)), hsv.y, hsv.z));
    float luma = lumaRec709(rgb);
    float3 base = saturate(saturate((rgb - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
    base = A.dye(base);
    float3 baseHsv = rgbToHsv(base);
    float4 remap = sampleMapWith(vfx::damageRampMap, rampSampler, float2(baseHsv.y, baseHsv.z));
    return matOn(EnableDamageRemap) ? (remap.xyz - base) * remap.w + base : base;
}

/// A hostile player's tint: hue toward their colour, saturation held between the
/// colour's own and theirs, value scaled by theirs.
float3 vfxHostileTint(float3 color)
{
    float3 hsv = rgbToHsv(color);
    float3 enemy = rgbToHsv(scene::hostileColor());
    float pvp = actor::pvpTint();
    float value = pvp * ((enemy.z * vfx::kHostileValueScale + vfx::kHostileValueFloor) * hsv.z - hsv.z) + hsv.z;
    float saturation = (min(max(vfx::kHostileSaturation - hsv.z * vfx::kHostileSaturation, hsv.y), enemy.y) - hsv.y) * pvp + hsv.y;
    float hue = pvp * (enemy.x - hsv.x) + hsv.x;
    return hsvToRgb(float3(hue, saturation, value));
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

VfxShape vfxShape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
    portableClip(v.shape - kShapeCutoff);

    v.dissolve = vfxDissolve(i, dissolveMap);
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float under = 1.0 - mat(ColorGradientV) * values.z;
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
    return v;
}

/// The emissive mask, scaled by the actor's value.
float vfxEmissiveMask(Interpolants i, float3 values)
{
    return sampleMap(emissiveMaskMap, vfxPair(i, D4_VFX_PAIR_mask)).x * values.x;
}

/// The emissive fresnel: the vertex's, plus an offset, blended with the mask.
float vfxGlow(float mask, float vertexFresnel)
{
    float fresnel = mat(FresnelAddEmissive) + vertexFresnel;
    float blended = mat(FresnelEmissiveBlendMode) == FresnelBlend.Multiply ? fresnel * mask
                  : mat(FresnelEmissiveBlendMode) == FresnelBlend.Add ? fresnel + mask
                  : 0.0;
    return mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.None ? mask
         : mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.Fresnel ? blended
         : 0.0;
}

/// The alphas of noise 1 and 2, each lerped toward white.
float vfxAlphaNoise<N : IVfxNoise>(VfxShape shape)
{
    float white1 = (1.0 - shape.noise1) * mat(Noise1AlphaLerpToWhite) + shape.noise1;
    float white2 = (1.0 - shape.noise2) * mat(Noise2AlphaLerpToWhite) + shape.noise2;
    return N.alpha(white1, white2);
}

/// What the alpha-tested forms take from the vertex fresnel, and their roughness and metal.
public interface IVfxTestedForm
{
    /// The fresnel's scales of the gradient's U (x) and of the colour (y).
    static float2 fresnelColor(float4 fresnel) { return float2(1.0, 1.0); }
    static float fresnelAlpha(float4 fresnel);
    static float fresnelEmissive(float4 fresnel) { return fresnel.y; }
    static float roughness(Interpolants i);
    static float metal(Interpolants i);
    /// The shape's alpha the vertex alpha and Helltide's water read.
    static float shaped(Interpolants i, float shaped) { return shaped; }
    /// The coverage out of the faded alpha.
    static float coverage(Interpolants i, float alpha) { return alpha; }
}

/// `_alphatest`: the fresnel's alpha (x) and emissive (y); roughness and metal maps.
public struct VfxFormAlphaTest : IVfxTestedForm
{
    public static float fresnelAlpha(float4 fresnel) { return mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : fresnel.x; }
    public static float roughness(Interpolants i) { return sampleMap(vfx::roughnessMap, vfxPair(i, D4_VFX_PAIR_roughness)).x; }
    public static float metal(Interpolants i) { return sampleMap(vfx::metalMap, vfxPair(i, D4_VFX_PAIR_metal)).x; }
};

/// `vfx_actor_gbuff_dithered_uber_lit_pbr`: `_alphatest`'s fresnel, the shape's alpha
/// dithered; the material's roughness and metalness.
public struct VfxFormShapeDithered : IVfxTestedForm
{
    public static float fresnelAlpha(float4 fresnel) { return VfxFormAlphaTest.fresnelAlpha(fresnel); }
    public static float roughness(Interpolants i) { return mat(Roughness); }
    public static float metal(Interpolants i) { return mat(Metalness); }
    public override static float shaped(Interpolants i, float shaped)
    {
        return shaped >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
    }
};

/// `vfx_actor_gbuffer_uber_lit_dithered`: `_alphatest`'s, its coverage dithered.
public struct VfxFormDithered : IVfxTestedForm
{
    public static float fresnelAlpha(float4 fresnel) { return VfxFormAlphaTest.fresnelAlpha(fresnel); }
    public static float roughness(Interpolants i) { return VfxFormAlphaTest.roughness(i); }
    public static float metal(Interpolants i) { return VfxFormAlphaTest.metal(i); }
    public override static float coverage(Interpolants i, float alpha)
    {
        return alpha >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
    }
};

/// `_vertexAnim`: the fresnel's gradient and colour scales (x, y) where Fresnel Toggle is
/// on, its alpha (z) and emissive (w); the material's roughness and metal.
public struct VfxFormVertexAnim : IVfxTestedForm
{
    public override static float2 fresnelColor(float4 fresnel) { return matOn(FresnelToggle) ? fresnel.xy : float2(1.0, 1.0); }
    public static float fresnelAlpha(float4 fresnel) { return mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : fresnel.z; }
    public override static float fresnelEmissive(float4 fresnel) { return fresnel.w; }
    public static float roughness(Interpolants i) { return mat(Roughness); }
    public static float metal(Interpolants i) { return mat(MultiMatMetallic00); }
};

/// Helltide's wetness, 0..1.
float vfxWet() { return saturate(max(scene::helltideWetness(), scene::namedGlobal(847879739u))); }

/// Helltide's water, plainly: the albedo toward its colour by the wetness.
float3 vfxWaterAlbedo(float3 albedo)
{
    return matOn(RecolorForHelltideWater) ? (scene::helltideWaterColor() - albedo) * vfxWet() + albedo : albedo;
}

/// ... and the roughness 0.1 by the wetness.
float vfxWaterRoughness(float roughness)
{
    return matOn(RecolorForHelltideWater) ? vfxWet() * vfx::kWaterRoughness : roughness;
}

/// The rope's fresnel term before its power: 1 - N·V, folded for a double-sided draw.
float vfxRopeFacing(Interpolants i)
{
    float3 v = -i.viewPosition();
    v = rsqrt(dot(v, v)) * v;
    v = rsqrt(dot(v, v)) * v;
    float3 n = rsqrt(dot(i.viewNormal(), i.viewNormal())) * i.viewNormal();
    float nDotV = dot(v, n);
    return (1.0 - nDotV) - (abs(nDotV) - nDotV) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
}

/// A fresnel by power and slope; by the method, inverted by @p inverse, else 1.
float vfxRopeFresnel(float facing, float power, float slope, float inverse)
{
    float fresnel = saturate(powExp2(facing, power) * slope);
    return mat(ZSwitchRopeOrTrailFresnelMethod) == FresnelMethod.Fresnel ? invertBy(fresnel, inverse) : 1.0;
}

/// What a form's normal takes from its alpha before the fresnel.
public interface IVfxDissolveNormal
{
    static float3 normal(float3 normal, float alpha);
}

public struct VfxNormalPlain : IVfxDissolveNormal
{
    public static float3 normal(float3 normal, float alpha) { return normal; }
};

/// `_dissolveNormal`: the map's z flattened where the alpha falls toward its edge (Normal
/// Blend Thickness and Sharpness), turned back to the map's length.
public struct VfxNormalDissolve : IVfxDissolveNormal
{
    public static float3 normal(float3 normal, float alpha)
    {
        float edge = saturate((mat(AlphaBrightnessGlobal) * alpha - 0.5) / mat(NormalBlendThickness));
        float3 flattened = float3(normal.xy, saturate(powExp2(edge, mat(NormalBlendSharpness))) * normal.z);
        return (rsqrt(dot(flattened, flattened)) * flattened) * sqrt((normal.y * normal.y + normal.z * normal.z) + normal.x * normal.x);
    }
};

/// The tangent-space normal scaled by Normal Intensity about +z, then normalised.
float3 vfxNormalIntensity(float3 normal)
{
    float3 m = float3(normal.x * mat(NormalIntensity), normal.y * mat(NormalIntensity), (normal.z - 1.0) * mat(NormalIntensity) + 1.0);
    return rsqrt(dot(m, m)) * m;
}

/// The dithered forms' tail (VfxActorUber's): the PBR maps, the emission and the dithered alpha.
Surface vfxPbrTexSurface<D : IVfxDistortion>(Interpolants i, float2 offset, float3 recolored, float alpha, float glow)
{
    float threshold = ditherThreshold(i.position().xy);
    float glowExposed = mat(EmissiveMultiplier) * glow;
    float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                     glowExposed;

    Surface s;
    s.albedo = vfxHostileTint(recolored);
    s.roughness = sampleMap(vfx::roughnessMap, vfxPair(i, D4_VFX_PAIR_roughness)).x;
    s.metal = sampleMap(vfx::metalMap, vfxPair(i, D4_VFX_PAIR_metal)).x;
    s.ao = sampleMap(vfx::aoMap, vfxPair(i, D4_VFX_PAIR_ao)).x;
    float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
    s.normal = unpackNormal(sampleMap(vfx::normalMap, normalUv).xy);
    s.emission = emission * mat(RemotePlayerAlphaFadeValue);
    s.coverage = 1.0;
    s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) * (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
    return s;
}

/// Where a form's roughness and metal come from.
public interface IVfxPbrSource
{
    static float roughness(Interpolants i);
    static float metal(Interpolants i);
}

public struct VfxPbrMapped : IVfxPbrSource
{
    public static float roughness(Interpolants i) { return sampleMap(vfx::roughnessMap, vfxPair(i, D4_VFX_PAIR_roughness)).x; }
    public static float metal(Interpolants i) { return sampleMap(vfx::metalMap, vfxPair(i, D4_VFX_PAIR_metal)).x; }
};

public struct VfxPbrConstant : IVfxPbrSource
{
    public static float roughness(Interpolants i) { return mat(Roughness); }
    public static float metal(Interpolants i) { return mat(MultiMatMetallic00); }
};

/// The tested forms' tail from the dissolve @p d: the alpha (the vertex's, the switches',
/// the druid's and the exposure's, then the threshold), the glow over the exposure,
/// Helltide's water by the dissolve, and the normal map's intensity.
Surface vfxDissolvedSurface(Interpolants i, float3 recolored, float d, float glow, float rough, float metalness,
                            float occlusion, float3 n)
{
    float alpha = matOn(UseVertexAlpha) ? d * i.color0().w : d;
    alpha = alpha * (matOn(InvertSoftAlpha) ? 0.0 : 1.0);
    alpha = matOn(UseAlphaSoftFadeOutDistance) ? 0.0 : alpha;
    float exposure = viewExposure();
    float ev = exposureLevel(exposure);
    alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
    alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
    alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

    float glowExposed = glow * mat(EmissiveMultiplier);
    float emission = matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed;

    float wet = vfxWet();
    bool water = matOn(RecolorForHelltideWater);
    float3 albedo = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();

    Surface s;
    s.albedo = water ? ((sea - albedo) + (sea * vfx::kWaterDarken) * d) * wet + albedo : albedo;
    s.roughness = water ? wet * (vfx::kWaterRoughness - d) + d : rough;
    s.metal = metalness;
    s.ao = occlusion;
    n = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
    s.normal = rsqrt(dot(n, n)) * n;
    s.emission = emission * mat(RemotePlayerAlphaFadeValue);
    s.coverage = 1.0;
    s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
    return s;
}
