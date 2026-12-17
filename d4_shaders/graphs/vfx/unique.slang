// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root 3's one-off effect shaders (P30), on graphs/vfx/actor.slang's nodes: each spells its
// own graph in the game's order.

#include "prelude.slangh"

/// The hydra's dissolve is held under 0.99 before the swipe.
static const float kIntroDissolveMax = 0.99;

/// VfxFerroFluidPuddle's interpolants: the vertex's spike (its distortion xy, its fresnel
/// zw), the effect's values, and each map's UV, the shape's on two sets.
public struct VfxFerroFluidPuddleUvs
{
    public float4 spike;
    public float3 values;
    public float2 dissolve, mask, normal, puddle, colorMask, shape, shapeSecond;
    [ForceInline] public __init(Interpolants i)
    {
        values = VfxLayout.rigidValues(i);
        normal = i.texcoord8().xy;
        mask = i.texcoord8().zw;
        shape = i.texcoord9().zw;
        shapeSecond = i.texcoord10().zw;
        colorMask = i.texcoord11().xy;
        puddle = i.texcoord11().zw;
        dissolve = i.texcoord12().xy;
        spike = i.texcoord13();
    }
};

/// Whether a ferro fluid's normal map moves with the vertex's distortion (`_fixed_Z`).
public interface IVfxFerroNormal
{
    static float2 normalUv(VfxFerroFluidPuddleUvs u);
}

public struct VfxFerroNormalStill : IVfxFerroNormal
{
    public static float2 normalUv(VfxFerroFluidPuddleUvs u) { return u.normal; }
};

public struct VfxFerroNormalMoved : IVfxFerroNormal
{
    public static float2 normalUv(VfxFerroFluidPuddleUvs u) { return mat(UVDistortionNormal1Strength) * u.spike.xy + u.normal; }
};

/// `vfx_ferro_fluid_puddle2`, `_fixed_Z`: the vertex program's distortion and fresnel; a colour read along a gradient whose U is the puddle's mask (109)
/// cut by the dissolve, lerped to the emissive colour by the glow; the shape cut by a
/// second, moved dissolve; the alpha-tested form's alpha, dithered; Helltide's water.
public struct VfxFerroFluidPuddle<F : IVfxFerroNormal> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxFerroFluidPuddleUvs uv = VfxFerroFluidPuddleUvs(i);
        float4 spike = uv.spike;
        float still = vfxDissolve(i, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv.dissolve).x);
        float2 maskUv = float2(mad(spike.x, mat(UVDistortionEmissiveStrength), uv.mask.x),
                               mad(spike.y, mat(UVDistortionEmissiveStrength), uv.mask.y));
        float mask = sampleMapWith(emissiveMaskMap, rampSampler, maskUv).x;
        float puddle = worldDyeMask.SampleBias(vfxShapeSampler, uv.puddle, scene::mipBias() - 2.0).x;
        float glow = ((mask * spike.w) + mat(FerroFluidEmissiveFresnelMul) * spike.z) * uv.values.x;
        float colorMask = sampleMap(vfx::colorMaskMap, uv.colorMask).x;
        float under = 1.0 - mat(ColorGradientV) * uv.values.z;
        float2 gradient = float2((puddle * still - puddle) * mat(ColorDissolveInfluence) + puddle,
                                 (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float3 color = sampleMapWith(vfx::colorMap, vfxShapeSampler, gradient).xyz;
        color = (mat(EmissiveColor).xyz - color) * saturate(glowExposed) + color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);

        float2 dissolveUv = uv.dissolve + mat(UVDistortionDissolveStrength) * spike.xy;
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
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed;

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        Surface s;
        s.albedo = water ? ((sea - albedo) + (sea * vfx::kWaterDarken) * shaped) * wet + albedo : albedo;
        s.roughness = water ? wet * (vfx::kWaterRoughness - shaped) + shaped : mat(Roughness);
        s.metal = mat(Metalness);
        s.ao = 1.0;
        s.normal = vfxNormalIntensity(unpackNormal(sampleMap(vfx::normalMap, F.normalUv(uv)).xy));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
};

/// VfxSorcHydra's interpolants: each map's UV, the two normal maps' among them, and the
/// vertex fresnel's emissive.
struct SorcHydraUvs
{
    float2 intro, metal, color, normal, albedo, ao, normalSecond, mask, normalBlend, swipe, dissolve, glint, roughness;
    float fresnelGlow;
    [ForceInline] __init(Interpolants i)
    {
        intro = i.texcoord7().xy;
        metal = i.texcoord7().zw;
        color = i.texcoord8().xy;
        normal = i.texcoord8().xy;
        albedo = i.texcoord8().zw;
        ao = i.texcoord9().xy;
        normalSecond = i.texcoord9().zw;
        mask = i.texcoord10().xy;
        normalBlend = i.texcoord10().zw;
        swipe = i.texcoord11().xy;
        dissolve = i.texcoord11().zw;
        glint = i.texcoord12().xy;
        roughness = i.texcoord12().zw;
        fresnelGlow = i.texcoord13().x;
    }
};

