// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root 3's one-off effect shaders (P30), on graphs/vfx_actor.slang's nodes: each spells its
// own graph in the game's order.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Whether a ferro fluid's normal map moves with the vertex's distortion (`_fixed_Z`).
public interface IVfxFerroNormal
{
    static float2 uv(Interpolants i);
}

public struct VfxFerroNormalStill : IVfxFerroNormal
{
    public static float2 uv(Interpolants i) { return i.texcoord8().xy; }
};

public struct VfxFerroNormalMoved : IVfxFerroNormal
{
    public static float2 uv(Interpolants i)
    {
        return mat(UVDistortionNormal1Strength) * i.texcoord13().xy + i.texcoord8().xy;
    }
};

/// `vfx_ferro_fluid_puddle2`, `_fixed_Z`: the vertex program's distortion (TEXCOORD13.xy)
/// and fresnel (z, w); a colour read along a gradient whose U is the puddle's mask (109)
/// cut by the dissolve, lerped to the emissive colour by the glow; the shape cut by a
/// second, moved dissolve; the alpha-tested form's alpha, dithered; Helltide's water.
public struct VfxFerroFluidPuddle<F : IVfxFerroNormal> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 spike = i.texcoord13();
        float still = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, i.texcoord12().xy).x);
        float2 maskUv = float2(mad(spike.x, mat(UVDistortionEmissiveStrength), i.texcoord8().z),
                               mad(spike.y, mat(UVDistortionEmissiveStrength), i.texcoord8().w));
        float mask = sampleMapWith(tex86, rampSampler, maskUv).x;
        float puddle = worldDyeMask.SampleBias(vfxShapeSampler, i.texcoord11().zw, gStatic[107].w - 2.0).x;
        float glow = ((mask * spike.w) + mat(FerroFluidEmissiveFresnelMul) * spike.z) * i.texcoord7().x;
        float colorMask = sampleMap(tex93, i.texcoord11().xy).x;
        float under = 1.0 - mat(ColorGradientV) * i.texcoord7().z;
        float2 gradient = float2((puddle * still - puddle) * mat(ColorDissolveInfluence) + puddle,
                                 (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float3 color = sampleMapWith(tex11, vfxShapeSampler, gradient).xyz;
        color = (mat(EmissiveColor).xyz - color) * saturate(glowExposed) + color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);

        float2 dissolveUv = i.texcoord12().xy + mat(UVDistortionDissolveStrength) * spike.xy;
        float dissolve = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, dissolveUv).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? i.texcoord10().zw : i.texcoord9().zw;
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
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / exposure : glowExposed;

        float wet = vfxWet();
        bool water = mat(RecolorForHelltideWater) > 0.5;
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        Surface s;
        s.albedo = water ? ((sea - albedo) + (sea * asfloat(0xBECCCCCCu)) * shaped) * wet + albedo : albedo;
        s.roughness = water ? wet * (0.100000001 - shaped) + shaped : mat(Roughness);
        s.metal = mat(Metalness);
        s.ao = 1.0;
        s.normal = vfxNormalIntensity(unpackNormal(sampleMap(tex47, F.uv(i)).xy));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
};

/// `sorc_hydra`: a colour read along a gradient (89) by an emissive swipe (12 against 86 x
/// 11), over the albedo; an alpha that grows in (14 by 94 and 12); two normal maps blended
/// and lerped back by a mask (108); the vertex's dither cut.
public struct VfxSorcHydra : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float swipe = sampleMapWith(tex12, vfxShapeSampler, i.texcoord11().xy).x;
        float masked = sampleMap(tex86, i.texcoord10().xy).x * sampleMap(tex11, i.texcoord8().xy).x;
        float glint = sampleMapWith(tex13, vfxShapeSampler, i.texcoord12().xy).x;
        float range = mat(EmissiveSwipeMax) - mat(EmissiveSwipeMin);
        float swipeT = saturate(((1.0 - swipe) - mat(EmissiveSwipeMin)) / range);
        float lit = saturate(smoothCurve(swipeT) + masked) + (mat(EmissiveAddMultiplier) * masked) * glint;
        float along = saturate(masked + (1.0 - swipe));
        float colorT = saturate((along - mat(EmissiveSwipeMin)) / range);
        float3 base = sampleMap(albedo, i.texcoord8().zw).xyz;
        float3 color = (sampleMap(tex89, float2(along, 0.0)).xyz - base) * (smoothCurve(colorT)) + base;
        float glow = vfxGlow(lit, i.texcoord13().x);
        color = (mat(EmissiveColor).xyz - color) * glow + color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float intro = sampleMap(tex14, i.texcoord7().xy).x * (min(max(sampleMap(tex94, i.texcoord11().zw).x, 0.0), 0.99000001) + swipe);
        float introT = saturate((intro - mat(AlphaIntroValueMin)) / (mat(AlphaIntroValueMax) - mat(AlphaIntroValueMin)));
        float alpha = saturate(smoothScaled(introT, mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)));
        alpha = alpha * i.color1().x;
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
                         glowExposed;

        float3 firstN = unpackNormal(sampleMap(tex47, i.texcoord8().xy).xy);
        float3 secondN = unpackNormal(sampleMap(normal, i.texcoord9().zw).xy);
        float3 blended = float3(secondN.x * firstN.z + secondN.z * firstN.x, secondN.y * firstN.z + secondN.z * firstN.y,
                                secondN.z * firstN.z);
        blended = rsqrt(dot(blended, blended)) * blended;
        float threshold = ditherThreshold(i.position().xy);
        portableClip(i.color1().x >= threshold ? 1.0 : -1.0);

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = sampleMap(roughness, i.texcoord12().zw).x;
        s.metal = sampleMap(metal, i.texcoord7().zw).x;
        s.ao = sampleMap(ao, i.texcoord9().xy).x;
        s.normal = (blended - secondN) * sampleMap(tex108, i.texcoord10().zw).x + secondN;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// `vfx_actor_gbuffer_simple_lit_pbr_motionBlur_skinEnabled`: an albedo map under the actor's
