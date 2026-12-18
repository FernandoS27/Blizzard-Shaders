// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The ghosts drawn forward (V5 round 3, fork C): monsters, items and mounts seen through, and the
// surfaces that draw nothing over the scene. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

#ifndef D4_MATTEX_GHOST_NOISE
#define D4_MATTEX_GHOST_NOISE 0
#endif
#ifndef D4_VFX_PAIR_innerNormal
#define D4_VFX_PAIR_innerNormal 0
#endif

/// Where the ghosts' vertex programs leave what their pixel programs read.
public struct ActorGhostLayout
{
    /// The material's UV set (TEXCOORD8.xy).
    [ForceInline] public static float2 uv(Interpolants i) { return i.texcoord8().xy; }
    /// The object-space position (TEXCOORD7.xyz).
    [ForceInline] public static float3 objectPosition(Interpolants i) { return i.texcoord7().xyz; }
};

/// `DoNotRender`, `scene_fwd_emis_ghost`: black, wholly transparent.
public struct ActorGhostHidden : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i) { return float4(0.0, 0.0, 0.0, 0.0); }
};

/// `npc_mirage`: as ActorGhostHidden, cut where the albedo's alpha is half or under.
public struct ActorGhostMirage : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        portableClip(sampleMap(albedo, ActorGhostLayout.uv(i)).w > 0.5 ? 1.0 : -1.0);
        return float4(0.0, 0.0, 0.0, 0.0);
    }
};

namespace diablo4::ghost
{
/// The ghosts' fresnel: 1 - N.V (or 1 - |N.V| where Fresnel Double Sided is on) to @p power;
/// the normal map's on the mesh's tangent frame at set @p uv.
float mappedFresnel(Interpolants i, float2 uv, float power)
{
    return ghost::facing(i, unpackNormal(sampleMap(normal, uv).xy), power);
}

/// mappedFresnel of the tangent-space normal @p tangentNormal.
float facing(Interpolants i, float3 tangentNormal, float power)
{
    float3 n = normalize(tangentToView(tangentNormal, i));
    float3 v = normalize(normalize(-i.viewPosition()));
    float nDotV = dot(v, n);
    float twoSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    return powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * twoSided, power);
}

/// The noise @p noise's ramp fresnel (the fresnel by 0.7 to 1 of it) and fade (0.1 to 1 as the
/// fresnel by it squares toward 1).
float2 noiseShade(float fresnel, float noise)
{
    float ramp = (clamp(noise, 0.0, 1.0) * kGhostNoiseRange + kGhostNoiseFloor) * fresnel;
    float lit = fresnel * noise;
    return float2(ramp, clamp(1.0 - lit * lit, 0.0, 1.0) * kGhostFadeRange + kGhostFadeFloor);
}

/// The turn around the actor's up axis, 0..1, of the object-space position (TEXCOORD7) within
/// the bounds (x), and its height from the top (y).
float2 polarUv(Interpolants i)
{
    float3 low = actor::boundsMin().xyz;
    float3 p = (ActorGhostLayout.objectPosition(i) - low) / (actor::boundsMax().xyz - low);
    return float2(angleTurns(toSigned(p.y), toSigned(p.x)), 1.0 - p.z);
}
} // namespace diablo4::ghost

/// What `monster_ghost2`'s noise makes of the fresnel: the fresnel its colour ramp reads (x) and
/// the alpha's fade (y).
public interface IActorGhostNoise
{
    static float2 shade(Interpolants i, float fresnel);
}

/// Perm 0: none.
public struct ActorGhostNoiseOff : IActorGhostNoise
{
    public static float2 shade(Interpolants i, float fresnel) { return float2(fresnel, 1.0); }
};

static const float kGhostNoiseFloor = 0.7;
static const float kGhostNoiseRange = 0.3;
static const float kGhostFadeFloor = 0.1;
static const float kGhostFadeRange = 0.9;

/// Perm 3: the noise on its UV set.
public struct ActorGhostNoiseMapped : IActorGhostNoise
{
    public static float2 shade(Interpolants i, float fresnel)
    {
        return ghost::noiseShade(fresnel, sampleMapWith(actor::noiseMap, dissolveSampler, vfxPair(i, D4_VFX_PAIR_noise1)).x);
    }
};

