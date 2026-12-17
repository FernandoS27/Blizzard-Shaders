// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_distancefade`: the props' world-dyed surface and glow,
// dithered away near the camera, its colour and glow fading out within five
// units of the player (vertex::playerPosition), the distance's x and y quartered.

#include "prelude.slangh"

public struct EnvPropDistanceFade : IGraph
{
    /// The distance's x and y are quartered, and the fade runs over five units.
    static const float kFlatScale = 0.25;
    static const float kInvFadeRange = 0.2;
    /// The albedo the colour fades to.
    static const float kFadedAlbedo = 0.016988;

    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 color = saturate(env::dyedAlbedo(base.rgb, uv.dyeMask, i) * mat(EnvAlbedoBrightness));
        float3 grey = (saturate(lumaRec709(color)) - color) * (mat(EnvDoHelltideMods) * scene::helltideDesaturation());

        float4x4 v = scene::inverseView();
        float3 d = (float3(v[0].w, v[1].w, v[2].w) - scene::playerPosition()) + viewToWorld(i.viewPosition());
        float2 xy = d.xy * kFlatScale;
        float fade = saturate(1.0 - saturate(sqrt((xy.y * xy.y + xy.x * xy.x) + d.z * d.z) * kInvFadeRange));

        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(uv, i, threshold);
        s.albedo = ((color + -kFadedAlbedo) + grey) * fade + kFadedAlbedo;
        s.emission = fade * env::propGlow(uv.emissive, threshold);
        s.coverage = s.coverage * env::nearMask(i, ditherNoise(i.position().xy));
        return s;
    }
};
