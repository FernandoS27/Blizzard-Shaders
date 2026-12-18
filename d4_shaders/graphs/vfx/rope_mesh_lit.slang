// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit mesh rope (V5 round 3, fork L2): `vfx_ropeOrTrail_blend_textureSet1_lit_pbr`, a rope
// drawn as a mesh whose maps all read one UV set (its base or per-meter pair, from TEXCOORD8:
// D4_VFX_PAIR_color, D4_VFX_PAIR_colorPM). The lit trail's (graphs/vfx/trail_lit.slang) colour,
// alpha, glow and light on the colour, shape, noise, normal, metal and roughness maps. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";

namespace diablo4::vfx
{
/// The normal map's xy lean from this flat value toward the map's by normal strength lerp
/// [inferred]; the program folds the map's -1 into the flat's low end.
static const float kRopeFlatNormal = asfloat(0x3E60C9DAu);
static const float kRopeFlatNormalLow = asfloat(0xBF9C193Bu); // formula: -1 - kRopeFlatNormal, as the program rounds it
} // namespace diablo4::vfx

/// The colour map by the vertex's colour, recoloured as the uber's (its dye along the map's
/// luma) and tinted for a hostile player; the shape by the noise as the alpha, the exposure's,
/// the soft edge's, Alpha Brightness Global's and the vertex's; the rope's glow over the
/// exposure; the normal map leaned by normal strength lerp and Normal Intensity, the metal and
/// roughness maps; lit per pixel (pixellight::shade), then fogged with the volumes.
public struct VfxMeshRopeLit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVColor1), D4_VFX_PAIR_colorPM, D4_VFX_PAIR_color);
        float3 map = sampleMap(vfx::colorMap, uv).xyz;
        float3 recolored = vfxHostileTint(vfx::uberRecolor(map * i.color0().xyz, lumaRec709(map)));
        float3 albedo = saturate(recolored);

        float exposure = viewExposure();
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float shaped = sampleMap(vfx::shapeMap, uv).x * sampleMap(vfx::noiseMap1, uv).x;
        float alpha = saturate((shaped * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);
        float glow = mat(RemotePlayerAlphaFadeValue) * (VfxRopeLayout.values(i).x / exposure);

        float2 texel = sampleMap(vfx::normalMap, uv).xy;
        float strength = mat(NormalStrengthLerp);
        float2 leaned = (texel * 2.0 + vfx::kRopeFlatNormalLow) * strength + vfx::kRopeFlatNormal;
        float3 n = float3(mat(NormalIntensity) * leaned,
                          ((unpackNormal(texel).z - 1.0) * strength) * mat(NormalIntensity) + 1.0);
        float3 P = i.viewPosition();
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo,
                                                 saturate(sampleMap(metal, uv).x), saturate(sampleMap(roughness, uv).x));
        float3 lit = pixellight::shade(px, albedo * glow, vfxNoiseSampler);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
