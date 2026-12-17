// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' hit flash.

#include "prelude.slangh"

namespace diablo4::env
{
/// The most ColorIntensity scales the actors' PBR colour by.
static const float kActorPbrMaxIntensity = 100.0;

/// How much of a fresnel a hit flash rides, by its actor::HitFlashFresnel @p mode.
float hitFlashRide(float mode, float fresnel)
{
    float ride = 1.0;
    if (mode > actor::HitFlashFresnel.Fresnel)
        ride = 1.0 - fresnel;
    else if (mode == actor::HitFlashFresnel.Fresnel)
        ride = fresnel;
    return ride;
}

/// The hit flash a prop takes when struck: a rim (the normal map's share set
/// by HitFlashNormalMapInfluence) drives a colour laid over the albedo, a tint
/// multiplied into it and a glow added to the emission.
struct PropHitFlash
{
    float strength;  ///< the flash colour's share, unclamped; also added to the emission
    float3 tint;     ///< multiplies the albedo
};

PropHitFlash propHitFlash(float3 viewNormal, Interpolants i)
{
    float3 n = i.viewNormal();
    float3 view = normalize(-i.viewPosition());
    float3 blended = normalize(float3(viewNormal.z * n.xy + viewNormal.xy * n.z, viewNormal.z * n.z));
    float3 rimNormal = lerp(n, blended, mat(HitFlashNormalMapInfluence));
    float fresnel = saturate(pow(abs(dot(view, rimNormal)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

    float4 flash = actor::hitFlash(), shape = actor::hitFlashTintShape();
    PropHitFlash h;
    h.strength = flash.w * pow(saturate(hitFlashRide(flash.z, fresnel)), flash.y) * flash.x;
    h.strength = lerp(h.strength, h.strength * (shape.z + 1.0), scene::daylight());
    h.tint = saturate(lerp(float3(1.0, 1.0, 1.0), actor::hitFlashTint(), pow(saturate(hitFlashRide(shape.y, fresnel)), flash.y)));
    return h;
}

/// The hit flash laid on a finished prop surface, where EnableHitflash says:
/// its colour over the tinted albedo, its strength added to the emission when
/// @p glows.
void propHitFlashOn(inout Surface s, Interpolants i, bool glows = true)
{
    PropHitFlash hit = propHitFlash(tangentToView(s.normal, i), i);
    float3 flashColor = float3(0.0, 0.0, 0.0);
    if (matOn(ColorHitflashEnabled))
        flashColor = actor::hitFlashColor();
    float3 flashed = lerp(hit.tint * s.albedo, flashColor, saturate(hit.strength));
    bool on = matOn(EnableHitflash);
    s.albedo = on ? flashed : s.albedo;
    s.emission = on && glows ? s.emission + hit.strength : s.emission;
}

/// The hit flash with its rim taken from @p viewNormal (the blue-noise props
/// pass their normal through the tangent frame twice).
void propHitFlashWith(inout Surface s, float3 viewNormal, Interpolants i)
{
    PropHitFlash hit = propHitFlash(viewNormal, i);
    float3 flashColor = float3(0.0, 0.0, 0.0);
    if (matOn(ColorHitflashEnabled))
        flashColor = actor::hitFlashColor();
    float3 flashed = lerp(hit.tint * s.albedo, flashColor, saturate(hit.strength));
    bool on = matOn(EnableHitflash);
    s.albedo = on ? flashed : s.albedo;
    s.emission = on ? s.emission + hit.strength : s.emission;
}

/// The props' hit flash for a rim already computed (propHitFlash's tail).
PropHitFlash propHitFlashAt(float fresnel)
{
    float4 flash = actor::hitFlash(), shape = actor::hitFlashTintShape();
    PropHitFlash hit;
    hit.strength = flash.w * pow(saturate(hitFlashRide(flash.z, fresnel)), flash.y) * flash.x;
    hit.strength = lerp(hit.strength, hit.strength * (shape.z + 1.0), scene::daylight());
    hit.tint = saturate(lerp(float3(1.0, 1.0, 1.0), actor::hitFlashTint(), pow(saturate(hitFlashRide(shape.y, fresnel)), flash.y)));
    return hit;
}
} // namespace diablo4::env
