// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex half of the water laid over a height field (`height_field_water_1_layer_pbr_fwd`;
// the later distortion passes, fork B). Its pixels are graphs/screen/height_field_water.slang.
// Root: roots/environment/height_field_vs.slang.

#include "prelude.slangh"

/// The world's UV (TEXCOORD7), the field's own by transform 0, the world's by 1 (8), and the
/// field's by 2 (9).
public struct WaterHeightFieldUvs : IHeightFieldGraph
{
    public static void vertex(heightfield::Point p, inout Interpolants o)
    {
        float2 field = p.fieldUv(), world = p.worldUv();
        o.setTexcoord7(float4(world, 0.0, 0.0));
        o.setTexcoord8(float4(uvTransform(0, field), uvTransform(1, world)));
        o.setTexcoord9(float4(uvTransform(2, field), 0.0, 0.0));
    }
};