/// Perm 6: the noise around the actor (ghost::polarUv), through its CBMatTex transform.
public struct ActorGhostNoisePolar : IActorGhostNoise
{
    public static float2 shade(Interpolants i, float fresnel)
    {
        float2 uv = matTexTransform(D4_MATTEX_GHOST_NOISE, ghost::polarUv(i));
        return ghost::noiseShade(fresnel, sampleMapWith(actor::noiseMap, dissolveSampler, uv).x);
    }
};

static const float kGhostColorFresnelScale = 4.0;

/// `monster_ghost2`, `monster_ghost_hollowSwipe`: the alpha alone (the colour black), for the
/// prepass. The colour fresnel's ramp from Ramp Color Low through Ghost Color (at Ramp Color Mid
/// Pos) to Ramp Color Hi (their w), by the vertex's red, the dissolve's (sharpened by Alpha
/// Dissolve Harshness), the opacity map, the soft edge and Alpha Dissolve's own cut; the albedo's
/// alpha over it plus Ghost Prepass Alpha Boost.
public struct ActorGhostPrepass<N : IActorGhostNoise> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float fresnel = saturate(ghost::mappedFresnel(i, vfxPair(i, D4_VFX_PAIR_normal), mat(GhostColorFresnelPower)) *
                                 kGhostColorFresnelScale);
        float2 shade = N.shade(i, fresnel);
        float2 dissolveUv = vfxPair(i, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, dissolveSampler, dissolveUv).x;
        float harshness = mat(AlphaDissolveHarshness);
        float amount = (1.0 / harshness + 1.0) * VfxLayout.dissolveAmount(i) - 1.0;
        float dissolve = saturate(harshness * (amount + saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)))));
        float mid = mat(RampColorMidPos);
        float low = (mat(GhostColor).w - mat(RampColorLow).w) * (shade.x / mid) + mat(RampColorLow).w;
        float high = (mat(RampColorHi).w - mat(GhostColor).w) * ((shade.x - mid) / (1.0 - mid)) + mat(GhostColor).w;
        float cut = saturate(toSigned(mat(AlphaDissolve)) + sampleMapWith(vfx::dissolveMap, dissolveSampler, dissolveUv).x);
        float mask = sampleMap(actor::opacityMap, vfxPair(i, D4_VFX_PAIR_mask)).x;
        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(GhostSoftAlpha));
        float ramp = shade.x >= mid ? high : low;
        float alpha = saturate(((((((ramp * i.color0().x) * dissolve) * mask) * soft) * cut) * shade.y) * mat(GhostAlphaScalar));
        float opacity = sampleMap(albedo, vfxPair(i, D4_VFX_PAIR_color)).w;
        return float4(0.0, 0.0, 0.0, mad(opacity, alpha, mat(GhostPrepassAlphaBoost)));
    }
};

static const float kGhostAlphaFresnelScale = 0.85;

/// `monster_ghost`, `item_ghost`, `mount_ghost`: nothing drawn, cut where the albedo's alpha by the
/// ghost's alpha plus Ghost Prepass Alpha Boost is half or under. The alpha: the fade's square by
/// the vertex's red, by 1 - the alpha fresnel, Alpha Dissolve's cut and the soft edge.
public struct ActorGhostCut : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float fresnel = saturate(1.0 - saturate(ghost::mappedFresnel(i, vfxPair(i, D4_VFX_PAIR_normal), mat(GhostAlphaFresnelPower)) *
                                                kGhostAlphaFresnelScale));
        float cut = saturate(toSigned(mat(AlphaDissolve)) + sampleMapWith(vfx::dissolveMap, dissolveSampler,
                                                                          vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        float fade = sampleMap(actor::ghostFadeMap, float2(0.0, 0.0)).x;
        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(GhostSoftAlpha));
        float alpha = saturate(((((fade * fade) * i.color0().x) * fresnel) * cut) * exp2(log2(soft)) * mat(GhostAlphaScalar));
        float opacity = sampleMap(albedo, vfxPair(i, D4_VFX_PAIR_color)).w;
        float kept = opacity * alpha + mat(GhostPrepassAlphaBoost);
        portableClip(kept > 0.5 ? 1.0 : -1.0);
        return float4(0.0, 0.0, 0.0, 0.0);
    }
};