/// `sorc_hydra`: a colour read along a gradient (89) by an emissive swipe (12 against 86 x
/// 11), over the albedo; an alpha that grows in (14 by 94 and 12); two normal maps blended
/// and lerped back by a mask (108); the vertex's dither cut.
public struct VfxSorcHydra : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SorcHydraUvs uv = SorcHydraUvs(i);
        float swipe = sampleMapWith(vfx::swipeMap, vfxShapeSampler, uv.swipe).x;
        float masked = sampleMap(emissiveMaskMap, uv.mask).x * sampleMap(vfx::colorMap, uv.color).x;
        float glint = sampleMapWith(vfx::glintMap, vfxShapeSampler, uv.glint).x;
        float range = mat(EmissiveSwipeMax) - mat(EmissiveSwipeMin);
        float swipeT = saturate(((1.0 - swipe) - mat(EmissiveSwipeMin)) / range);
        float lit = saturate(smoothCurve(swipeT) + masked) + (mat(EmissiveAddMultiplier) * masked) * glint;
        float along = saturate(masked + (1.0 - swipe));
        float colorT = saturate((along - mat(EmissiveSwipeMin)) / range);
        float3 base = sampleMap(albedo, uv.albedo).xyz;
        float3 color = (sampleMap(vfx::gradientMap, float2(along, 0.0)).xyz - base) * (smoothCurve(colorT)) + base;
        float glow = vfxGlow(lit, uv.fresnelGlow);
        color = (mat(EmissiveColor).xyz - color) * glow + color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float intro = sampleMap(vfx::introMap, uv.intro).x * (min(max(sampleMap(vfx::dissolveMap, uv.dissolve).x, 0.0), kIntroDissolveMax) + swipe);
        float introT = saturate((intro - mat(AlphaIntroValueMin)) / (mat(AlphaIntroValueMax) - mat(AlphaIntroValueMin)));
        float alpha = saturate(smoothScaled(introT, mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)));
        alpha = alpha * i.color1().x;
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                         glowExposed;

        float3 firstN = unpackNormal(sampleMap(vfx::normalMap, uv.normal).xy);
        float3 secondN = unpackNormal(sampleMap(normal, uv.normalSecond).xy);
        float3 blended = float3(secondN.x * firstN.z + secondN.z * firstN.x, secondN.y * firstN.z + secondN.z * firstN.y,
                                secondN.z * firstN.z);
        blended = rsqrt(dot(blended, blended)) * blended;
        float threshold = ditherThreshold(i.position().xy);
        portableClip(i.color1().x >= threshold ? 1.0 : -1.0);

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = (blended - secondN) * sampleMap(vfx::normalBlendMap, uv.normalBlend).x + secondN;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// VfxSimpleHitFlash's interpolants: each map's UV.
struct SimpleHitFlashUvs
{
    float2 metal, albedo, ao, normal, dissolve, mask, roughness;
    [ForceInline] __init(Interpolants i)
    {
        metal = i.texcoord7().xy;
        albedo = i.texcoord7().zw;
        ao = i.texcoord8().xy;
        normal = i.texcoord8().zw;
        dissolve = i.texcoord9().xy;
        mask = i.texcoord9().zw;
        roughness = i.texcoord10().xy;
    }
};

