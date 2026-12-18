// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' small forward surfaces (V5 round 3, fork H): `igc_actor_gbuff_alphablend_emissive_pbr`,
// an albedo tinted and glowing by its AO; `igc_atmo_gradient_no_light`, a flat colour whose
// alpha a mask contrasts; `igc_sixD_master`, a volume lit from six sides by its map's channels.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// Where the alpha-blended IGC actor's vertex program leaves the albedo's UV (TEXCOORD8.xy) and
/// the AO's (zw).
public struct VfxIgcEmissiveUvs
{
    [ForceInline] public static float2 albedo(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 occlusion(Interpolants i) { return i.texcoord8().zw; }
};

/// Where the atmosphere's gradient reads its mask (TEXCOORD8.xy) and the vertex's own (TEXCOORD7.x).
public struct VfxIgcAtmoLayout
{
    [ForceInline] public static float2 maskUv(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float vertexMask(Interpolants i) { return i.texcoord7().x; }
};

/// Where the six-way volume reads its light map (TEXCOORD7.xy) and its alpha map (zw).
public struct VfxSixDUvs
{
    [ForceInline] public static float2 light(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 alpha(Interpolants i) { return i.texcoord7().zw; }
};

/// The power the six-way light is raised to (0.454, near 1 / 2.2).
static const float kSixDGamma = 0.454;

/// `igc_actor_gbuff_alphablend_emissive_pbr`: the albedo toward IGC Color Tint (by its w),
/// glowing by the AO (by emissive multiplier); fogged. Its alpha the albedo's by Alpha Multipler.
public struct VfxIgcEmissive : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 base = sampleMap(albedo, VfxIgcEmissiveUvs.albedo(i));
        float glow = sampleMap(ao, VfxIgcEmissiveUvs.occlusion(i)).x;
        float4 tint = mat(IGCColorTint);
        float3 color = (tint.xyz - base.xyz) * tint.w + base.xyz;
        color = ((glow * color) * mat(EmissiveMultiplier)) * scene::emissionScale() + color;
        return float4(VfxBlendFogPlain.apply(i, color), base.w * mat(AlphaMultipler));
    }
};

/// `igc_atmo_gradient_no_light`: Color glowing by Emissive; its alpha the vertex's mask toward
/// the map's red (by Alpha 1), both raised to Mask Contrast, by emissive multiplier [as named].
public struct VfxIgcAtmoGradient : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float mapped = powExp2(sampleMap(albedo, VfxIgcAtmoLayout.maskUv(i)).x, mat(MaskContrast));
        float fromVertex = powExp2(VfxIgcAtmoLayout.vertexMask(i), mat(MaskContrast));
        float alpha = (mat(Alpha1) * (mapped - fromVertex) + fromVertex) * mat(EmissiveMultiplier);
        float3 color = mat(Color).xyz;
        return float4((color * mat(Emissive)) * scene::emissionScale() + color, alpha);
    }
};

/// `igc_sixD_master`: a volume lit from six sides [inferred], its light map's green by
/// IGC_sixD_left, red by right and blue by top, raised to kSixDGamma and by igc_volume_brightness;
/// fogged. Dithered out where the scene is nearer than IGC_Soft_DistanceFallback behind it, or the
/// vertex's red is low. Its alpha the light map's (Use Color Textures Alpha Channel) or the alpha
/// map's red, by igc_volume_density.
public struct VfxIgcSixD : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 light = sampleMap(albedo, VfxSixDUvs.light(i));
        float3 lit = (mat(IGCSixDRight).xyz * light.x + mat(IGCSixDLeft).xyz * light.y) + mat(IGCSixDTop).xyz * light.z;
        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(IGCSoftDistanceFallback));
        float kept = soft < ditherNoise(i.position().xy) ? 0.0 : 1.0;
        float alphaMap = sampleMap(vfx::volumeAlphaMap, VfxSixDUvs.alpha(i)).x;
        float alpha = (matOn(UseColorTexturesAlphaChannel) ? light.w : alphaMap) * mat(IgcVolumeDensity);
        float3 color = powExp2(lit, kSixDGamma) * mat(IgcVolumeBrightness);
        if (!(kept * i.color0().x > 0.5))
            discard;
        return float4(VfxBlendFogPlain.apply(i, color), alpha);
    }
};
