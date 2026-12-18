// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The flat simulations' water (V5 round 4, layer 18): `prop_def_gwatr_va_flat` and
// `Actor_water_pbr_stochastic_vertAnim_flat`. The scene behind, bent by a constant lean and
// dimmed by the material's depth; a still, smooth, dielectric surface on the vertex normal.

#include "prelude.slangh"

namespace diablo4::water
{
/// The flat water's roughness.
static const float kFlatRoughness = 0.02;
/// How sharp its edge against the scene behind is (1 / 0.05 units).
static const float kFlatSoftSharpness = 20.0;

/// The flat water's surface, @p depth deep (exp2's units), its alpha the caller's.
Surface flatSurface(Interpolants i, float depth)
{
    Surface s;
    s.albedo = refracted(leanedUv(i)) * absorbed(depth, mat(WaterTranslucency).xyz);
    s.roughness = kFlatRoughness;
    s.metal = gbuffer::encodeMetal(0.0);
    s.ao = 1.0;
    s.normal = i.viewNormal();
    s.emission = 0.0;
    s.coverage = 1.0;
    s.alpha = 1.0;
    return s;
}
} // namespace diablo4::water

/// `prop_def_gwatr_va_flat`: blended by its soft edge and the draw's fade.
public struct WaterFlatSoft : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = water::flatSurface(i, mat(WaterDepthOverride) * kNegLog2E);
        s.alpha = water::softEdge(i, water::kFlatSoftSharpness) * i.fade();
        return s;
    }
};

/// `Actor_water_pbr_stochastic_vertAnim_flat`: its soft edge dithered against the blue noise
/// stepped each frame, kept with the draw's fade; blended by the fade alone.
public struct WaterFlatStochastic : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float soft = water::softEdge(i, water::kFlatSoftSharpness);
        float kept = soft < ditherNoise(i.position().xy) ? 0.0 : 1.0;
        Surface s = water::flatSurface(i, mat(DepthOverride) * kNegLog2E);
        s.coverage = kept * i.fade();
        s.alpha = i.fade();
        return s;
    }
};
