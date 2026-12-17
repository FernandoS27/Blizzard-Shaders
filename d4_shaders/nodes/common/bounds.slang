// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Where a pixel sits in its object: the object-space position the programs that
// follow their object carry in TEXCOORD7, and its place in the appearance's bounds.

#include "prelude.slangh"

namespace diablo4
{
/// The object-space position, in TEXCOORD7 wherever a program carries it: every actor
/// program, and the env graphs that place a mask in their object's bounds.
public struct ObjectLayout
{
    public static float4 objectPos(Interpolants i) { return i.texcoord7(); }
};

/// @p objectPos's place in the appearance's bounds: 0 at their min to 1 at their max,
/// on each axis.
[ForceInline] public float3 boundsUvw(float3 objectPos)
{
    return (objectPos - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
}
} // namespace diablo4
