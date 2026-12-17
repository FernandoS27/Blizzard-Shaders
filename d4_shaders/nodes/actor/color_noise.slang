// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The colour noise's UV, which the mounts', heroes' and items' colour noise graphs share.

#include "prelude.slangh"

namespace diablo4::actor
{
/// The noise's UV: around the bounds for type 2, else the first set.
public float2 colorNoiseUv(float4 uv0, float4 obj)
{
    return mat(ColorEmissiveNoiseType) == EmissiveNoiseUv.BoundsCylinder ? boundsCylinderUv(obj) : uv0.xy;
}
} // namespace diablo4::actor
