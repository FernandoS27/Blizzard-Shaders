// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' refracting vertex-animated actors, drawn forward (V5 round 5, fork G):
// `IGC_actor_gBuffer_vertexAnim_VAT_refract`, no maps: its colour the blood's under a
// translucency the rim and the animation texture's colour raise, lit with the probes' light
// refracted through it (nodes/vfx/pixel_lighting_glass.slang); and
// `IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract`, which refracts nothing: a smooth
// dielectric coloured by its map where it is on the screen (nodes/vfx/pixel_lighting_smooth.slang).
// Then the fog volumes. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent";
__include "graphs/vfx/actor_transparent_folded";

/// How strongly the rim and the animation's colour raise the translucency, the blood and the
/// roughness.
public static const float kVatRefractGain = 3.0;
/// The blood's rim is the view's to this power.
public static const float kVatRefractBloodPower = 5.0;
/// The glow's share of the IGC lerp.
public static const float kVatRefractGlowScale = 0.55;
/// What the translucency t leaves of the blood, exp(-2 (1 - t)), by its log2.
public static const float kVatRefractAbsorption = 2.0 * kNegLog2E; // formula

/// `IGC_actor_gBuffer_vertexAnim_VAT_refract`, its normal turned by @p F: the vertex normal's
/// rim (1 less n.v) and the animation colour's strongest channel (by Vert Color Mult R, G and B)
/// lerp Translucency Min to Max, which tints the blood (IGC_Blood_Color_1 to 2 on the rim) and
/// lets the probes' light through; Roughness to Roughness_Max on the rim; Metalness and
/// IGC_Specular_Intensity; it glows by IGC_Lerp_Min to Max on the animation's colour and Fresnel
/// Power on the rim's square (by emissive multiplier); its alpha Alpha Mul.
public struct VfxActorVatRefract<F : IVfxLitFacing> : IVfxForwardGraph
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
        float bloodRim = clamp(powExp2(rim, kVatRefractBloodPower) * kVatRefractGain, 0.0, 1.0);
        float glow = ((mat(IGCLerpMin) + rim * rim * mat(FresnelPower)) + (mat(IGCLerpMax) - mat(IGCLerpMin)) * weight) *
                     kVatRefractGlowScale * mat(EmissiveMultiplier);
        float3 through = lerp(mat(TranslucencyMin).rgb, mat(TranslucencyMax).rgb, max(edge, weight * kVatRefractGain));
        float3 blood = lerp(mat(IGCBloodColor1).rgb, mat(IGCBloodColor2).rgb, bloodRim);
        float3 color = saturate(exp2((1.0 - through) * kVatRefractAbsorption) * blood);
        float rough = saturate(lerp(mat(Roughness), mat(RoughnessMax), edge));

        pixellight::Pixel px = actorlight::pixel(P, F.turn(n, i), normalize(-P), color, saturate(mat(Metalness)), rough,
                                                 saturate(mat(IGCSpecularIntensity)));
        float3 lit = glasslight::shade(px, color * glow, true, saturate(through), 1.0, passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                             passSampler1, exposureSampler),
                      mat(AlphaMul));
    }
};

/// The screen-mapped variant's colour [inferred: tex11, read where the pixel is on the screen].
public property Texture2D<float4> vatRefractScreenMap { get { return tex11; } }

/// `IGC_AQS_1050__actor_gBuffer_vertexAnim_VAT_refract`, its vertex normal turned by @p F: a 4%
/// dielectric of Metalness and Roughness 0 in its map's colour where the pixel is on the screen
/// (v down), glowing by that colour times its luma, which is also its alpha.
public struct VfxActorVatRefractScreen<F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float2 screen = scene::screenFromPixel(i.position().xy);
        float3 sampled = sampleMap(vatRefractScreenMap, float2(screen.x, 1.0 - screen.y)).rgb;
        float luma = dot(sampled, kRec709Luma);
        float3 color = saturate(sampled);
        float3 n = F.turn(normalize(VfxLitSurfaceLayout.vertexNormal(i)), i);
        pixellight::Pixel px = pixellight::pixel(P, n, normalize(-P), color, 0.0, 0.0);
        float3 lit = smoothlight::shadeDimmed(px, color, color * luma, passSampler3, vfxLitFalloffEpsilon());
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                             passSampler1, exposureSampler),
                      luma);
    }
};
