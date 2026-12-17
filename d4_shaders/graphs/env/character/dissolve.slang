// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Actor programs cut by a dissolve: `actor_opaque_pbr_alphatest_dissolve`,
// `actor_opaque_pbr_erode`, `igc_character_gbuff_lit_pbr_erode_mask`, and
// `actor_2sided_alphatest_pbr_dissolve_Andariel`, whose dissolve maps wrap the bounds
// as a cylinder.

#include "prelude.slangh"
__include "graphs/env/character/andariel";
__include "graphs/env/igc/blood_tears";
__include "graphs/env/igc/igc";

/// EnvActorAndariel with the character dissolve in place of its own, and no vertex fade.
public struct EnvActorAndarielDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ActorPbrUvs uv = ActorPbrUvs.andarielDissolve(i);
        float3 viewNormal = i.viewNormal();
        float3 rim = viewNormal - mat(HitFlashNormalMapInfluence) * viewNormal;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);

        float fade = env::andarielFade(uv.albedo, i);
        float2 cylinderUv = env::boundsCylinder(ObjectLayout.objectPos(i).xyz);
        float eaten = saturate(toSigned(mat(CharacterDissolve)) +
                               saturate(sampleMapWith(actor::dissolveMap, dissolveNoiseSampler, cylinderUv).x));
        float swipe = saturate(sampleMapWith(actor::dissolveSwipeMap, dissolveSampler, cylinderUv).x + mat(CharacterDissolveSwipe));

        float4 texel = sampleMap(normal, uv.normal);
        float3 unpacked = unpackNormal(texel.xy);

        Surface s;
        s.albedo = lerp(mat(Color).xyz * base.rgb * hit.tint, flashColor, saturate(hit.strength));
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = 1.0;
        s.normal = env::andarielNormal(texel, unpacked);
        s.emission = env::andarielGlow(uv.emissive);
        s.coverage = 1.0;
        s.alpha = saturate(((swipe * eaten) * fade) * base.a);
        return s;
    }
};

/// `actor_opaque_pbr_alphatest_dissolve`: EnvActorPbrTwoSided's hit flash, its colour
/// unclamped, the flash's luminance added to the emissive map; the alpha a dissolve map
/// raised to a power the dissolve lowers, over a mask.
public struct EnvActorPbrDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ActorPbrUvs uv = ActorPbrUvs.dissolved(i);
        float rim = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float3 flash = actor::hitFlashColor() * (1.0 - saturate(pow(rim, mat(HitflashAddPower))));
        float3 tint = saturate(actor::hitFlashTint() + saturate(pow(rim, mat(HitflashMultPower))));
        float power = mat(AlphaDissolvePowerMax) - mat(AlphaDissolvePowerMax) * mat(AlphaDissolve);
        float dissolve = clamp(pow(sampleMapWith(actor::dissolveSwipeMap, dissolveSampler, uv.dissolve).x, power), 0.0, 1.0);
        float4 base = sampleMap(albedo, uv.albedo);

        Surface s;
        s.albedo = mat(ColorIntensity) * (tint * base.rgb + flash);
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = mat(EmissiveMultiplier) *
                     (dot(flash, kRec709Luma) + sampleMap(emissiveMaskMap, uv.emissive).x);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = dissolve * sampleMapWith(env::dissolveMaskMap, dissolveNoiseSampler, uv.dissolveNoise).x;
        return s;
    }
};

/// `actor_opaque_pbr_erode`: env::actorPbr's surface one UV pair up, a frame map (cut by
/// IGCScalarFrame) in the first; what it erodes darkens and is what the alpha test keeps.
public struct EnvActorPbrErode : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ActorPbrUvs uv = ActorPbrUvs.eroded(i);
        float3 viewNormal = i.viewNormal();
        float3 rim = viewNormal - mat(HitFlashNormalMapInfluence) * viewNormal;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 frame = sampleMap(actor::erodeMap, uv.frame);
        float eroded = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), env::kFrameScalarMin, env::kFrameScalarMax), 0.0, 1.0) *
                       (1.0 - frame.y);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 color = clamp(mat(ColorIntensity), 1.0, env::kActorPbrMaxIntensity) * lerp(hit.tint * base.rgb, flashColor, saturate(hit.strength));

        Surface s;
        s.albedo = (eroded * env::kErodeDarkening) * color + color;
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = (sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier) + hit.strength) /
                     viewExposure();
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = eroded;
        return s;
    }
};

/// `igc_character_gbuff_lit_pbr_erode_mask`: EnvIgcCharacterErode (its second detail blend
/// scaled by invLen1 first) with a mask map worn by the same frame scalar; what both wear
/// darkens (by 0.4, twentyfold) and is what the alpha test keeps.
public struct EnvIgcCharacterErodeMask : actor::IGraph
{
    /// Not the nearest float to -0.4: the game's. The wear's gain.
    static const float kDarkening = asfloat(0xBECCCCCCu), kWearGain = 20.0;

    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.characterVatAt8(i);
        IgcDetail detail = igcDetailRs1First(i, uv.detailMask, uv.detail1, uv.detail2, uv.detail3, uv.normal, uv.roughness);
        float4 frame = sampleMap(env::frameMap, uv.frame);
        float scalar = clamp(mat(IGCScalarFrame), env::kFrameScalarMin, env::kFrameScalarMax);
        float alpha = clamp(1.0 - frame.x / scalar, 0.0, 1.0) * (1.0 - frame.y);
        float mask = clamp(1.0 - sampleMap(env::erodeMaskMap, IgcUvs.erodeMask(i)).x / scalar, 0.0, 1.0);
        float3 tinted = mat(IGCColorTint).xyz * sampleMap(albedo, uv.albedo).rgb;

        actor::Surface s;
        s.albedo = (tinted * kDarkening) * ((alpha * kWearGain) * mask) + tinted;
        s.roughness = env::igcContrast(detail.rough);
        s.viewNormal = tangentToView(env::igcTilt(detail.normal, mat(IGCOverallNormalIntensity)), i);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.emission = 0.0;
        s.visible = true;
        s.alpha = mask * alpha;
        return s;
    }
};
