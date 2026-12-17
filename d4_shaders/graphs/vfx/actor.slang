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

#include "prelude.slangh"

/// The uber graph's dithered form (`vfx_actor_gBuffer_uber_lit_pbr_pbrTex[_skinEnabled]`).
public struct VfxActorUber<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = vfxGlow(vfxEmissiveMask(i, values), i.texcoord(D4_VFX_FRESNEL).x);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : colorUv;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv).xyz;
        color = (mat(FresnelEmissiveColor).xyz - color) * (mat(FresnelEmissiveColor).w * glow) + color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float alpha = saturate(saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve *
                               mat(AlphaBrightnessGlobal));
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
        s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// The uber graph's alpha-tested forms (`vfx_actor_gbuffer_uber_lit_pbr_alphatest`,
/// `_vertexAnim_skinEnabled`).
public struct VfxActorUberTested<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                 M : IVfxDissolveNormal> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = vfxGlow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        // The shape's alpha before the vertex's (Helltide's water reads it), then the
        // vertex alpha, the druid's, and the exposure's lerp from Low to High EV Alpha.
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = T.shaped(i, unlit * T.fresnelAlpha(vertexFresnel));
        float alpha = matOn(UseVertexAlpha) ? shaped * i.color0().w : shaped;
        alpha = alpha * (matOn(InvertSoftAlpha) ? 0.0 : 1.0);
        alpha = matOn(UseAlphaSoftFadeOutDistance) ? 0.0 : alpha;
        float exposure = viewExposure();
        float ev = exposureLevel(exposure);
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed;

        // Helltide's water: the albedo toward its colour, darkened where the shape is, and
        // the roughness from the shape's alpha toward 0.1.
        float wet = saturate(max(scene::helltideWetness(), scene::namedGlobal(847879739u)));
        bool water = matOn(RecolorForHelltideWater);
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        Surface s;
        s.albedo = water ? ((sea - albedo) + (sea * vfx::kWaterDarken) * shaped) * wet + albedo : albedo;
        s.roughness = water ? wet * (vfx::kWaterRoughness - shaped) + shaped : T.roughness(i);
        s.metal = T.metal(i);
        s.ao = 1.0;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        float3 n = M.normal(unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), unlit);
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
    static float alpha(Interpolants i);
    static float3 albedo(float3 albedo);
    static float roughness();
}

/// `vfx_actor_gBuffer_simulation_lit_pbr`: dithered by the vertex's alpha and the remote
/// player's fade.
public struct VfxSimulationDithered : IVfxSimulationForm
{
    public static float alpha(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        float dithered = i.color1().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(dithered * mat(AlphaBrightnessGlobal));
        return ((dithered * dithered) * alpha) * (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
    }
    public static float3 albedo(float3 albedo) { return albedo; }
    public static float roughness() { return mat(Roughness); }
};

/// `vfx_actor_blend_simulation_lit_pbr`: the vertex's alpha tested as it is, and Helltide's
/// water.
public struct VfxSimulationBlend : IVfxSimulationForm
{
    public static float alpha(Interpolants i) { return i.color1().x; }
    public static float3 albedo(float3 albedo) { return vfxWaterAlbedo(albedo); }
    public static float roughness() { return vfxWaterRoughness(mat(Roughness)); }
};

/// Where the simulation forms put the vertex fresnel: the colours' blend (x).
public struct VfxSimulationLayout
{
    [ForceInline] public static float4 fresnel(Interpolants i) { return i.texcoord8(); }
};

/// The simulation forms: no maps; two colours lerped by the vertex fresnel, the vertex's
/// view normal, a translucency.
public struct VfxActorSimulation<P : IVfxSimulationForm> : IVfxTranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 vertexFresnel = VfxSimulationLayout.fresnel(i);
        float scale = matOn(FresnelToggle) ? vertexFresnel.x : 1.0;
        float3 color = (mat(Color2).xyz - mat(Color).xyz) * scale + mat(Color).xyz;
        color = (matOn(FakeReflectionUsesAlphaAsMask) ? i.color1().x : 1.0) * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(mat(Emissive) * actor::vfxValues().x, vertexFresnel.y);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                         glowExposed;

        Surface s;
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

/// Where a rope keeps its values: its glow (x), its distortion's strength (y) and its colour
/// gradient's V (z).
public struct VfxRopeLayout
{
    [ForceInline] public static float3 values(Interpolants i) { return i.texcoord7().xyz; }
};

/// Map @p base's UV set, or its per-meter set where @p perMeter is on.
float2 vfxRopeUv(Interpolants i, float perMeter, int perMeterSet, int base)
{
    return perMeter > 0.5 ? vfxPair(i, perMeterSet) : vfxPair(i, base);
}

/// A rope's UV distortion (`105`): the map's offset by U and V strengths and the
/// vertex's strength.
public interface IVfxRopeDistortion
{
    static float2 offset(Interpolants i);
    static float2 move(float2 uv, float2 offset, float strength);
    /// The shape's move, fused.
    static float2 moveFused(float2 uv, float2 offset, float strength);
}

public struct VfxRopeDistortionOff : IVfxRopeDistortion
{
    public static float2 offset(Interpolants i) { return float2(0.0, 0.0); }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv; }
    public static float2 moveFused(float2 uv, float2 offset, float strength) { return uv; }
};

