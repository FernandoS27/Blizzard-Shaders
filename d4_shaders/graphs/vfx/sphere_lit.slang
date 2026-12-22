// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The colour the distortion spheres lay over the scene they bent (their pass 1; pass 0 is
// graphs/screen/distortion_sphere.slang and legacy_sphere.slang): `vfx_actor_distortionSphere`,
// its `_hitflash` form and `distortionSphere_lit`. Each shows a mirror ball's picture where the
// view reflects off it, recoloured as the skinned uber's, on a fully rough dielectric lit by
// roughlight. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_rough_lit";
__include "graphs/screen/distortion_sphere";
__include "graphs/vfx/actor_transparent_folded";

/// The place of unit direction @p r in a mirror ball's picture, about its middle.
public float2 vfxMirrorBall(float3 r)
{
    return r.xy * (0.5 / sqrt((r.x * r.x + r.y * r.y) + (r.z + 1.0) * (r.z + 1.0)));
}

/// @p color by the vertex colour where Use Vertex Color says and by Color Global Tint, recoloured
/// as the skinned uber's.
public float3 vfxTintedRecolor(Interpolants i, float3 color)
{
    color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
    return vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
}

/// What an effect glows by: @p glow by Emissive Multiplier, over the view's @p exposure where
/// Exposure Compensation Enabled says, faded for a remote player.
public float vfxExposedGlow(float glow, float exposure)
{
    float glowing = glow * mat(EmissiveMultiplier);
    return (matOn(ExposureCompensationEnabled) ? glowing / exposure : glowing) * mat(RemotePlayerAlphaFadeValue);
}

/// @p recolored tinted for a hostile player and wet by Helltide's water, darker by @p body.
public float3 vfxWetTinted(float3 recolored, float body)
{
    float3 tinted = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();
    return matOn(RecolorForHelltideWater) ? ((sea - tinted) + (sea * vfx::kWaterDarken) * body) * vfxWet() + tinted : tinted;
}

/// What the sphere takes from a hit.
public interface IVfxSphereHit
{
    /// @p albedo and @p emission, flashing.
    static void flash(Interpolants i, inout float3 albedo, inout float emission);
}

public struct VfxSphereUnhit : IVfxSphereHit
{
    public static void flash(Interpolants i, inout float3 albedo, inout float emission) {}
};

/// `_hitflash`: the actor's hit flash where Enable Hitflash says, its fresnel on the vertex normal,
/// which Hit Flash NormalMap Influence shortens (there is no map to lean it toward).
public struct VfxSphereHitFlash : IVfxSphereHit
{
    public static void flash(Interpolants i, inout float3 albedo, inout float emission)
    {
        float3 P = i.viewPosition();
        float3 N = i.viewNormal();
        float fresnel = saturate(powExp2(abs(dot(rsqrt(dot(-P, -P)) * P, N - mat(HitFlashNormalMapInfluence) * N)),
                                         mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        actor::HitFlash hit = actor::HitFlash(fresnel, P);
        float3 tinted = saturate((actor::hitFlashTint() - 1.0) * hit.tintWeight + 1.0) * albedo;
        if (matOn(EnableHitflash))
        {
            albedo = (hit.color - tinted) * saturate(hit.boosted) + tinted;
            emission = emission + hit.boosted;
        }
    }
};

/// `vfx_actor_distortionSphere`: the mirror ball seen from behind, glowing by the actor's emissive
/// scale; its alpha the vertex's fresnel, through the rough lit forms' tail. @p H is what it takes
/// from a hit. No fog.
public struct VfxDistortionSphereLit<H : IVfxSphereHit> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        // The game normalizes the unit view direction once more.
        float3 eye = normalize(P * rsqrt(dot(-P, -P)));
        float2 ball = vfxMirrorBall(reflect(eye, normalize(i.viewNormal())));
        float3 color = sampleMap(vfx::mirrorBallMap, float2(0.5 - ball.x, ball.y + 0.5)).xyz;
        float shown = DistortionSphereLayout.fresnel(i);
        float exposure = viewExposure();
        float3 albedo = vfxWetTinted(vfxTintedRecolor(i, color), shown);
        float emission = vfxExposedGlow(VfxActorSkinned.values(i).x, exposure);
        H.flash(i, albedo, emission);
        albedo = saturate(albedo);
        pixellight::Pixel px = pixellight::pixel(P, normalize(i.viewNormal()), normalize(-P), albedo, 0.0, 1.0);
        float3 lit = roughlight::shade(px, albedo, albedo * emission, passSampler3, vfxLitFalloffEpsilon());
        return float4(lit, vfxRoughLitAlpha(i, shown, exposure));
    }
};

/// `distortionSphere_lit`: the mirror ball, glowing by Emissive; its alpha the rim of Fresnel Color
/// Power by the color pass's own multiplier and the draw's fade.
public struct VfxLitFrontMirrorSphere : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float3 P = i.viewPosition();
        // The game normalizes the unit view direction once more.
        float2 ball = vfxMirrorBall(reflect(normalize(-normalize(-P)), normalize(i.viewNormal())));
        float3 recolored = vfxTintedRecolor(i, sampleMap(vfx::mirrorBallMap, 0.5 - ball).xyz);
        float rim = saturate(powExp2(1.0 - abs(dot(normalize(-P), i.viewNormal())), mat(FresnelColorPower)));
        VfxLitSurface s;
        s.albedo = saturate(vfxHostileTint(recolored));
        s.normal = i.viewNormal();
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = s.albedo * vfxExposedGlow(mat(Emissive), viewExposure());
        s.alpha = (mat(ColorPassAlphaMultiplier) * i.color1().x) * rim;
        return s;
    }
};
