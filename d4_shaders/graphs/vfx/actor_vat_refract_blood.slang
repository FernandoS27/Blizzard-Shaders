// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract`'s second pass, over its screen-mapped
// first: VfxActorVatRefract's refracting glass in one blood, which has no red
// (nodes/vfx/pixel_lighting_blood.slang).

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent";
__include "graphs/vfx/actor_transparent_folded";
__include "graphs/vfx/actor_vat_refract";

/// The blood at full depth.
static const float3 kVatRefractBlood = float3(0.0, 0.006585, 0.047776);

/// As VfxActorVatRefract, its normal turned by @p F, but for the blood's colour.
public struct VfxActorVatRefractBlood<F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float3 vat = VfxLitSurfaceLayout.animatedColor(i).xyz;
        float weight = max(max(mat(VertColorMultR) * vat.x, mat(VertColorMultG) * vat.y), mat(VertColorMultB) * vat.z);
        float3 n = normalize(VfxLitSurfaceLayout.vertexNormal(i));
        // The rim's own normalize of the unit view direction.
        float rim = 1.0 - dot(normalize(normalize(-P)), n);
        float edge = clamp(powExp2(rim, 1.0) * kVatRefractGain, 0.0, 1.0);
        float glow = ((mat(IGCLerpMin) + rim * rim * mat(FresnelPower)) + (mat(IGCLerpMax) - mat(IGCLerpMin)) * weight) *
                     kVatRefractGlowScale * mat(EmissiveMultiplier);
        float3 through = lerp(mat(TranslucencyMin).rgb, mat(TranslucencyMax).rgb, max(edge, weight * kVatRefractGain));
        float3 color = saturate(exp2((1.0 - through) * kVatRefractAbsorption) * kVatRefractBlood);
        float rough = saturate(lerp(mat(Roughness), mat(RoughnessMax), edge));

        pixellight::Pixel px = actorlight::pixel(P, F.turn(n, i), normalize(-P), color, saturate(mat(Metalness)), rough,
                                                 saturate(mat(IGCSpecularIntensity)));
        float3 lit = bloodlight::shade(px, color * glow, saturate(through), passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                             passSampler1, exposureSampler),
                      mat(AlphaMul));
    }
};
