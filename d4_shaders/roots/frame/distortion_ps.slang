// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `PostFX Distortion`: the scene, read where the distortion target points.
// Layer 4's surfaces wrote that target (roots/vfx/screen_vector_ps.slang) and
// marked the stencil; the pass draws where they did, and `PostFX Distortion
// Copy` carries the rest of the scene over unchanged.
//
// Their engine slots: 1 the scene, 6 the distortion target.

#include "prelude.slangh"

namespace diablo4::distortion
{
/// The screen a full vector moves the scene's read by.
static const float kReach = 0.03;
} // namespace diablo4::distortion

[shader("fragment")]
public float4 distortion_ps_main(Interpolants i) : SV_Target
{
    float2 offset = pass6.Sample(passSampler1, i.texcoord1().xy).xy * distortion::kReach;
    return pass1.Sample(passSampler0, i.texcoord0().xy + offset);
}

[shader("fragment")]
public float4 distortion_copy_ps_main(Interpolants i) : SV_Target
{
    return pass1.Sample(passSampler0, i.texcoord0().xy);
}
