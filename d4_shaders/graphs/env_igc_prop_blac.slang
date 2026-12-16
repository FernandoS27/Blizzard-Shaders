// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A cinematic's two-sided prop (`IGC_prop_def_gbuff_basic_doublesided_BLACtest`):
// the world-dyed prop lerped towards a second colour map, its alpha eaten by a
// dissolve map, a constant occlusion.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// IGCColorLerp both mixes the dyed colour over the second map (11) and stands
/// for the occlusion; AlphaDissolve mixes in the dissolve map's (94) bite.
public struct EnvIgcPropBlacTest : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = i.texcoord7(), set1 = i.texcoord8();
        float4 base = sampleMap(albedo, set0.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), set1.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);
        float threshold = ditherThreshold(i.position().xy);
        float bite = (sampleMap(tex94, i.texcoord9().xy).x + -0.150000006) * base.a;

        Surface s;
        s.albedo = lerp(sampleMap(tex11, set0.zw).rgb, color, mat(IGCColorLerp));
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = mat(IGCColorLerp);
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = env::propGlow(set1.zw, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = lerp(base.a, bite, mat(AlphaDissolve));
        return s;
    }
};
