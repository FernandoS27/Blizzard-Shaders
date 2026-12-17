// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root 3's last effect shaders (P32), on graphs/vfx/actor.slang's nodes: each spells its
// own graph in the game's order.

#include "prelude.slangh"

/// VfxDissolveByTexture's constant normal: x and y 0.21952 by the Normal Intensity.
static const float kFlatNormalXy = 0.21952;
/// VfxDregCasterTick's albedo darkens by up to 0.8 under its emissive mask.
static const float kTickMaskDarken = 0.8;
/// The `_Lip` border: the dissolve's distortion moves it by 10 V, its span kept over
/// 0.01; outside Border Thickness (30 less 29 the thickness, a border's width) the
/// normal turns by up to -pi / 2 (-1.5708 by its bits).
static const float kLipDistortionScale = 10.0;
static const float kLipMinSpan = 0.01;
static const float kLipTurnWidth = 30.0;
static const float kLipTurnThickness = 29.0;
static const float kLipTurn = asfloat(0xBFC90FF9u);
/// The hatred trail's tip map raises the shape's alpha half way, saturating at 0.15.
static const float kTipRise = 6.6666665;

/// VfxDissolveByTexture's interpolants: the dissolve's UV, the shape's two UV sets, the
/// vertex fresnel (alpha x, emissive y) and the effect's values.
struct DissolveByTextureUvs
{
    float2 dissolve, shape, shapeSecond;
    float4 fresnel;
    float3 values;
    [ForceInline] __init(Interpolants i)
    {
        dissolve = i.texcoord9().xy;
        shape = i.texcoord8().xy;
        shapeSecond = i.texcoord8().zw;
        fresnel = i.texcoord10();
        values = VfxLayout.rigidValues(i);
    }
};

/// `vfx_actor_gbuffer_unique_lit_pbr_dissolveByTexture`: a flat colour, a shape cut by the
/// dissolve, each nudged by a constant (Value), the vertex fresnel's alpha and emissive over
/// the effect's emissive mask, and a constant normal.
public struct VfxDissolveByTexture : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        DissolveByTextureUvs uv = DissolveByTextureUvs(i);
        float3 color = mat(Color).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float2 dissolveUv = mat(Value) * mat(UVDistortionDissolveStrength) + uv.dissolve;
        float dissolve = vfxDissolve(i, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? uv.shapeSecond : uv.shape;
        shapeUv = shapeUv + mat(UVDistortionShapeStrength) * mat(Value);
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);

        float dissolved = (dissolve * shape) * (mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : uv.fresnel.x);
        float glow = vfxGlow(uv.values.x, uv.fresnel.y);
        Surface s = vfxDissolvedSurface(i, recolored, dissolved, glow, mat(Roughness), mat(Metalness), 1.0,
                                          float3(0.0, 0.0, 1.0));
        // The graph's normal is a constant, its x and y scaled by Normal Intensity.
        float strength = mat(NormalIntensity) * kFlatNormalXy;
        float3 n = float3(strength, strength, 1.0);
        s.normal = rsqrt(dot(n, n)) * n;
        return s;
    }
};

/// VfxDregCasterTick's interpolants: each map's UV (the emissive mask's on two sets, the
/// roughness on the first), and the vertex fresnel's emissive.
struct DregCasterTickUvs
{
    float2 mask, maskSecond, albedo, roughness, metal, ao, normal;
    float fresnelGlow;
    [ForceInline] __init(Interpolants i)
    {
        mask = i.texcoord7().xy;
        maskSecond = i.texcoord8().xy;
        roughness = i.texcoord7().xy;
        albedo = i.texcoord9().zw;
        metal = i.texcoord9().xy;
        ao = i.texcoord10().zw;
        normal = i.texcoord11().xy;
        fresnelGlow = i.texcoord12().x;
    }
};