/// hit flash (its geometric fresnel), recoloured; the map's alpha dissolved and dithered by
/// the vertex.
public struct VfxSimpleHitFlash : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 geomNormal = i.viewNormal();
        float3 flashN = geomNormal - mat(HitFlashNormalMapInfluence) * geomNormal;
        float3 viewDir = normalize(-i.viewPosition());
        float flash = saturate(powExp2(abs(dot(viewDir, flashN)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hitFlash = actor::hitFlash();
        float flashAmount = (hitFlash.w * powExp2(saturate(actor::hitFlashByMode(hitFlash.z, flash)), hitFlash.y)) * hitFlash.x;
        float tintWeight = powExp2(saturate(actor::hitFlashByMode(actor::hitFlashTintShape().y, flash)), hitFlash.y);
        float flashBoosted = scene::wetness().x * (flashAmount * (actor::hitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float4 base = sampleMap(albedo, i.texcoord7().zw);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((actor::hitFlashTint() - 1.0) * tintWeight + 1.0) * base.xyz;
        float3 color = (flashColor - tinted) * saturate(flashBoosted) + tinted;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float dissolve = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, i.texcoord9().xy).x);
        float alpha = saturate((mat(DruidHumanFormAlpha) * base.w) * mat(AlphaBrightnessGlobal)) * i.color1().x;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
        float threshold = ditherThreshold(i.position().xy);
        float glowExposed = mat(EmissiveMultiplier) * (sampleMap(tex86, i.texcoord9().zw).x + flashBoosted);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
                         glowExposed;

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = sampleMap(roughness, i.texcoord10().xy).x;
        s.metal = sampleMap(metal, i.texcoord7().xy).x;
        s.ao = sampleMap(ao, i.texcoord8().xy).x;
        s.normal = unpackNormal(sampleMap(normal, i.texcoord8().zw).xy);
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((alpha * dissolve) * (i.color1().x >= threshold ? 1.0 : 0.0)) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};

/// Where a `_unique_` form reads its maps (TEXCOORD 8 to 10), and its normal before the
/// Normal Intensity.
public interface IVfxUniqueLayout
{
    static float2 colorUv(Interpolants i);
    static float2 maskUv(Interpolants i);
    static float2 roughnessUv(Interpolants i);
    static float2 metalUv(Interpolants i);
    /// The normal with the Normal Intensity laid on, before its normalising.
    static float3 normal(Interpolants i);
}

/// `vfx_actor_gBuffer_unique_basic_lit_pbr_skinEnabled`: one normal map.
public struct VfxUniqueBasic : IVfxUniqueLayout
{
    public static float2 colorUv(Interpolants i) { return i.texcoord9().xy; }
    public static float2 maskUv(Interpolants i) { return i.texcoord10().xy; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord8().zw; }
    public static float2 metalUv(Interpolants i) { return i.texcoord9().zw; }
    public static float3 normal(Interpolants i)
    {
        float3 n = unpackNormal(sampleMap(tex47, i.texcoord8().xy).xy);
        return float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
    }
};

/// `vfx_actor_gBuffer_unique_detailNormal_motionBlur_skinEnabled`: a detail normal (48)
/// blended into the base's (47) and normalised.
public struct VfxUniqueDetailNormal : IVfxUniqueLayout
{
    public static float2 colorUv(Interpolants i) { return i.texcoord9().zw; }
    public static float2 maskUv(Interpolants i) { return i.texcoord10().zw; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord9().xy; }
    public static float2 metalUv(Interpolants i) { return i.texcoord10().xy; }
    public static float3 normal(Interpolants i)
    {
        float3 detailN = unpackNormal(sampleMap(tex48, i.texcoord8().zw).xy);
        float3 n = unpackNormal(sampleMap(tex47, i.texcoord8().xy).xy);
        float3 blended = float3(n.x * detailN.z + n.z * detailN.x, n.y * detailN.z + n.z * detailN.y, n.z * detailN.z);
        float invLen = rsqrt(dot(blended, blended));
        return float3((mat(NormalIntensity) * blended.x) * invLen, (mat(NormalIntensity) * blended.y) * invLen,
                      (invLen * blended.z - 1.0) * mat(NormalIntensity) + 1.0);
    }
};

/// The `_unique_` forms: a colour map scaled by the vertex fresnel (x) where Fresnel Toggle
/// is on, its emissive (y) and alpha (z); the vertex's dither; Helltide's water.
public struct VfxUnique<L : IVfxUniqueLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 vertexFresnel = i.texcoord11();
        float scale = mat(FresnelToggle) > 0.5 ? vertexFresnel.x : 1.0;
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, L.colorUv(i)).xyz * scale;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(sampleMap(tex86, L.maskUv(i)).x * actor::vfxValues().x, vertexFresnel.y);
        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
                         glowExposed;
        float alpha = saturate((mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.z) *
                               mat(AlphaBrightnessGlobal));
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = vfxWaterAlbedo(vfxHostileTint(recolored));
        s.roughness = vfxWaterRoughness(sampleMap(tex112, L.roughnessUv(i)).x);
        s.metal = sampleMap(tex116, L.metalUv(i)).x;
        s.ao = 1.0;
        float3 n = L.normal(i);
        s.normal = rsqrt(dot(n, n)) * n;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};
