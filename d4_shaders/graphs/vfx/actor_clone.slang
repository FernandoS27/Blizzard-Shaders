// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The rogue's shadow clones (V5 round 3, fork U): `vfx_actor_unique_rogue_shadowClone`, `_ult`
// and `_deathTrap`, drawn on the opaque layer with their velocity
// (roots/vfx/forward_velocity_ps.slang). The unlit uber on a skinned actor's values, its noises
// and its emissive mask wrapped around the bounds; its colour under the actor's hit flash
// (with a geometric fresnel), its gradient's shape held over the emissive; the alpha dissolved
// plainly, the colour's gradient by the uber's dissolve on another set; the alpha dithered to
// 0 or 1. The UV pairs are packed from TEXCOORD8 (D4_VFX_PAIR_<role>), the vertex fresnel
// after them (D4_VFX_FRESNEL).

#include "prelude.slangh"

// The noises' and the emissive mask's CBMatTex rows.
#ifndef D4_MATTEX_CLONE_NOISE1
#define D4_MATTEX_CLONE_NOISE1 4
#endif
#ifndef D4_MATTEX_CLONE_NOISE2
#define D4_MATTEX_CLONE_NOISE2 8
#endif
#ifndef D4_MATTEX_CLONE_MASK
#define D4_MATTEX_CLONE_MASK 12
#endif

/// The clone's own interpolant: the object-space point the bounds wrap around.
struct VfxCloneLayout
{
    [ForceInline] static float4 objectPosition(Interpolants i) { return i.texcoord7(); }
};

/// What a clone takes its own way, from the vertex fresnel @p vertexFresnel.
public interface IVfxCloneForm
{
    /// The emissive from the glow map @p glowMap (the glow mask by the bounds' mask, toward
    /// white) and the actor's @p values.
    static float emissive(float glowMap, float3 values, float4 vertexFresnel);
    /// The emissive @p emissive as the gradient's shape is held over it, by the alpha noise.
    static float shapeEmissive(float emissive, float alphaNoise);
    /// The colour map's @p color before the hit flash.
    static float3 albedo(float3 color, float4 vertexFresnel);
    /// The glow, from the emissive and the hit flash's @p boosted strength.
    static float glow(float emissive, float boosted, float3 values, float4 vertexFresnel);
    static float fresnelAlpha(float4 vertexFresnel);
}

/// `vfx_actor_unique_rogue_shadowClone`: the glow map by the actor's emissive scale; the alpha
/// fresnel's x.
public struct VfxClonePlain : IVfxCloneForm
{
    public static float emissive(float glowMap, float3 values, float4 vertexFresnel) { return glowMap * values.x; }
    public static float shapeEmissive(float emissive, float alphaNoise) { return (mat(EmissiveAddToAlbedo) * emissive) * alphaNoise; }
    public static float3 albedo(float3 color, float4 vertexFresnel) { return color; }
    public static float glow(float emissive, float boosted, float3 values, float4 vertexFresnel) { return boosted + emissive; }
    public static float fresnelAlpha(float4 vertexFresnel) { return VfxFormAlphaTest.fresnelAlpha(vertexFresnel); }
};

/// `_ult`: the glow map through the uber's emissive fresnel (the vertex's x), by the actor's
/// emissive scale; the alpha fresnel's y.
public struct VfxCloneUlt : IVfxCloneForm
{
    public static float emissive(float glowMap, float3 values, float4 vertexFresnel)
    {
        return vfxGlow(glowMap, vertexFresnel.x) * values.x;
    }
    public static float shapeEmissive(float emissive, float alphaNoise) { return VfxClonePlain.shapeEmissive(emissive, alphaNoise); }
    public static float3 albedo(float3 color, float4 vertexFresnel) { return color; }
    public static float glow(float emissive, float boosted, float3 values, float4 vertexFresnel) { return boosted + emissive; }
    public static float fresnelAlpha(float4 vertexFresnel)
    {
        return mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.y;
    }
};

/// `_deathTrap`: the glow map by Emissive Add To Albedo; the colour lit by its rim (the vertex's
/// normal's x, by Emissive 2), which also glows; the glow by the actor's emissive scale; the
/// alpha fresnel's w.
public struct VfxCloneDeathTrap : IVfxCloneForm
{
    static float rim(float4 vertexFresnel) { return saturate(normalize(vertexFresnel.xyz).x) * mat(Emissive2); }
    public static float emissive(float glowMap, float3 values, float4 vertexFresnel) { return glowMap * mat(EmissiveAddToAlbedo); }
    public static float shapeEmissive(float emissive, float alphaNoise) { return alphaNoise * emissive; }
    public static float3 albedo(float3 color, float4 vertexFresnel) { return color * rim(vertexFresnel); }
    public static float glow(float emissive, float boosted, float3 values, float4 vertexFresnel)
    {
        return values.x * ((rim(vertexFresnel) + emissive) + boosted);
    }
    public static float fresnelAlpha(float4 vertexFresnel)
    {
        return mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.w;
    }
};

/// A shadow clone in form @p F.
public struct VfxActorShadowClone<F : IVfxCloneForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 around = actor::boundsCylinderUv(VfxCloneLayout.objectPosition(i));
        float mask = sampleMap(emissiveMaskMap, matTexTransform(D4_MATTEX_CLONE_MASK, around)).x;
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, matTexTransform(D4_MATTEX_CLONE_NOISE2, around)).x;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, matTexTransform(D4_MATTEX_CLONE_NOISE1, around)).x;
        float glowMap = sampleMap(vfx::emissiveGlowMask, vfxPair(i, D4_VFX_PAIR_emissive)).x *
                        towardOne(mask, mat(CylindricalEmissiveToWhite));
        float colorNoise = saturate((noise1 * noise2) * mat(AlphaNoiseMultiplier));
        float alphaNoise = saturate((mat(AlphaNoiseMultiplier) * towardOne(noise2, mat(Noise2AlphaLerpToWhite))) *
                                    towardOne(noise1, mat(Noise1AlphaLerpToWhite)));
        float colorDissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap),
                                                sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve2)).x);
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, vfxPair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;
        float emissive = F.emissive(glowMap, values, vertexFresnel);
        float shaped = max(saturate((mat(AlphaShapeNoiseMultiplier) * colorNoise) * shape), F.shapeEmissive(emissive, alphaNoise));

        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = float2((shaped * colorDissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                                 (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
        float3 normal = i.viewNormal();
        float3 bent = normal - mat(HitFlashNormalMapInfluence) * normal;
        float fresnel = saturate(powExp2(abs(dot(normalize(-i.viewPosition()), bent)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        actor::HitFlash flash = actor::HitFlash(fresnel, i.viewPosition());

        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float2 colorUv = graded ? vfxGradientClamp(gradient) : vfxPair(i, D4_VFX_PAIR_color);
        float3 color = F.albedo(sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv).xyz, vertexFresnel);
        float3 tinted = saturate((actor::hitFlashTint() - 1.0) * flash.tintWeight + 1.0) * color;
        color = (flash.color - tinted) * saturate(flash.boosted) + tinted;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float alphaDissolve = vfx::linearDissolve(VfxLayout.dissolveAmount(i),
                                                  sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        float alphaShaped = (saturate((shape * mat(AlphaShapeNoiseMultiplier)) * alphaNoise) * alphaDissolve) *
                            F.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, alphaShaped, gap, exposure) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        float glow = F.glow(emissive, flash.boosted, values, vertexFresnel);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, alphaShaped, glow, exposure)), alpha);
    }
};