/// `vfx_actor_unique_dreg_caster_tick_vertexAnimated`: an albedo map darkened under its
/// emissive mask, the armour dye, PBR maps, Helltide's water by the map's alpha; no alpha.
public struct VfxDregCasterTick : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        DregCasterTickUvs uv = DregCasterTickUvs(i);
        float2 maskUv = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv.maskSecond : uv.mask;
        float mask = sampleMap(emissiveMaskMap, maskUv).x;
        float4 base = sampleMap(albedo, uv.albedo);
        float3 color = base.xyz * (1.0 - mask * kTickMaskDarken);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glowExposed = vfxGlow(mask, uv.fresnelGlow) * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                         glowExposed;

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        float mapped = sampleMap(roughness, uv.roughness).x;

        Surface s;
        s.albedo = water ? ((sea - tinted) + (sea * vfx::kWaterDarken) * base.w) * wet + tinted : tinted;
        s.roughness = water ? wet * (vfx::kWaterRoughness - base.w) + base.w : mapped;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = vfxNormalIntensity(unpackNormal(sampleMap(normal, uv.normal).xy));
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
        float dissolve = vfxDissolve(i, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = vfxGradientClamp(float2(mat(ColorDissolveInfluence) * dissolve,
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));
        float2 colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : vfxPair(i, D4_VFX_PAIR_color);
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(vfxEmissiveMask(i, values), i.texcoord(D4_VFX_FRESNEL).x);
        return vfxPbrTexSurface<VfxDistortionOff>(i, float2(0.0, 0.0), recolored,
                                                  saturate(mat(AlphaBrightnessGlobal) * dissolve), glow);
    }
};

/// VfxBatPlume's interpolants: each map's UV, the shape's on two sets.
struct BatPlumeUvs
{
    float2 color, dissolve, shape, shapeSecond, mask, roughness, metal, ao, normal;
    [ForceInline] __init(Interpolants i)
    {
        color = i.texcoord11().xy;
        shape = i.texcoord11().zw;
        shapeSecond = i.texcoord12().xy;
        dissolve = i.texcoord12().zw;
        metal = i.texcoord10().xy;
        mask = i.texcoord10().zw;
        normal = i.texcoord9().xy;
        ao = i.texcoord9().zw;
        roughness = i.texcoord7().xy;
    }
};

/// `vfx_actor_unique_batPlume`: a colour map, the shape cut by the dissolve, the tested tail;
/// the glow is the emissive mask alone, by the actor's value.
public struct VfxBatPlume : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BatPlumeUvs uv = BatPlumeUvs(i);
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv.color).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float dissolve = vfxDissolve(i, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv.dissolve).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? uv.shapeSecond : uv.shape;
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);
        float glow = sampleMap(emissiveMaskMap, uv.mask).x * actor::vfxValues().x;
        return vfxDissolvedSurface(i, recolored, dissolve * shape, glow, sampleMap(vfx::roughnessMap, uv.roughness).x,
                                   sampleMap(vfx::metalMap, uv.metal).x, sampleMap(ao, uv.ao).x,
                                   unpackNormal(sampleMap(vfx::normalMap, uv.normal).xy));
    }
};

