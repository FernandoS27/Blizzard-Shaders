// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The apparitions' ghostly smear (`monster_opaque_apparitions` and its `_addon`, layer 23; V6,
// fork A): the scene behind the monster blurs away from the point it stands on. Root:
// roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

namespace diablo4::apparition
{
/// The noise tiles this many times over the screen and drifts this far a second.
static const float kNoiseTiles = 2.0;
static const float2 kNoiseDrift = float2(0.4, 0.3);
/// The feet smear whatever the noise says, less and less up to this share of the height.
static const float kFeetHeight = 0.3;
static const float kInvFeetHeight = 3.3333333;
} // namespace diablo4::apparition

/// Where the apparitions' vertex leaves the mesh's own point, before the pose moves it.
struct ApparitionLayout
{
    [ForceInline] static float3 meshPoint(Interpolants i) { return i.texcoord7().xyz; }
};

/// The motion is the mesh point itself, about its origin (its x and y taken as the screen's), by
/// Ghost Motion Blur Intensity and by how much the noise and the feet show.
public struct ApparitionBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 p = ApparitionLayout.meshPoint(i);
        float height = p.z / (actor::boundsMax().z - actor::boundsMin().z);
        float feet = smoothCurve(saturate((height - apparition::kFeetHeight) * -apparition::kInvFeetHeight));
        float2 uv = scene::screenFromPixel(i.position().xy) * apparition::kNoiseTiles + scene::time() * apparition::kNoiseDrift;
        float noise = sampleMap(vfx::apparitionNoiseMap, uv).x;
        return float4(((noise + feet) * p) * mat(GhostMotionBlurIntensity), max(feet, noise));
    }
};
