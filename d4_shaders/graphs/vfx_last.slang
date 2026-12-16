// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root 3's last effect shaders (P32), on graphs/vfx_actor.slang's nodes: each spells its
// own graph in the game's order.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// The UV sets' places, as graphs/vfx_actor.slang takes them (a set the slot lacks reads 0).
#ifndef D4_VFX_PAIR_dissolve
#define D4_VFX_PAIR_dissolve 0
#endif
#ifndef D4_VFX_PAIR_colorMask
#define D4_VFX_PAIR_colorMask 0
#endif
#ifndef D4_VFX_PAIR_color
#define D4_VFX_PAIR_color 0
#endif
#ifndef D4_VFX_FRESNEL
#define D4_VFX_FRESNEL 14
#endif
#ifndef D4_VFX_PAIR_noise1
#define D4_VFX_PAIR_noise1 0
#endif
#ifndef D4_VFX_PAIR_shape
#define D4_VFX_PAIR_shape 0
#endif
#ifndef D4_VFX_PAIR_shapeAlt
#define D4_VFX_PAIR_shapeAlt 0
#endif
#ifndef D4_VFX_PAIR_normal
#define D4_VFX_PAIR_normal 0
#endif
#ifndef D4_VFX_PAIR_roughness
#define D4_VFX_PAIR_roughness 0
#endif
#ifndef D4_VFX_PAIR_metal
#define D4_VFX_PAIR_metal 0
#endif
#ifndef D4_VFX_PAIR_mask
#define D4_VFX_PAIR_mask 0
#endif

/// `vfx_actor_gbuffer_unique_lit_pbr_dissolveByTexture`: a flat colour, a shape cut by the
/// dissolve, each nudged by a constant (Value), the vertex fresnel's alpha (TEXCOORD10.x) and
/// emissive (y) over the vertex's mask (TEXCOORD7.x), and a constant normal.
public struct VfxDissolveByTexture : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 color = mat(Color).xyz;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float2 dissolveUv = mat(Value) * mat(UVDistortionDissolveStrength) + i.texcoord9().xy;
        float dissolve = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, dissolveUv).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? i.texcoord8().zw : i.texcoord8().xy;
        shapeUv = shapeUv + mat(UVDistortionShapeStrength) * mat(Value);
        float shape = tex12.SampleBias(vfxShapeSampler, shapeUv, gStatic[107].w - 2.0).x;
        portableClip(shape - kShapeCutoff);

        float4 vertexFresnel = i.texcoord10();
        float dissolved = (dissolve * shape) * (mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.x);
        float glow = vfxGlow(i.texcoord7().x, vertexFresnel.y);
        Surface s = vfxDissolvedSurface(i, recolored, dissolved, glow, mat(Roughness), mat(Metalness), 1.0,
                                          float3(0.0, 0.0, 1.0));
        // The graph's normal is a constant, its x and y scaled by Normal Intensity.
        float strength = mat(NormalIntensity) * 0.219520003;
        float3 n = float3(strength, strength, 1.0);
        s.normal = rsqrt(dot(n, n)) * n;
        return s;
    }
};

/// `vfx_actor_unique_dreg_caster_tick_vertexAnimated`: an albedo map darkened under its
/// emissive mask, the armour dye, PBR maps, Helltide's water by the map's alpha; no alpha.
public struct VfxDregCasterTick : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 maskUv = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord8().xy : i.texcoord7().xy;
        float mask = sampleMap(tex86, maskUv).x;
        float4 base = sampleMap(albedo, i.texcoord9().zw);
        float3 color = base.xyz * (1.0 - mask * 0.800000012);
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glowExposed = vfxGlow(mask, i.texcoord12().x) * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
                         glowExposed;

        float wet = vfxWet();
        bool water = mat(RecolorForHelltideWater) > 0.5;
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        float mapped = sampleMap(roughness, i.texcoord7().xy).x;

        Surface s;
        s.albedo = water ? ((sea - tinted) + (sea * asfloat(0xBECCCCCCu)) * base.w) * wet + tinted : tinted;
        s.roughness = water ? wet * (0.100000001 - base.w) + base.w : mapped;
        s.metal = sampleMap(metal, i.texcoord9().xy).x;
        s.ao = sampleMap(ao, i.texcoord10().zw).x;
        s.normal = vfxNormalIntensity(unpackNormal(sampleMap(normal, i.texcoord11().xy).xy));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `vfx_actor_gbuffer_simple_lit_pbr_pbrTex_skinEnabled`: the uber's dithered form with no shape