/// The tested forms' alpha from @p dissolved, as vfxDissolvedSurface takes it: the vertex's, the
/// switches', the druid's and the exposure's, then the threshold.
float vfxTestedAlpha(Interpolants i, float dissolved)
{
    float alpha = matOn(UseVertexAlpha) ? dissolved * i.color0().w : dissolved;
    alpha = alpha * (matOn(InvertSoftAlpha) ? 0.0 : 1.0);
    alpha = matOn(UseAlphaSoftFadeOutDistance) ? 0.0 : alpha;
    float exposure = viewExposure();
    float ev = exposureLevel(exposure);
    alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
    alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
    return (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
}

/// VfxHeightMask's interpolants: each map's UV, and the vertex fresnel (the colour's
/// scale x, the emissive y, the alpha z).
struct HeightMaskUvs
{
    float2 color, mask, roughness, metal, normal;
    float4 fresnel;
    [ForceInline] __init(Interpolants i)
    {
        normal = i.texcoord8().xy;
        roughness = i.texcoord8().zw;
        color = i.texcoord9().xy;
        metal = i.texcoord9().zw;
        mask = i.texcoord10().xy;
        fresnel = i.texcoord11();
    }
};

/// `vfx_actor_gBuffer_uber_lit_pbr_heightmask_skinEnabled`: the `_unique_` form's colour and
/// vertex fresnel over the tested tail, whose alpha is the pixel's height in the object
/// (CBCommon 54, world to object's z) over half the bounds' (CBAppearance 8, 9) less Height
/// Cutoff; then the fresnel's alpha and the vertex's dither.
public struct VfxHeightMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        HeightMaskUvs uv = HeightMaskUvs(i);
        float4 vertexFresnel = uv.fresnel;
        float scale = matOn(FresnelToggle) ? vertexFresnel.x : 1.0;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv.color).xyz * scale;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float3 world = worldPosition(i);
        float4 toZ = draw::objectFromWorldRow(2);
        float z = mad(toZ.z, world.z, mad(toZ.y, world.y, toZ.x * world.x)) + toZ.w;
        float height = ((z / ((actor::boundsMax().z - actor::boundsMin().z) * 0.5)) * 0.5 + 0.5) - mat(HeightCutoff);

        float glow = vfxGlow(sampleMap(emissiveMaskMap, uv.mask).x * actor::vfxValues().x, vertexFresnel.y);
        Surface s = vfxDissolvedSurface(i, recolored, height, glow, sampleMap(vfx::roughnessMap, uv.roughness).x,
                                          sampleMap(vfx::metalMap, uv.metal).x, 1.0,
                                          unpackNormal(sampleMap(vfx::normalMap, uv.normal).xy));
        float threshold = ditherThreshold(i.position().xy);
        float fresnelAlpha = saturate((mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.z) *
                                      mat(AlphaBrightnessGlobal));
        float alpha = ((vfxTestedAlpha(i, height) * fresnelAlpha) * (i.color1().x >= threshold ? 1.0 : 0.0)) *
                      mat(RemotePlayerAlphaFadeValue);
        s.alpha = alpha * (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// Where `_Lip` puts the vertex's V, which its border runs along.
struct LipLayout
{
    [ForceInline] static float v(Interpolants i) { return i.texcoord7().y; }
};

/// `_Lip`'s border, 0..1: the vertex's V from its far end, moved by the dissolve's
/// distortion, past Border V Offset.
float vfxLipBorder(Interpolants i, float2 offset)
{
    float v = LipLayout.v(i);
    float moved = ((1.0 - v) - ((v * kLipDistortionScale) * mat(BorderDistortionVStrenght)) * (mat(UVDistortionDissolveStrength) * offset.y)) -
                  mat(BorderVOffset);
    return saturate(moved / max(1.0 - mat(BorderVOffset), kLipMinSpan));
}

/// vfxDissolve held to the border: none outside it, and the rest of the border's square
/// within it.
float vfxLipDissolve(Interpolants i, float border, float dissolveMap)
{
    float amount = (mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * (matOn(InvertSoftAlpha2) ? 0.0 : 1.0);
    float ramp = amount * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0;
    float rest = 1.0 - border;
    return saturate(ceil(border) * (mat(AlphaDissolveHarshness) *
                                    (ramp + saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)))) +
                                    (rest * rest) * VfxLayout.dissolveAmount(i)));
}

