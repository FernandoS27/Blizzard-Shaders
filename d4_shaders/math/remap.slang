// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Remaps between ranges that many graphs spell.

#include "prelude.slangh"

namespace diablo4
{
/// A 0..1 value as -1..1: x * 2 - 1, in that order.
[ForceInline]
public float toSigned(float x)
{
    return x * 2.0 - 1.0;
}

/// A 0..1 value as -1..1: x * 2 - 1, in that order.
[ForceInline]
public float2 toSigned(float2 x)
{
    return x * 2.0 - 1.0;
}

/// A 0..1 value as -1..1: x * 2 - 1, in that order.
[ForceInline]
public float3 toSigned(float3 x)
{
    return x * 2.0 - 1.0;
}

/// A 0..1 value as -1..1: x * 2 - 1, in that order.
[ForceInline]
public float4 toSigned(float4 x)
{
    return x * 2.0 - 1.0;
}
} // namespace diablo4