/// or noise; the colour gradient's U is the dissolve, by Color Dissolve Influence.
public struct VfxSimplePbrTex : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float dissolve = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        float colorMask = sampleMap(tex93, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = vfxGradientClamp(float2(mat(ColorDissolveInfluence) * dissolve,
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));
        float2 colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : vfxPair(i, D4_VFX_PAIR_color);
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, colorUv).xyz;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(vfxEmissiveMask(i, values), i.texcoord(D4_VFX_FRESNEL).x);
        return vfxPbrTexSurface<VfxDistortionOff>(i, float2(0.0, 0.0), recolored,
                                                  saturate(mat(AlphaBrightnessGlobal) * dissolve), glow);
    }
};

/// `vfx_actor_unique_batPlume`: a colour map, the shape cut by the dissolve, the tested tail;
/// the glow is the emissive mask alone, by the actor's value.
public struct VfxBatPlume : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, i.texcoord11().xy).xyz;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float dissolve = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, i.texcoord12().zw).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? i.texcoord12().xy : i.texcoord11().zw;
        float shape = tex12.SampleBias(vfxShapeSampler, shapeUv, gStatic[107].w - 2.0).x;
        portableClip(shape - kShapeCutoff);
        float glow = sampleMap(tex86, i.texcoord10().zw).x * actor::vfxValues().x;
        return vfxDissolvedSurface(i, recolored, dissolve * shape, glow, sampleMap(tex112, i.texcoord7().xy).x,
                                   sampleMap(tex116, i.texcoord10().xy).x, sampleMap(ao, i.texcoord9().zw).x,
                                   unpackNormal(sampleMap(tex47, i.texcoord9().xy).xy));
    }
};

/// The tested forms' alpha from @p dissolved, as vfxDissolvedSurface takes it: the vertex's, the
/// switches', the druid's and the exposure's, then the threshold.
float vfxTestedAlpha(Interpolants i, float dissolved)
{
    float alpha = mat(UseVertexAlpha) > 0.5 ? dissolved * i.color0().w : dissolved;
    alpha = alpha * (mat(InvertSoftAlpha) > 0.5 ? 0.0 : 1.0);
    alpha = mat(UseAlphaSoftFadeOutDistance) > 0.5 ? 0.0 : alpha;
    float exposure = readExposure(tex151, exposureSampler);
    float ev = exposureLevel(exposure);
    alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
    alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
    return (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
}

/// `vfx_actor_gBuffer_uber_lit_pbr_heightmask_skinEnabled`: the `_unique_` form's colour and
/// vertex fresnel over the tested tail, whose alpha is the pixel's height in the object
/// (CBCommon 54, world to object's z) over half the bounds' (CBAppearance 8, 9) less Height
/// Cutoff; then the fresnel's alpha and the vertex's dither.
public struct VfxHeightMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 vertexFresnel = i.texcoord11();
        float scale = mat(FresnelToggle) > 0.5 ? vertexFresnel.x : 1.0;
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, i.texcoord9().xy).xyz * scale;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float3 world = worldPosition(i);
        float4 toZ = gCommon[54];
        float z = mad(toZ.z, world.z, mad(toZ.y, world.y, toZ.x * world.x)) + toZ.w;
        float height = ((z / ((actor::boundsMax().z - actor::boundsMin().z) * 0.5)) * 0.5 + 0.5) - mat(HeightCutoff);

        float glow = vfxGlow(sampleMap(tex86, i.texcoord10().xy).x * actor::vfxValues().x, vertexFresnel.y);
        Surface s = vfxDissolvedSurface(i, recolored, height, glow, sampleMap(tex112, i.texcoord8().zw).x,
                                          sampleMap(tex116, i.texcoord9().zw).x, 1.0,
                                          unpackNormal(sampleMap(tex47, i.texcoord8().xy).xy));
        float threshold = ditherThreshold(i.position().xy);
        float fresnelAlpha = saturate((mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.z) *
                                      mat(AlphaBrightnessGlobal));
        float alpha = ((vfxTestedAlpha(i, height) * fresnelAlpha) * (i.color1().x >= threshold ? 1.0 : 0.0)) *
                      mat(RemotePlayerAlphaFadeValue);
        s.alpha = alpha * (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// `_Lip`'s border, 0..1: the vertex's V (TEXCOORD7.y) from its far end, moved by the dissolve's
/// distortion, past Border V Offset.
float vfxLipBorder(Interpolants i, float2 offset)
{
    float v = i.texcoord7().y;
    float moved = ((1.0 - v) - ((v * 10.0) * mat(BorderDistortionVStrenght)) * (mat(UVDistortionDissolveStrength) * offset.y)) -
                  mat(BorderVOffset);
    return saturate(moved / max(1.0 - mat(BorderVOffset), 0.00999999978));
}

/// vfxDissolve held to the border: none outside it, and the rest of the border's square
/// within it.
float vfxLipDissolve(Interpolants i, float border, float dissolveMap)
{
    float amount = (mat(AlphaDissolve) * i.texcoord3().x) * (mat(InvertSoftAlpha2) > 0.5 ? 0.0 : 1.0);
    float ramp = amount * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0;
    float rest = 1.0 - border;
    return saturate(ceil(border) * (mat(AlphaDissolveHarshness) *
                                    (ramp + saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)))) +
                                    (rest * rest) * i.texcoord3().x));
}