/// `vfx_actor_gbuffer_simple_lit_pbr_motionBlur_skinEnabled`: an albedo map under the actor's
/// hit flash (its geometric fresnel), recoloured; the map's alpha dissolved and dithered by
/// the vertex.
public struct VfxSimpleHitFlash : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SimpleHitFlashUvs uv = SimpleHitFlashUvs(i);
        float3 geomNormal = i.viewNormal();
        float3 flashN = geomNormal - mat(HitFlashNormalMapInfluence) * geomNormal;
        float3 viewDir = normalize(-i.viewPosition());
        float flash = saturate(powExp2(abs(dot(viewDir, flashN)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hitFlash = actor::hitFlash();
        float flashAmount = (hitFlash.w * powExp2(saturate(actor::hitFlashByMode(hitFlash.z, flash)), hitFlash.y)) * hitFlash.x;
        float tintWeight = powExp2(saturate(actor::hitFlashByMode(actor::hitFlashTintShape().y, flash)), hitFlash.y);
        float flashBoosted = scene::daylight() * (flashAmount * (actor::hitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float4 base = sampleMap(albedo, uv.albedo);
        float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((actor::hitFlashTint() - 1.0) * tintWeight + 1.0) * base.xyz;
        float3 color = (flashColor - tinted) * saturate(flashBoosted) + tinted;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float dissolve = vfxDissolve(i, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv.dissolve).x);
        float alpha = saturate((mat(DruidHumanFormAlpha) * base.w) * mat(AlphaBrightnessGlobal)) * i.color1().x;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
        float threshold = ditherThreshold(i.position().xy);
        float glowExposed = mat(EmissiveMultiplier) * (sampleMap(emissiveMaskMap, uv.mask).x + flashBoosted);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                         glowExposed;

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((alpha * dissolve) * (i.color1().x >= threshold ? 1.0 : 0.0)) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// Where a `_unique_` form's vertex half put its maps' UVs, and the vertex fresnel (the
/// colour's scale x, the emissive y, the alpha z).
public struct VfxUniqueUvs
{
    public float2 color, mask, roughness, metal, normal, detailNormal;
    public float4 fresnel;

    /// `_basic_`: one normal map.
    [ForceInline] public static VfxUniqueUvs basic(Interpolants i)
    {
        VfxUniqueUvs u = (VfxUniqueUvs)0;
        u.normal = i.texcoord8().xy;
        u.roughness = i.texcoord8().zw;
        u.color = i.texcoord9().xy;
        u.metal = i.texcoord9().zw;
        u.mask = i.texcoord10().xy;
        u.fresnel = i.texcoord11();
        return u;
    }

    /// `_detailNormal_`: a detail normal map besides.
    [ForceInline] public static VfxUniqueUvs detailed(Interpolants i)
    {
        VfxUniqueUvs u = (VfxUniqueUvs)0;
        u.normal = i.texcoord8().xy;
        u.detailNormal = i.texcoord8().zw;
        u.roughness = i.texcoord9().xy;
        u.color = i.texcoord9().zw;
        u.metal = i.texcoord10().xy;
        u.mask = i.texcoord10().zw;
        u.fresnel = i.texcoord11();
        return u;
    }
};

/// A `_unique_` form: where it reads its maps, and its normal.
public interface IVfxUniqueForm
{
    static VfxUniqueUvs uvs(Interpolants i);
    /// The normal with the Normal Intensity laid on, before its normalising.
    static float3 normal(VfxUniqueUvs uv);
}

/// `vfx_actor_gBuffer_unique_basic_lit_pbr_skinEnabled`: one normal map.
public struct VfxUniqueBasic : IVfxUniqueForm
{
    public static VfxUniqueUvs uvs(Interpolants i) { return VfxUniqueUvs.basic(i); }
    public static float3 normal(VfxUniqueUvs uv)
    {
        float3 n = unpackNormal(sampleMap(vfx::normalMap, uv.normal).xy);
        return float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
    }
};

/// `vfx_actor_gBuffer_unique_detailNormal_motionBlur_skinEnabled`: a detail normal (48)
/// blended into the base's (47) and normalised.
public struct VfxUniqueDetailNormal : IVfxUniqueForm
{
    public static VfxUniqueUvs uvs(Interpolants i) { return VfxUniqueUvs.detailed(i); }
    public static float3 normal(VfxUniqueUvs uv)
    {
        float3 detailN = unpackNormal(sampleMap(vfx::detailNormalMap, uv.detailNormal).xy);
        float3 n = unpackNormal(sampleMap(vfx::normalMap, uv.normal).xy);
        float3 blended = float3(n.x * detailN.z + n.z * detailN.x, n.y * detailN.z + n.z * detailN.y, n.z * detailN.z);
        float invLen = rsqrt(dot(blended, blended));
        return float3((mat(NormalIntensity) * blended.x) * invLen, (mat(NormalIntensity) * blended.y) * invLen,
                      (invLen * blended.z - 1.0) * mat(NormalIntensity) + 1.0);
    }
};

/// The `_unique_` forms: a colour map scaled by the vertex fresnel (x) where Fresnel Toggle
/// is on, its emissive (y) and alpha (z); the vertex's dither; Helltide's water.
public struct VfxUnique<L : IVfxUniqueForm> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxUniqueUvs uv = L.uvs(i);
        float4 vertexFresnel = uv.fresnel;
        float scale = matOn(FresnelToggle) ? vertexFresnel.x : 1.0;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv.color).xyz * scale;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(sampleMap(emissiveMaskMap, uv.mask).x * actor::vfxValues().x, vertexFresnel.y);
        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                         glowExposed;
        float alpha = saturate((mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.z) *
                               mat(AlphaBrightnessGlobal));
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = vfxWaterAlbedo(vfxHostileTint(recolored));
        s.roughness = vfxWaterRoughness(sampleMap(vfx::roughnessMap, uv.roughness).x);
        s.metal = sampleMap(vfx::metalMap, uv.metal).x;
        s.ao = 1.0;
        float3 n = L.normal(uv);
        s.normal = rsqrt(dot(n, n)) * n;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};
