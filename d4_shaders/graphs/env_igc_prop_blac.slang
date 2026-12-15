// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A cinematic's two-sided prop (`IGC_prop_def_gbuff_basic_doublesided_BLACtest`):
// the world-dyed prop lerped towards a second colour map, its alpha eaten by a
// dissolve map, a constant occlusion.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// IGCColorLerp both mixes the dyed colour over the second map (11) and stands
/// for the occlusion; AlphaDissolve mixes in the dissolve map's (94) bite.
public struct EnvIgcPropBlacTest : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = i.texcoord7(), set1 = i.texcoord8();
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set1.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);
        float threshold = d4DitherThreshold(i.position().xy);
        float bite = (d4Sample(tex94, i.texcoord9().xy).x + -0.150000006) * base.a;

        D4Surface s;
        s.albedo = lerp(d4Sample(tex11, set0.zw).rgb, color, mat(IGCColorLerp));
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = mat(IGCColorLerp);
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = d4PropGlow(set1.zw, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = lerp(base.a, bite, mat(AlphaDissolve));
        return s;
    }
};