/// vfxShape with the dissolve given.
VfxShape vfxShapeDissolved<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset,
                                                               float dissolve)
{
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(tex97, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = tex12.SampleBias(vfxShapeSampler, shapeUv, gStatic[107].w - 2.0).x;
    portableClip(v.shape - kShapeCutoff);

    v.dissolve = dissolve;
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    float colorMask = sampleMap(tex93, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float under = 1.0 - mat(ColorGradientV) * values.z;
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
    return v;
}

/// `vfx_actor_gbuffer_uber_lit_pbr_dissolveNormal_Lip`: VfxActorUberTested's `_dissolveNormal`
/// form dissolved from a border (vfxLipBorder), its normal turned about U by up to a quarter
/// turn outside the border's Border Thickness.
public struct VfxActorUberLip<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float border = vfxLipBorder(i, offset);
        float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float dissolve = vfxLipDissolve(i, border, sampleMapWith(tex94, vfxNoiseSampler, dissolveUv).x);
        VfxShape v = vfxShapeDissolved<N, D>(i, values, offset, dissolve);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = vfxGlow(vfxEmissiveMask(i, values), VfxFormAlphaTest.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : colorUv).xyz;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * VfxFormAlphaTest.fresnelAlpha(vertexFresnel);
        float alpha = mat(UseVertexAlpha) > 0.5 ? shaped * i.color0().w : shaped;
        alpha = alpha * (mat(InvertSoftAlpha) > 0.5 ? 0.0 : 1.0);
        alpha = mat(UseAlphaSoftFadeOutDistance) > 0.5 ? 0.0 : alpha;
        float exposure = readExposure(tex151, exposureSampler);
        float ev = exposureLevel(exposure);
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / exposure : glowExposed;

        float wet = vfxWet();
        bool water = mat(RecolorForHelltideWater) > 0.5;
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        Surface s;
        s.albedo = water ? ((sea - albedo) + (sea * asfloat(0xBECCCCCCu)) * shaped) * wet + albedo : albedo;
        s.roughness = water ? wet * (0.100000001 - shaped) + shaped : VfxFormAlphaTest.roughness(i);
        s.metal = VfxFormAlphaTest.metal(i);
        s.ao = 1.0;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        float3 n = VfxNormalDissolve.normal(unpackNormal(sampleMap(tex47, normalUv).xy), unlit);
        n = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
        n = rsqrt(dot(n, n)) * n;
        // -1.5708 by its bits.
        float angle = (1.0 - saturate((30.0 - mat(BorderThickness) * 29.0) * border)) * asfloat(0xBFC90FF9u);
        float cosA = cos(angle), sinA = sin(angle);
        s.normal = float3(n.x, mad(n.z, sinA, mad(n.y, cosA, 0.0)), mad(n.z, cosA, mad(n.y, -sinA, 0.0)));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};

/// `vfx_hatred_trail`: VfxRopeUber's gradient form with one noise, whose noise, second dissolve
/// and normal move by the distortion only where a noise mask is (97 over CBMatTex slot 2 of
/// TEXCOORD7.xy, fading along the trail's V, TEXCOORD7.y). A tip map (108) raises the shape's
/// alpha and tints the colour toward Hatred Trail Tip Color near the tip. TEXCOORD8 holds the
/// glow (x), the distortion's strength (y) and the gradient's V (z).
public struct VfxHatredTrail : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 trail = i.texcoord8();
        float2 distortionUv = mat(PerMeterUVUVDistortion1) > 0.5 ? i.texcoord12().xy : i.texcoord11().zw;
        float2 distort = sampleMapWith(tex105, vfxNoiseSampler, distortionUv).xy * 2.0 - 1.0;
        float2 offset = float2((distort.x * trail.y) * mat(UVDistortion1UStrength),
                               (mat(UVDistortion1VStrength) * trail.y) * distort.y);
        float v = i.texcoord7().y;
        float noiseMask = sampleMap(tex97, uvTransform(2, i.texcoord7().xy)).x;
        noiseMask = saturate(((noiseMask - noiseMask * v) - mat(UVDistortionNoiseMaskInfluence)) /
                             -mat(UVDistortionNoiseMaskInfluence));
        float2 masked = noiseMask * offset;

        float2 shapeUv = mat(PerMeterUVAlpha1) > 0.5 ? i.texcoord13().zw : i.texcoord12().zw;
        shapeUv = mad(offset, mat(UVDistortionShapeStrength), shapeUv);
        float shape = mat(PerMeterUVAlpha1) > 0.5 ? sampleMapWith(tex12, d4Sampler0, shapeUv).x :
                                                    sampleMapWith(tex12, rampSampler, shapeUv).x;
        float2 dissolveUv = mat(PerMeterUVDissolveMask) > 0.5 ? i.texcoord9().xy : i.texcoord14().xy;
        float dissolveMap = sampleMapWith(tex94, vfxNoiseSampler, dissolveUv + offset * mat(UVDistortionDissolveStrength)).x;
        float2 noise1Uv = mat(PerMeterUVNoise1) > 0.5 ? i.texcoord11().xy : i.texcoord10().zw;
        float noise1 = sampleMapWith(tex97, vfxNoiseSampler, noise1Uv + masked * mat(UVDistortionNoise1Strength)).x;
        portableClip(shape - kShapeCutoff);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor),
                                            mat(FresnelInverseColor));
        float amount = (1.0 / mat(AlphaDissolveHarshness) + 1.0) * i.texcoord3().x - 1.0;
        float dissolve = saturate(mat(AlphaDissolveHarshness) *
                                  (amount + saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)))));
        float shaped = saturate((shape * noise1) * mat(AlphaShapeNoiseMultiplier));
        float tipMap = sampleMap(tex108, i.texcoord13().xy).x;
        shaped = ((tipMap - shaped) * 0.5) * saturate(tipMap * 6.66666651) + shaped;
        float cutShape = shaped * dissolve;
        float gradientU = colorFresnel * ((cutShape - shaped) * mat(ColorDissolveInfluence) + shaped);
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, vfxGradientClamp(float2(gradientU, 1.0 - trail.z))).xyz;
        float tip = saturate((v - mat(HatredTrailTipTintLength)) / -mat(HatredTrailTipTintLength));
        color = (mat(HatredTrailTipColor).xyz - color) * ((tip * tipMap) * mat(HatredTrailTipColor).w) + color;
        color = color * i.color0().xyz;

        // Saturation and intensity, the armour dye along the shape's alpha, the damage ramp.
        float luma = lumaRec709(color);
        float3 base = saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
        uint ramp = uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + 8.5) * 3u;
        float3 dyed;
        if (cutShape > 0.5)
            dyed = (actor::dyeRamp(ramp + 2u).xyz - actor::dyeRamp(ramp + 1u).xyz) * (cutShape * 2.0 - 1.0) + actor::dyeRamp(ramp + 1u).xyz;
        else
            dyed = (actor::dyeRamp(ramp + 1u).xyz - actor::dyeRamp(ramp).xyz) * (cutShape * 2.0) + actor::dyeRamp(ramp).xyz;
        float dyeLuma = lumaRec709(dyed);
        float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                        ceil(dyeLuma) + base;
        base = mat(InheritArmorDyeColor) > 0.5 ? tinted : base;
        float3 hsv = rgbToHsv(base);
        float4 remap = sampleMapWith(tex91, rampSampler, float2(hsv.y, hsv.z));
        base = mat(EnableDamageRemap) > 0.5 ? (remap.xyz - base) * remap.w + base : base;

        // The alpha takes the dissolve again, moved by the masked distortion.
        float dissolveMap2 = sampleMapWith(tex94, vfxNoiseSampler, dissolveUv + masked * mat(UVDistortionDissolveStrength)).x;
        float dissolve2 = saturate(mat(AlphaDissolveHarshness) *
                                   (amount + saturate(powExp2(dissolveMap2, mat(AlphaDissolvePowerMax)))));
        float white1 = (1.0 - noise1) * mat(Noise1AlphaLerpToWhite) + noise1;
        float shapedAlpha = saturate((mat(AlphaShapeNoiseMultiplier) * shape) * saturate(white1)) * dissolve2;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = readExposure(tex151, exposureSampler);
        float ev = exposureLevel(exposure);
        alpha = saturate(alpha * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float2 normalUv = mat(PerMeterUVNormal) > 0.5 ? i.texcoord10().xy : i.texcoord9().zw;
        float3 n = unpackNormal(sampleMapWith(tex47, vfxNoiseSampler, normalUv + masked * mat(UVDistortionNormalStrength)).xy);

        Surface s;
        s.albedo = vfxHostileTint(base);
        s.roughness = mat(Roughness);
        s.metal = mat(Metalness);
        s.ao = 1.0;
        s.normal = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
        s.emission = mat(RemotePlayerAlphaFadeValue) * (trail.x / exposure);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};

