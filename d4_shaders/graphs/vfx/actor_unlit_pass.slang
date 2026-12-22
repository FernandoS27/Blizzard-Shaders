// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The short unlit colours laid over a first pass: `goatman_corrupted`'s hit flash,
// `particle_actor_shockWave`'s mirror ball over the scene its pass 0 bent, and the glow inside
// `vfx_actor_unique_zeal_afterimage`. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/sphere_lit";

/// `goatman_corrupted`: the actor's hit flash colour, over what does not face the camera.
public struct VfxHitFlashOverlay : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float facing = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        return float4(actor::hitFlashColor(), 1.0 - saturate(powExp2(facing, mat(HitflashAddPower))));
    }
};

/// `particle_actor_shockWave`: a mirror ball's picture where the view reflects off the wave, glowing
/// by its own red; its alpha the rim of Fresnel Color Power. No fog.
public struct VfxShockWaveMirror : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 toEye = normalize(-i.viewPosition());
        float3 N = i.viewNormal();
        float rim = saturate(powExp2(1.0 - abs(dot(toEye, N)), mat(FresnelColorPower)));
        // The game normalizes the unit view direction once more.
        float2 ball = vfxMirrorBall(reflect(normalize(-toEye), normalize(N)));
        float3 color = sampleMap(vfx::mirrorBallMap, float2(ball.x + 0.5, 0.5 - ball.y)).xyz;
        float3 glow = ((1.0 / viewExposure()) * color.x) * color;
        return float4(glow * scene::emissionScale() + color, (mat(ColorPassAlphaMultiplier) * i.fade()) * rim);
    }
};

/// Where the zeal afterimage's vertex program leaves its glow (VfxActorInnerGlowRaw).
public struct VfxInnerGlowLayout
{
    [ForceInline] public static float glow(Interpolants i) { return i.texcoord7().x; }
};

/// `vfx_actor_unique_zeal_afterimage`: Color - Glow Color, recoloured and dyed as the skinned
/// uber's, as thick as the vertex's inner glow by Intensity Internal Glow. Dithered out by the
/// draw's fade and by a remote player's.
public struct VfxZealInnerGlow : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        if (!fadeKept(i))
            discard;
        float3 painted = mat(ColorGlowColor).xyz;
        painted = matOn(UseVertexColor) ? painted * i.color0().xyz : painted;
        float3 color = vfxHostileTint(vfxRecolor<VfxActorSkinned>(painted * mat(ColorGlobalTint).xyz));
        color = matOn(ExposureCompensationEnabled) ? color / viewExposure() : color;
        float emission = (mat(GlowEmissiveMul) * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);

        float inner = (mat(IntensityInternalGlow) * VfxInnerGlowLayout.glow(i)) * mat(DruidHumanFormAlpha);
        float alpha = forward::thresholded(saturate(inner * mat(AlphaBrightnessGlobal)) * i.fade());
        alpha = alpha * (mat(RemotePlayerAlphaFadeValue) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);
        // The vertex passes no view position, so the fog has no ray to look into the sun along.
        float3 lit = (color * emission) * scene::emissionScale() + color;
        return float4(forward::fogged(lit, i.fog().x, VfxForwardLayout.fogDensity(i), float3(0.0, 0.0, 0.0)), alpha);
    }
};
