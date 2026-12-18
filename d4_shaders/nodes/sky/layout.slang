// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sky's interpolants past the root's (V5 round 4, fork K; roots/sky/sky_vs.slang and
// graphs/vertex/sky.slang write them).

#include "prelude.slangh"

/// A card's UV at TEXCOORD7; the clouds' wind there instead (in view space), their UV at 8.
public struct SkyLayout
{
    [ForceInline] public static float2 uv(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float3 wind(Interpolants i) { return i.texcoord7().xyz; }
    [ForceInline] public static float2 cloudUv(Interpolants i) { return i.texcoord8().xy; }
};