/// `vfx_ferro_fluid_puddle`, the older form: no colour map (the vertex's colour, tinted and
/// recoloured), the shape cut by a dissolve, both moved by the vertex's distortion
/// (TEXCOORD12.xy); a mask (86) glowing by the vertex (TEXCOORD7.x by TEXCOORD12.z), which
/// also lerps the albedo to the emissive colour; the facet's normal; VfxFerroFluidPuddle's
/// alpha, dithered.
public struct VfxFerroFluidPuddleFlat : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 spike = i.texcoord12();
        float3 color = mat(UseVertexColor) > 0.5 ? i.color0().xyz : float3(1.0, 1.0, 1.0);
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float2 dissolveUv = mat(UVDistortionDissolveStrength) * spike.xy + i.texcoord10().zw;
        float dissolve = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, dissolveUv).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? i.texcoord10().xy : i.texcoord9().xy;
        shapeUv = shapeUv + mat(UVDistortionShapeStrength) * spike.xy;
        float shape = tex12.SampleBias(vfxShapeSampler, shapeUv, gStatic[107].w - 2.0).x;
        portableClip(shape - kShapeCutoff);
        float shaped = dissolve * shape;

        float alpha = mat(UseVertexAlpha) > 0.5 ? shaped * i.color0().w : shaped;
        alpha = alpha * (mat(InvertSoftAlpha) > 0.5 ? 0.0 : 1.0);
        alpha = mat(UseAlphaSoftFadeOutDistance) > 0.5 ? 0.0 : alpha;
        float exposure = readExposure(tex151, exposureSampler);
        float ev = exposureLevel(exposure);
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
        float glowExposed = ((i.texcoord7().x * spike.z) * sampleMap(tex86, i.texcoord11().xy).x) * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / exposure : glowExposed;

        float wet = vfxWet();
        bool water = mat(RecolorForHelltideWater) > 0.5;
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        albedo = water ? ((sea - albedo) + (sea * asfloat(0xBECCCCCCu)) * shaped) * wet + albedo : albedo;
        float3 viewPos = i.viewPosition();

        Surface s;
        s.albedo = (mat(EmissiveColor).xyz - albedo) * saturate(spike.z) + albedo;
        s.roughness = water ? wet * (0.100000001 - shaped) + shaped : mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = cross(ddyCoarse(viewPos), ddxCoarse(viewPos)); // the encode normalizes it
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
};
