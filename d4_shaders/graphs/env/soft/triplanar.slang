// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_triplanar_dirShrink_narrowAlpha`: the triplanar surface (EnvTriplanar)
// laid over the G-buffer, undithered, covering by a narrow soft edge (a twentieth of a unit)
// times the shrink's fade, where the geometry's normal turns from EnvShrinkDir. Its
// permutation 2 shades the albedo velvet as EnvSceneFuzzy does, facing EnvFuzzyDir.

#include "prelude.slangh"
__include "graphs/env/scene/triplanar";

namespace diablo4::soft
{
/// The narrow soft edge's reach, inverted: full cover a twentieth of a unit in front of the
/// G-buffer's depth.
static const float kNarrowEdgeScale = 20.0;

/// The narrow edge times the shrink's fade (EnvTriplanarShrink's).
float narrowShrinkAlpha(Interpolants i)
{
    float3 n = viewToWorld(i.viewNormal());
    float facing = dot(n, float3(mat(EnvShrinkDirX), mat(EnvShrinkDirY), mat(EnvShrinkDirZ)));
    float fade = pow(saturate(pow(facing, mat(ShrinkDirectionalPower)) + mat(ShrinkDirectionalBias)), mat(EnvFadePower));
    return saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * kNarrowEdgeScale) * fade;
}

/// EnvTriplanar's albedo: the map on the world's three planes at @p p, blended by how much
/// @p n faces each.
float3 triplanarAlbedo(float3 p, float3 n, float power)
{
    return lerp(lerp(sampleMap(albedo, p.yz).xyz, sampleMap(albedo, p.xz).xyz, pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power)),
                sampleMap(albedo, p.yx).xyz, pow(abs(dot(n, float3(0.0, 0.0, 1.0))), power));
}

/// sceneFuzzyOn's velvet on @p c, its facing leaning toward EnvFuzzyDir (the bias, power and
/// opacity of the fuzzy_directional rows) instead of 1.
float3 triplanarFuzzy(float3 c, float3 viewNormal, Interpolants i)
{
    float ndv = dot(normalize(-i.viewPosition()), viewNormal);
    float toward = env::facingMask(float3(mat(EnvFuzzyDirX), mat(EnvFuzzyDirY), mat(EnvFuzzyDirZ)), viewToWorld(viewNormal),
                                   mat(FuzzyDirectionalBias), mat(FuzzyDirectionalPower)) *
                   mat(FuzzyDirectionalOpacity);
    float facing = lerp(ndv, toward, mat(EnvFuzzyShadingDirectionalInfluence));
    float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));
    float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
    float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
    float3 lit = c * (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing));
    float3 cored = (c - lit) + coreShift;
    cored.x = (coreShift.x + c.x) - lit.x;  // the game sums x in this order
    return (cored + (edgeShift - coreShift) * rim) * mat(EnvColorOverrideInfluence) + lit;
}
} // namespace diablo4::soft

public struct EnvSoftTriplanarNarrow : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::triplanarSurface(i);
        s.alpha = soft::narrowShrinkAlpha(i);
        return s;
    }
};

/// Permutation 2: the velvet albedo, before the brightness.
public struct EnvSoftTriplanarFuzzyNarrow : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSoftTriplanarNarrow.evaluate(i);
        float3 n = viewToWorld(i.viewNormal());
        float3 c = saturate(soft::triplanarAlbedo(mat(EnvWorldProjectionTiling) * worldPosition(i), n,
                                                  mat(EnvWorldProjectionMaskPower)));
        float3 color = saturate(soft::triplanarFuzzy(c, s.normal, i));
        s.albedo = helltideDesaturate(saturate(color * mat(EnvAlbedoBrightness)));
        return s;
    }
};
