// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The inferno and the zeal afterimage (layer 22: `vfx_actor_unique_inferno`,
// `vfx_actor_unique_zeal_afterimage`, one program in two orders): an albedo map under the
// actor's hit flash, recoloured and dyed; its alpha dissolved (softened over the depth gap);
// a glow of the flash and the emissive mask by a per-pixel fresnel lerped toward the
// vertex's, plus the soft alpha. Under roots/blend/water_blend_ps.slang.

#include "prelude.slangh"

/// VfxUniqueInferno's interpolants: each map's UV and the vertex fresnel.
public struct VfxInfernoUvs
{
    public float2 albedo, ao, normal, dissolve, mask;
    public float fresnel;
    [ForceInline] public __init(Interpolants i)
    {
        albedo = i.texcoord7().xy;
        ao = i.texcoord7().zw;
        normal = i.texcoord8().xy;
        dissolve = i.texcoord8().zw;
        mask = i.texcoord9().xy;
        fresnel = i.texcoord10().x;
    }
};

/// The inferno's surface, its normal in view space.
public struct VfxUniqueInferno : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxInfernoUvs uv = VfxInfernoUvs(i);
        float3 geomNormal = i.viewNormal();
        float3 flashN = geomNormal - mat(HitFlashNormalMapInfluence) * geomNormal;
        float3 viewDir = normalize(-i.viewPosition());
        float flash = saturate(powExp2(abs(dot(viewDir, flashN)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hitFlash = actor::hitFlash();
        float tintWeight = powExp2(saturate(actor::hitFlashByMode(actor::hitFlashTintShape().y, flash)), hitFlash.y);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 tinted = saturate((actor::hitFlashTint() - 1.0) * tintWeight + 1.0) * base.xyz;
        float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 color = flashColor + tinted;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap),
                                           sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv.dissolve).x);

        // The fresnel of the normal map's normal, inverted where Fresnel Inverse is above 0.
        float3 n = tangentToView(unpackNormal(sampleMap(normal, uv.normal).xy), i);
        float nDotV = dot(normalize(viewDir), normalize(n));
        float facing = (1.0 - nDotV) - (abs(nDotV) - nDotV) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
        float fresnel = invertBy(saturate(powExp2(facing, mat(FresnelInversePower)) * mat(FresnelSlope)),
                                 saturate(ceil(mat(FresnelInverse))));
        fresnel = (uv.fresnel - fresnel) * mat(FresnelPerPixelToVertexLerp) + fresnel;

        float flashAmount = (hitFlash.w * powExp2(saturate(actor::hitFlashByMode(hitFlash.z, flash)), hitFlash.y)) * hitFlash.x;
        float flashBoosted = scene::daylight() * (flashAmount * (actor::hitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float soft = forward::softFade(gap, mat(AlphaSoftDistance));
        float softAlpha = matOn(InvertSoftAlpha) ? 1.0 - soft : soft;
        softAlpha = matOn(UseAlphaSoftFadeOutDistance) ?
                    (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) * softAlpha : softAlpha;
        float glow = (flashBoosted + sampleMap(emissiveMaskMap, uv.mask).x) * fresnel;
        float emission = mat(EmissiveMultiplier) * (softAlpha + glow);
        emission = matOn(ExposureCompensationEnabled) ? emission / viewExposure() : emission;

        float alpha = saturate(((dissolve * base.w) * mat(DruidHumanFormAlpha)) * mat(AlphaBrightnessGlobal)) * i.color1().x;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = n;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * (mat(RemotePlayerAlphaFadeValue) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);
        return s;
    }
};
