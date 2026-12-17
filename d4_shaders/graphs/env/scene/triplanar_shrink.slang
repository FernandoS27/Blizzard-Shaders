// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_triplanar_noAlbedo_dirShrink`: a flat colour over a normal
// and roughness projected on the world's three planes, shrinking away (cut
// against the blue noise) where the normal turns from a direction.

#include "prelude.slangh"
__include "graphs/env/scene/triplanar";

public struct EnvTriplanarShrink : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 p = mat(EnvWorldProjectionTiling) * worldPosition(i);
        float3 n = viewToWorld(i.viewNormal());
        float power = mat(EnvWorldProjectionMaskPower);
        float towardsX = saturate(pow(abs(n.x), power));

        float3 nn = env::triplanarNormal(p, n, power, towardsX);
        float rough = env::triplanarRoughness(p, n, power);
        float3 color = saturate(saturate(mat(Color).xyz) * mat(EnvAlbedoBrightness));

        float noise = ditherNoise(i.position().xy);
        float threshold = ditherThreshold(i.position().xy);
        float facing = dot(n, float3(mat(EnvShrinkDirX), mat(EnvShrinkDirY), mat(EnvShrinkDirZ)));
        float fade = pow(saturate(pow(facing, mat(ShrinkDirectionalPower)) + mat(ShrinkDirectionalBias)), mat(EnvFadePower));
        float glow = 0.0;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = mul((float3x3)scene::view(), nn);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold) * (fade < noise ? 0.0 : 1.0);
        s.alpha = 1.0;
        return s;
    }
};