/// `mount_ghost_armor`'s rim: 1 - the doubled fresnel, from 0.25 up.
static const float kGhostArmorRimScale = 0.75;
static const float kGhostArmorRimFloor = 0.25;
/// The dye mask's share, lerped by the rim toward kGhostArmorRimTop, less kGhostArmorDrop.
static const float kGhostArmorMaskScale = 0.625;
static const float kGhostArmorRimTop = 1.6;
static const float kGhostArmorDrop = 1.15;
static const float kGhostArmorNoiseScale = 1.5;

/// `mount_ghost_armor`: nothing drawn, cut where its alpha plus Ghost Prepass Alpha Boost is half
/// or under. The normal map and the inner normal map (`47`) blended by the world dye mask; their
/// fresnel's rim lerps the mask from its share toward kGhostArmorRimTop, plus the noise mask
/// (`93`) thrown by the distortion map's (`105`) UV.
public struct ActorGhostArmorCut : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float mask = sampleMap(worldDyeMask, vfxPair(i, D4_VFX_PAIR_mask)).x;
        float3 inner = unpackNormal(sampleMap(actor::innerNormalMap, vfxPair(i, D4_VFX_PAIR_innerNormal)).xy);
        float3 outer = unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        float fresnel = ghost::facing(i, (inner - outer) * mask + outer, 1.0);
        float2 thrown = toSigned(sampleMapWith(actor::distortionMap, dissolveSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy);
        float noise = sampleMap(actor::noiseMaskMap, float2(mat(UVDistortion1UStrength) * thrown.x,
                                                            thrown.y * mat(UVDistortion1VStrength))).x;
        float rim = (1.0 - saturate(fresnel * 2.0)) * kGhostArmorRimScale + kGhostArmorRimFloor;
        float share = mask * kGhostArmorMaskScale;
        float alpha = saturate(((share - kGhostArmorDrop) + rim * (kGhostArmorRimTop - share)) + noise * kGhostArmorNoiseScale);
        float kept = alpha + mat(GhostPrepassAlphaBoost);
        portableClip(kept > 0.5 ? 1.0 : -1.0);
        return float4(0.0, 0.0, 0.0, 0.0);
    }
};

/// `actor_transparent_ghost`'s albedo brightness: (green by 5, blue, red by 2) over 4.
static const float kGhostGreenWeight = 5.0;
static const float kGhostBrightnessScale = 0.25;
static const float kGhostHitFlashMax = 500.0;
static const float kGhostGlowScale = 10.0;

/// `actor_transparent_ghost`: the albedo's brightness by Contrast along the gradient (`89`), lit
/// by the hit flash's tint plus the rim (the fresnel, |N.V| to Fresnel Power, toward its
/// inverse by Fresnel Inverse) by the fresnel, plus the hit flash's colour by the rest of the
/// rim; ten times over, glowing by Emissive Multiplier, then the fog. Alpha: the albedo's by
/// Alpha Brightness Global and the fresnel.
public struct ActorTransparentGhost : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float facing = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float4 color = sampleMap(albedo, ActorGhostLayout.uv(i));
        float fresnel = clamp(powExp2(facing, mat(FresnelPower)), 0.0, 1.0);
        float bright = clamp((((color.y * kGhostGreenWeight + color.z) + color.x * 2.0) * kGhostBrightnessScale) * mat(Contrast),
                             0.0, 1.0);
        float rim = (fresnel - (1.0 - fresnel)) * mat(FresnelInverse) + (1.0 - fresnel);
        float flash = clamp(mat(HitflashIntensity), 1.0, kGhostHitFlashMax);
        float3 gradient = sampleMapWith(vfx::gradientMap, gradientSampler, float2(bright, 0.0)).xyz;
        float3 lit = ((actor::hitFlashTint() + powExp2(rim, 1.0)) * fresnel) * gradient + (flash * (1.0 - rim)) * actor::hitFlashColor();
        float3 glow = lit * kGhostGlowScale;
        float alpha = (mat(AlphaBrightnessGlobal) * color.w) * fresnel;
        return float4(VfxBlendFogPlain.apply(i, (mat(EmissiveMultiplier) * glow) * scene::emissionScale() + glow), alpha);
    }
};
