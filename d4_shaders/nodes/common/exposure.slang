// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The view's exposure, a 1x1 map the frame writes, and the emission terms that read
// it or the time of day: every domain's emissive graphs divide by it.

#include "prelude.slangh"

namespace diablo4
{
/// The view's exposure, read from the 1x1 exposure map.
public float viewExposure() { return exposureMap.Sample(exposureSampler, float2(0.0, 0.0)).x; }

/// What most emissions are multiplied by: one over the exposure.
public float inverseExposure() { return 1.0 / viewExposure(); }

/// An emission divided by the view's exposure.
public float unexposed(float emission) { return emission / viewExposure(); }

/// The emissive strength between night and day (EmissiveMultiplierNight..Day).
public float dayNightEmissive()
{
    return lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::daylight());
}
} // namespace diablo4
