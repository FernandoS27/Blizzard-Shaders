// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_rogueArrow` (P31): the uber graph's tested form with no shape, noise or
// gradient: its colour map, dissolve and PBR maps, and Helltide's water by the dissolve.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_VFX_PAIR_normal
#define D4_VFX_PAIR_normal 0
#endif
#ifndef D4_VFX_PAIR_roughness
#define D4_VFX_PAIR_roughness 0
#endif
#ifndef D4_VFX_PAIR_ao
#define D4_VFX_PAIR_ao 0
#endif
#ifndef D4_VFX_PAIR_color
#define D4_VFX_PAIR_color 0
#endif
#ifndef D4_VFX_PAIR_metal
#define D4_VFX_PAIR_metal 0
#endif
#ifndef D4_VFX_PAIR_dissolve
#define D4_VFX_PAIR_dissolve 0
#endif
#ifndef D4_VFX_FRESNEL
#define D4_VFX_FRESNEL 14
#endif

/// The tested forms' tail from the dissolve @p d: the alpha (the vertex's, the switches',
/// the druid's and the exposure's, then the threshold), the glow over the exposure,
/// Helltide's water by the dissolve, and the normal map's intensity.
Surface vfxDissolvedSurface(Interpolants i, float3 recolored, float d, float glow, float roughness, float metal,
                              float ao, float3 normal)
{
    float alpha = mat(UseVertexAlpha) > 0.5 ? d * i.color0().w : d;
    alpha = alpha * (mat(InvertSoftAlpha) > 0.5 ? 0.0 : 1.0);
    alpha = mat(UseAlphaSoftFadeOutDistance) > 0.5 ? 0.0 : alpha;
    float exposure = readExposure(tex151, exposureSampler);
    float ev = exposureLevel(exposure);
    alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
    alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
    alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

    float glowExposed = glow * mat(EmissiveMultiplier);
    float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / exposure : glowExposed;

    float wet = vfxWet();
    bool water = mat(RecolorForHelltideWater) > 0.5;
    float3 albedo = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();

    Surface s;
    s.albedo = water ? ((sea - albedo) + (sea * asfloat(0xBECCCCCCu)) * d) * wet + albedo : albedo;
    s.roughness = water ? wet * (0.100000001 - d) + d : roughness;
    s.metal = metal;
    s.ao = ao;
    normal = float3(normal.x * mat(NormalIntensity), normal.y * mat(NormalIntensity), (normal.z - 1.0) * mat(NormalIntensity) + 1.0);
    s.normal = rsqrt(dot(normal, normal)) * normal;
    s.emission = emission * mat(RemotePlayerAlphaFadeValue);
    s.coverage = 1.0;
    s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
    return s;
}

public struct VfxRogueArrow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_color)).xyz;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float d = vfxDissolve(i, sampleMapWith(tex94, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        float glow = vfxGlow(vfxEmissiveMask(i, VfxActorVertex.values(i)), i.texcoord(D4_VFX_FRESNEL).x);
        return vfxDissolvedSurface(i, recolored, d, glow, sampleMap(tex112, vfxPair(i, D4_VFX_PAIR_roughness)).x,
                                   sampleMap(tex116, vfxPair(i, D4_VFX_PAIR_metal)).x,
                                   sampleMapWith(tex120, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_ao)).x,
                                   unpackNormal(sampleMap(tex47, vfxPair(i, D4_VFX_PAIR_normal)).xy));
    }
};
