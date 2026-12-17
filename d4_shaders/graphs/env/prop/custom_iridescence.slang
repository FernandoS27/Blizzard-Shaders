// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_custom_iridescence`: the props' world-dyed surface with a
// gradient laid on in the iridescent fresnel band. The gradient is read where a
// noise (on the second UV set, or around the bounds' z axis) and the fresnel
// itself shift it.

#include "prelude.slangh"

/// The object position, the noise's UV and the props' maps on TEXCOORD9-11.
struct CustomIridescenceUvs
{
    env::Uvs maps;
    float4 objectPos;
    float2 noise;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7();
        noise = i.texcoord8().xy;
        maps.albedo = i.texcoord9().xy;
        split(i.texcoord10(), maps.aoSecond, maps.aoThird);
        split(i.texcoord11(), maps.dyeMask, maps.emissive);
    }
}

public struct EnvPropCustomIridescence : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        CustomIridescenceUvs uv = CustomIridescenceUvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        Surface s = env::standardMaps(uv.maps, uv.maps.standard());
        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);

        // Type 1 wraps the noise around the bounds' z axis.
        float2 gradientUv = uv.noise;
        if (mat(CustomGradientIridescentUVType) == MapUv.BoundsCylinder)
            gradientUv = actor::boundsCylinderUv(uv.objectPos);
        float noise = sampleMap(env::iridescentNoiseMap, matTexTransform(D4_MATTEX_IRIDESCENT_NOISE, gradientUv)).x;
        float fresnel = env::iridescentFresnelRaw(s.normal, i);
        float g = mat(GradientShiftStrength) * (noise * mat(GradientNoiseStrength) + fresnel);
        color = lerp(color, sampleMap(env::gradientMap, float2(g, g)).rgb, env::iridescentBandAt(fresnel) * mat(IridescentFresnelSlope));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = ditherThreshold(i.position().xy);
        s.albedo = helltideDesaturate(color);
        s.emission = env::propGlow(uv.maps.emissive, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
