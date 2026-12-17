// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What a mount's alpha test compares; the heroes' and hair's dithered blur take the checker too.

#include "prelude.slangh"

/// Under it, the checker's odd squares.
public static const float kCheckerOdd = 0.1;

/// What a mount's alpha test compares.
public interface IMountOpacity
{
    static float alpha(float albedoAlpha, Interpolants i);
}

public struct MountOpacityAlbedo : IMountOpacity
{
    public static float alpha(float albedoAlpha, Interpolants i) { return albedoAlpha; }
};

/// `_ditherBlur`: every other pixel, in a checker.
public struct MountOpacityChecker : IMountOpacity
{
    public static float alpha(float albedoAlpha, Interpolants i)
    {
        float2 pixel = i.position().xy;
        return float(float((uint(pixel.y) + uint(pixel.x)) & 1u) < kCheckerOdd);
    }
};