public struct VfxRopeDistortionMapped : IVfxRopeDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVUVDistortion1), D4_VFX_PAIR_distortionPM, D4_VFX_PAIR_distortion);
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv).xy);
        float strength = VfxRopeLayout.values(i).y;
        return float2((mapped.x * strength) * mat(UVDistortion1UStrength), (mat(UVDistortion1VStrength) * strength) * mapped.y);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv + offset * strength; }
    public static float2 moveFused(float2 uv, float2 offset, float strength) { return mad(offset, strength, uv); }
};

/// A rope's colour: its map, scaled by the colour fresnel; or (`_colorGradient`
/// permutations) read along a gradient whose U is the shape's alpha, scaled by the
/// colour fresnel, and V the rope's gradient V.
public interface IVfxRopeColor
{
    static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 offset, float fresnel, float shaped,
                                                float dissolve);
}

public struct VfxRopeColorMapped : IVfxRopeColor
{
    public static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 offset, float fresnel, float shaped,
                                                       float dissolve)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVColor1), D4_VFX_PAIR_colorPM, D4_VFX_PAIR_color);
        float3 mapColor = sampleMapWith(vfx::colorMap, vfxNoiseSampler, D.move(uv, offset, mat(UVDistortionColorStrength))).xyz;
        return (fresnel * i.color0().xyz) * mapColor;
    }
};

public struct VfxRopeColorGradient : IVfxRopeColor
{
    public static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 offset, float fresnel, float shaped,
                                                       float dissolve)
    {
        float gradientU = fresnel * ((shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped);
        float2 uv = vfxGradientClamp(float2(gradientU, 1.0 - VfxRopeLayout.values(i).z));
        return sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv).xyz * i.color0().xyz;
    }
};

/// The rope or trail form (`vfx_ropeOrTrail_gbuffer_uber_lit_pbr_pbrTex`, `_dissolveNormal_`):
/// each map on its own or per-meter UV set, a fresnel from the view, the armour dye laid along
/// the shape's alpha, the exposure's alpha and a threshold.
public struct VfxRopeUber<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxRopeColor, M : IVfxDissolveNormal> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 offset = D.offset(i);
        float2 dissolveUv = vfxRopeUv(i, mat(PerMeterUVDissolveMask), D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                         D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 noise1Uv = vfxRopeUv(i, mat(PerMeterUVNoise1), D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x;
        float2 noise2Uv = vfxRopeUv(i, mat(PerMeterUVNoise2), D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength)));
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                                    sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
        portableClip(shape - kShapeCutoff);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor),
                                            mat(FresnelInverseColor));
        float amount = (1.0 / mat(AlphaDissolveHarshness) + 1.0) * VfxLayout.dissolveAmount(i) - 1.0;
        float dissolve = saturate(mat(AlphaDissolveHarshness) *
                                  (amount + saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)))));
        float shaped = saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier));
        float3 color = C.color<D>(i, offset, colorFresnel, shaped, dissolve);

        // Saturation and intensity, the armour dye along the shape's alpha, the damage ramp.
        float luma = lumaRec709(color);
        float3 base = saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
        float dyeT = shaped * dissolve;
        uint ramp = uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + vfx::kDyeRampBase) * 3u;
        float3 dyed;
        if (dyeT > 0.5)
            dyed = (actor::dyeRamp(ramp + 2u).xyz - actor::dyeRamp(ramp + 1u).xyz) * toSigned(dyeT) + actor::dyeRamp(ramp + 1u).xyz;
        else
            dyed = (actor::dyeRamp(ramp + 1u).xyz - actor::dyeRamp(ramp).xyz) * (dyeT * 2.0) + actor::dyeRamp(ramp).xyz;
        float dyeLuma = lumaRec709(dyed);
        float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                        ceil(dyeLuma) + base;
        base = matOn(InheritArmorDyeColor) ? tinted : base;
        float3 baseHsv = rgbToHsv(base);
        float4 remap = sampleMapWith(vfx::damageRampMap, rampSampler, float2(baseHsv.y, baseHsv.z));
        base = matOn(EnableDamageRemap) ? (remap.xyz - base) * remap.w + base : base;

        float white1 = (1.0 - noise1) * mat(Noise1AlphaLerpToWhite) + noise1;
        float white2 = (1.0 - noise2) * mat(Noise2AlphaLerpToWhite) + noise2;
        float shapedAlpha = saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(white1, white2)) * dissolve;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = viewExposure();
        float ev = exposureLevel(exposure);
        alpha = saturate(alpha * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float2 maskUv = vfxRopeUv(i, mat(PerMeterUVEmissive), D4_VFX_PAIR_maskPM, D4_VFX_PAIR_mask);
        float glow = sampleMap(emissiveMaskMap, D.move(maskUv, offset, mat(UVDistortionEmissiveMapStrength))).x * VfxRopeLayout.values(i).x;
        float2 normalUv = vfxRopeUv(i, mat(PerMeterUVNormal), D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        float3 n = M.normal(unpackNormal(sampleMap(vfx::normalMap, D.move(normalUv, offset, mat(UVDistortionNormal1Strength))).xy),
                            shapedAlpha);
        float2 roughnessUv = vfxRopeUv(i, mat(PerMeterUVRoughness), D4_VFX_PAIR_roughnessPM, D4_VFX_PAIR_roughness);
        float roughness = sampleMap(vfx::roughnessMap, D.move(roughnessUv, offset, mat(UVDistortionRoughness1Strength))).x;

        Surface s;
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