/// vfxShape with the dissolve given.
VfxShape vfxShapeDissolved<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset,
                                                               float dissolve)
{
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
    portableClip(v.shape - kShapeCutoff);

    v.dissolve = dissolve;
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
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
        float dissolve = vfxLipDissolve(i, border, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
        VfxShape v = vfxShapeDissolved<N, D>(i, values, offset, dissolve);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = vfxGlow(vfxEmissiveMask(i, values), VfxFormAlphaTest.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * VfxFormAlphaTest.fresnelAlpha(vertexFresnel);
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

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        Surface s;
        s.albedo = water ? ((sea - albedo) + (sea * vfx::kWaterDarken) * shaped) * wet + albedo : albedo;
        s.roughness = water ? wet * (vfx::kWaterRoughness - shaped) + shaped : VfxFormAlphaTest.roughness(i);
        s.metal = VfxFormAlphaTest.metal(i);
        s.ao = 1.0;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        float3 n = VfxNormalDissolve.normal(unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), unlit);
        n = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
        n = rsqrt(dot(n, n)) * n;
        float angle = (1.0 - saturate((kLipTurnWidth - mat(BorderThickness) * kLipTurnThickness) * border)) * kLipTurn;
        float cosA = cos(angle), sinA = sin(angle);
        s.normal = float3(n.x, mad(n.z, sinA, mad(n.y, cosA, 0.0)), mad(n.z, cosA, mad(n.y, -sinA, 0.0)));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};

/// VfxHatredTrail's interpolants: the trail's values, the vertex's own UV, and each map's
/// UV, with its per-metre set (PM) where the map has one.
struct HatredTrailUvs
{
    /// The glow (x), the distortion's strength (y) and the gradient's V (z).
    float4 trail;
    /// The vertex's UV: V runs along the trail.
    float2 vertex;
    float2 distortion, distortionPM, shape, shapePM, dissolve, dissolvePM, noise1, noise1PM, tip, normal, normalPM;
    [ForceInline] __init(Interpolants i)
    {
        vertex = i.texcoord7().xy;
        trail = i.texcoord8();
        dissolvePM = i.texcoord9().xy;
        normal = i.texcoord9().zw;
        normalPM = i.texcoord10().xy;
        noise1 = i.texcoord10().zw;
        noise1PM = i.texcoord11().xy;
        distortion = i.texcoord11().zw;
        distortionPM = i.texcoord12().xy;
        shape = i.texcoord12().zw;
        tip = i.texcoord13().xy;
        shapePM = i.texcoord13().zw;
        dissolve = i.texcoord14().xy;
    }
};

/// `vfx_hatred_trail`: VfxRopeUber's gradient form with one noise, whose noise, second dissolve
/// and normal move by the distortion only where a noise mask is (97 over CBMatTex slot 2 of
/// the vertex's UV, fading along the trail's V). A tip map (108) raises the shape's
/// alpha and tints the colour toward Hatred Trail Tip Color near the tip.
public struct VfxHatredTrail : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        HatredTrailUvs uv = HatredTrailUvs(i);
        float4 trail = uv.trail;
        float2 distortionUv = matOn(PerMeterUVUVDistortion1) ? uv.distortionPM : uv.distortion;
        float2 distort = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, distortionUv).xy);
        float2 offset = float2((distort.x * trail.y) * mat(UVDistortion1UStrength),
                               (mat(UVDistortion1VStrength) * trail.y) * distort.y);
        float v = uv.vertex.y;
        float noiseMask = sampleMap(vfx::noiseMap1, uvTransform(2, uv.vertex)).x;
        noiseMask = saturate(((noiseMask - noiseMask * v) - mat(UVDistortionNoiseMaskInfluence)) /
                             -mat(UVDistortionNoiseMaskInfluence));
        float2 masked = noiseMask * offset;

        float2 shapeUv = matOn(PerMeterUVAlpha1) ? uv.shapePM : uv.shape;
        shapeUv = mad(offset, mat(UVDistortionShapeStrength), shapeUv);
        float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                                    sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
        float2 dissolveUv = matOn(PerMeterUVDissolveMask) ? uv.dissolvePM : uv.dissolve;
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv + offset * mat(UVDistortionDissolveStrength)).x;
        float2 noise1Uv = matOn(PerMeterUVNoise1) ? uv.noise1PM : uv.noise1;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv + masked * mat(UVDistortionNoise1Strength)).x;
        portableClip(shape - kShapeCutoff);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor),
                                            mat(FresnelInverseColor));
        float amount = (1.0 / mat(AlphaDissolveHarshness) + 1.0) * VfxLayout.dissolveAmount(i) - 1.0;
        float dissolve = saturate(mat(AlphaDissolveHarshness) *
                                  (amount + saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)))));
        float shaped = saturate((shape * noise1) * mat(AlphaShapeNoiseMultiplier));
        float tipMask = sampleMap(vfx::tipMap, uv.tip).x;
        shaped = ((tipMask - shaped) * 0.5) * saturate(tipMask * kTipRise) + shaped;
        float cutShape = shaped * dissolve;
        float gradientU = colorFresnel * ((cutShape - shaped) * mat(ColorDissolveInfluence) + shaped);
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, vfxGradientClamp(float2(gradientU, 1.0 - trail.z))).xyz;
        float tip = saturate((v - mat(HatredTrailTipTintLength)) / -mat(HatredTrailTipTintLength));
        color = (mat(HatredTrailTipColor).xyz - color) * ((tip * tipMask) * mat(HatredTrailTipColor).w) + color;
        color = color * i.color0().xyz;

        // Saturation and intensity, the armour dye along the shape's alpha, the damage ramp.
        float luma = lumaRec709(color);
        float3 base = saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
        uint ramp = uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + vfx::kDyeRampBase) * 3u;
        float3 dyed;
        if (cutShape > 0.5)
            dyed = (actor::dyeRamp(ramp + 2u).xyz - actor::dyeRamp(ramp + 1u).xyz) * toSigned(cutShape) + actor::dyeRamp(ramp + 1u).xyz;
        else
            dyed = (actor::dyeRamp(ramp + 1u).xyz - actor::dyeRamp(ramp).xyz) * (cutShape * 2.0) + actor::dyeRamp(ramp).xyz;
        float dyeLuma = lumaRec709(dyed);
        float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                        ceil(dyeLuma) + base;
        base = matOn(InheritArmorDyeColor) ? tinted : base;
        float3 hsv = rgbToHsv(base);
        float4 remap = sampleMapWith(vfx::damageRampMap, rampSampler, float2(hsv.y, hsv.z));
        base = matOn(EnableDamageRemap) ? (remap.xyz - base) * remap.w + base : base;

        // The alpha takes the dissolve again, moved by the masked distortion.
        float dissolveMap2 = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv + masked * mat(UVDistortionDissolveStrength)).x;
        float dissolve2 = saturate(mat(AlphaDissolveHarshness) *
                                   (amount + saturate(powExp2(dissolveMap2, mat(AlphaDissolvePowerMax)))));
        float white1 = (1.0 - noise1) * mat(Noise1AlphaLerpToWhite) + noise1;
        float shapedAlpha = saturate((mat(AlphaShapeNoiseMultiplier) * shape) * saturate(white1)) * dissolve2;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = viewExposure();
        float ev = exposureLevel(exposure);
        alpha = saturate(alpha * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float2 normalUv = matOn(PerMeterUVNormal) ? uv.normalPM : uv.normal;
        float3 n = unpackNormal(sampleMapWith(vfx::normalMap, vfxNoiseSampler, normalUv + masked * mat(UVDistortionNormalStrength)).xy);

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

/// VfxFerroFluidPuddleFlat's interpolants: the vertex's spike (its distortion xy, its glow z),
/// the effect's values, and each map's UV, the shape's on two sets.
struct FerroFluidPuddleFlatUvs
{
    float4 spike;
    float3 values;
    float2 dissolve, shape, shapeSecond, mask;
    [ForceInline] __init(Interpolants i)
    {
        values = VfxLayout.rigidValues(i);
        shape = i.texcoord9().xy;
        shapeSecond = i.texcoord10().xy;
        dissolve = i.texcoord10().zw;
        mask = i.texcoord11().xy;
        spike = i.texcoord12();
    }
};

/// `vfx_ferro_fluid_puddle`, the older form: no colour map (the vertex's colour, tinted and
/// recoloured), the shape cut by a dissolve, both moved by the vertex's distortion; a mask
/// (86) glowing by the effect's value and the spike's, which also lerps the albedo to the
/// emissive colour; the facet's normal; VfxFerroFluidPuddle's
/// alpha, dithered.
public struct VfxFerroFluidPuddleFlat : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        FerroFluidPuddleFlatUvs uv = FerroFluidPuddleFlatUvs(i);
        float4 spike = uv.spike;
        float3 color = matOn(UseVertexColor) ? i.color0().xyz : float3(1.0, 1.0, 1.0);
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float2 dissolveUv = mat(UVDistortionDissolveStrength) * spike.xy + uv.dissolve;
        float dissolve = vfxDissolve(i, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? uv.shapeSecond : uv.shape;
        shapeUv = shapeUv + mat(UVDistortionShapeStrength) * spike.xy;
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);
        float shaped = dissolve * shape;

        float alpha = matOn(UseVertexAlpha) ? shaped * i.color0().w : shaped;
        alpha = alpha * (matOn(InvertSoftAlpha) ? 0.0 : 1.0);
        alpha = matOn(UseAlphaSoftFadeOutDistance) ? 0.0 : alpha;
        float exposure = viewExposure();
        float ev = exposureLevel(exposure);
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
        float glowExposed = ((uv.values.x * spike.z) * sampleMap(emissiveMaskMap, uv.mask).x) * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed;

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        albedo = water ? ((sea - albedo) + (sea * vfx::kWaterDarken) * shaped) * wet + albedo : albedo;
        float3 viewPos = i.viewPosition();

        Surface s;
        s.albedo = (mat(EmissiveColor).xyz - albedo) * saturate(spike.z) + albedo;
        s.roughness = water ? wet * (vfx::kWaterRoughness - shaped) + shaped : mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = cross(ddyCoarse(viewPos), ddxCoarse(viewPos)); // the encode normalizes it
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
};
