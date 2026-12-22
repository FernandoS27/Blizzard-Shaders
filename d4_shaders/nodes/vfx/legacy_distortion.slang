// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the old actors that distort the scene share (V6, fork L; graphs/screen/legacy_sphere.slang,
// legacy_masked.slang and liquid_reflection.slang): how their coverage softens against the
// scene's depth. nodes/vfx/screen_vector.slang holds what the newer ones share with them.

#include "prelude.slangh"

namespace diablo4::legacy
{
/// @p coverage where the scene lies @p gap behind: in over Alpha Soft Distance (under Invert Soft
/// Alpha, out over it), and out over Alpha Soft Fade Out Distance where the material uses it, so
/// that the surface distorts only what is close behind it.
public float softened(float coverage, float gap)
{
    float edge = forward::softFade(gap, mat(AlphaSoftDistance));
    float kept = (matOn(InvertSoftAlpha) ? 1.0 - edge : edge) * coverage;
    float near = 1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance));
    return matOn(UseAlphaSoftFadeOutDistance) ? near * kept : kept;
}
} // namespace diablo4::legacy
