// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sky's maps by what they hold (graphs/sky/); the cards' colour is the albedo and their
// normal the normal.

#include "prelude.slangh"

namespace diablo4::sky
{
/// The clouds' density in x [inferred: 19; its cube is their coverage, ten times it their
/// depth].
public property Texture2D<float4> cloudDensityMap { get { return tex19; } }
/// The colour the clouds let the sun through in [inferred: 104, lit from behind].
public property Texture2D<float4> cloudTranslucencyMap { get { return tex104; } }
} // namespace diablo4::sky
