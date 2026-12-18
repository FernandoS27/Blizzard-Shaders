// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gsoft_basic_emissive`: a soft prop whose glow only colours its albedo.

#include "prelude.slangh"

/// The emissive soft props' sets: the albedo and the glow's mask on TEXCOORD7, the second
/// mask and the dye's mask on 8, the emissive map on 9.xy.
public struct SoftEmissiveUvs
{
    public env::Uvs maps;
    public float2 mask, secondMask;

    public static SoftEmissiveUvs at7(Interpolants i)
    {
        SoftEmissiveUvs u;
        split(i.texcoord7(), u.maps.albedo, u.mask);
        split(i.texcoord8(), u.secondMask, u.maps.dyeMask);
        u.maps.emissive = i.texcoord9().xy;
        return u;
    }
};

/// The glow (EnvVfxSceneEmissive's: two masks and the emissive map) lays EmissiveColor, read
/// along the ramp, over the dyed albedo by EmissiveColorLerp, before the brightness and
/// Helltide; the targets carry no emission and no occlusion. The props' hit flash recolours
/// the albedo alone.
public struct EnvSoftPropEmissive : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SoftEmissiveUvs uv = SoftEmissiveUvs.at7(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float mask = saturate(sampleMap(env::emissiveMask2Map, uv.secondMask).x * 2.0 * sampleMap(env::glowMaskMap, uv.mask).x);
        float glow = saturate(mask * mat(EnvEmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.maps.emissive).x);

        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(glow, 0.0)).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * glow);

        float2 mapsUv = uv.maps.standard();
        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = env::softPlainAlbedo(color);
        s.roughness = roughnessLerp(sampleMap(roughness, mapsUv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, mapsUv).x);
        s.ao = 1.0;
        s.normal = unpackNormal(sampleMap(normal, mapsUv).xy);
        s.emission = 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        env::propHitFlashOn(s, i, false);
        return s;
    }
};
