// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_distancefade`: the props' world-dyed surface and glow,
// dithered away near the camera, its colour and glow fading out within five
// units of the player (d4PlayerPosition), the distance's x and y quartered.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropDistanceFade : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = i.texcoord7(), set1 = i.texcoord8();
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set1.zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float3 grey = (saturate(d4LumaRec709(color)) - color) * (mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float4x4 v = d4InverseView();
        float3 d = (float3(v[0].w, v[1].w, v[2].w) - d4PlayerPosition()) + d4ViewToWorld(i.viewPosition());
        float2 xy = d.xy * 0.25;
        float fade = saturate(1.0 - saturate(sqrt((xy.y * xy.y + xy.x * xy.x) + d.z * d.z) * 0.200000003));

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsAt7>(i, threshold);
        s.albedo = ((color + -0.0169879999) + grey) * fade + 0.0169879999;
        s.emission = fade * d4PropGlow(i.texcoord9().xy, threshold);
        s.coverage = s.coverage * d4NearMask(i, d4DitherNoise(i.position().xy));
        return s;
    }
};
