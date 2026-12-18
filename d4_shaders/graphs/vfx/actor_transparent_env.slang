// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit transparent env surfaces fork E left (V5 round 3, fork L6): the banners drawn forward,
// fronts on graphs/vfx/actor_transparent.slang's VfxActorTransparent. Their surfaces are the
// G-buffer banners' (graphs/env/banner/fresnel.slang: the world dye, the fresnel's colour boost,
// Helltide, the props' hit flash), faded in over the scene's depth; a scene's banner has no metal
// map, so its program folds the dielectric into its lights (VfxLitOccludedDielectric). And the
// moving eyelid (`prop_def_gbuff_basic_doublesided_eyelid_movement`), the G-buffer prop's standard
// surface drawn forward without fog (VfxActorTransparentUnfogged).

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";

/// The banners' fresnel on the vertex normal, both sides where FresnelDoubleSided, inverted
/// where FresnelInverse (EnvBannerBlueNoiseFresnel's).
float vfxLitBannerFresnel(Interpolants i)
{
    float3 view = normalize(-i.viewPosition());
    float d = dot(normalize(view), normalize(i.viewNormal()));
    float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    float fresnel = saturate(pow((1.0 - d) - (abs(d) - d) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
    return invertBy(fresnel, asSwitch(mat(FresnelInverse)));
}

/// A prop banner's sets: the blue-noise banners' (BannerLayout.blueNoise).
public struct VfxLitEnvBannerUvs : IVfxLitEnvUvs
{
    public static env::OwnUvs uvs(Interpolants i) { return BannerLayout.blueNoise(i).own; }
};

/// A scene banner's sets, which have no metal map: the albedo on TEXCOORD8.xy, the occlusion's
/// own and its second set on 9, its third set and the normal on 10, the dye's mask and the
/// roughness on 11.
public struct VfxLitEnvSceneBannerUvs : IVfxLitEnvUvs
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        env::OwnUvs u;
        u.maps.albedo = i.texcoord8().xy;
        split(i.texcoord9(), u.ao, u.maps.aoSecond);
        split(i.texcoord10(), u.maps.aoThird, u.normal);
        split(i.texcoord11(), u.maps.dyeMask, u.roughness);
        u.maps.emissive = float2(0.0, 0.0);
        u.metal = float2(0.0, 0.0);
        return u;
    }
};

/// `prop_fwd_trans_basic_alphablend_doublesided_vertanim_banner` (@p kProp) and its scene form: the
/// world-dyed albedo boosted by the fresnel (Env Fresnel Color Boost), brightened and greyed by
/// Helltide; the prop's hit flash over it, glowing by its strength, and its metal map (a scene's
/// is Metalness 0); dithered out by the vertex fade; the albedo's alpha by Alpha Scalar, faded in
/// over the scene's depth (Env Soft Alpha Distance, to Env Soft Alpha Power).
public struct VfxLitFrontBanner<U : IVfxLitEnvUvs, let kProp : bool> : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        env::OwnUvs uv = U.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv.maps.dyeMask);
        float3 color = ((mat(EnvFresnelColorBoost) - 1.0) * vfxLitBannerFresnel(i) + 1.0) *
                       (matOn(EnvWorldDyeActive) ? dyed : base.rgb);
        color = helltideDesaturate(saturate(saturate(color) * mat(EnvAlbedoBrightness)));
        float3 viewNormal = tangentToView(unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy), i);

        float glow = 0.0;
        if (kProp)
        {
            env::PropHitFlash hit = env::propHitFlash(viewNormal, i);
            float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
            float3 flashed = lerp(hit.tint * color, flashColor, saturate(hit.strength));
            bool on = matOn(EnableHitflash);
            color = on ? flashed : color;
            glow = on ? hit.strength : 0.0;
        }
        if (!fadeKept(i))
            discard;

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxLitSurface s;
        s.albedo = saturate(color);
        s.normal = viewNormal;
        s.roughness = saturate(roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp)));
        s.metal = kProp ? saturate(boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x)) : 0.0;
        s.ao = saturate(sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x);
        s.emission = s.albedo * glow;
        s.alpha = mat(AlphaScalar) * base.a *
                  powExp2(forward::softFade(gap, mat(EnvSoftAlphaDistance)), mat(EnvSoftAlphaPower));
        return s;
    }
};

/// A G-buffer env surface @p g as the light takes it: its normal map turned into the view, each
/// value saturated, its emission glowing in its albedo.
VfxLitSurface vfxLitFromSurface(Surface g, Interpolants i)
{
    VfxLitSurface s;
    s.albedo = saturate(g.albedo);
    s.normal = tangentToView(g.normal, i);
    s.roughness = saturate(g.roughness);
    s.metal = saturate(g.metal);
    s.ao = saturate(g.ao);
    s.emission = s.albedo * g.emission;
    s.alpha = g.alpha;
    return s;
}

/// `prop_def_gbuff_basic_doublesided_eyelid_movement`: the env standard surface on the props'
/// sets from TEXCOORD7 (its vertex program moves the lid), the emissive map glowing (propGlow);
/// dithered out by the vertex fade.
public struct VfxLitFrontEyelid : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        env::Uvs uv = PropLayoutAt7.uvs(i);
        float threshold = ditherThreshold(i.position().xy);
        Surface g = env::standardSurface(uv, i, threshold);
        g.emission = env::propGlow(uv.emissive, threshold);
        if (g.coverage <= 0.0)
            discard;
        return vfxLitFromSurface(g, i);
    }
};

/// VfxActorTransparent without the fog volumes: the programs that read none.
public struct VfxActorTransparentUnfogged<S : IVfxLitFront, F : IVfxLitFacing, L : IVfxLitLight> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxLitSurface s = S.surface(i);
        float3 P = i.viewPosition();
        return float4(L.shade(s, P, F.turn(normalize(s.normal), i)), s.alpha);
    }
};

/// VfxLitOccluded on a Metalness 0 surface, as the program folds it (actordielectric::shade).
public struct VfxLitOccludedDielectric : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return actordielectric::shade(px, s.albedo, s.ao, passSampler3, vfxLitFalloffEpsilon());
    }
};
