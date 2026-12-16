// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_legendaryFish`: a prop surface whose colour is a ramp, picked
// by LegendaryFishType and read at the length of its shifted colour, that glows
// at its rim and in its occlusion, and passes light through.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_T_tex90
#define D4_T_tex90 t0
#endif
#ifndef D4_T_tex92
#define D4_T_tex92 t0
#endif
/// The fish types' colour ramps (type 2 and type 0; type 1's is tex91).
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex90, 1)]]
#endif
Texture2D<float4> tex90 : register(D4_T_tex90);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex92, 1)]]
#endif
Texture2D<float4> tex92 : register(D4_T_tex92);

public struct EnvLegendaryFish : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float4 base = sampleMap(albedo, uv7.zw);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv7.zw : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv9.xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        float at = length(lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))));
        float type = mat(LegendaryFishType);
        float3 fish = sampleMap(tex92, float2(at, at)).rgb;
        if (type == 1.0)
            fish = sampleMap(tex91, float2(at, at)).rgb;
        else if (type == 2.0)
            fish = sampleMap(tex90, float2(at, at)).rgb;
        else if (type == 3.0)
            fish = color;
        fish = saturate(fish * mat(EnvAlbedoBrightness));

        // Each type's rim exponent and strength, and its occlusion glow.
        float rimPower = (type == 0.0 || type == 1.0) ? 1.0 : (type == 2.0 ? 0.5 : 0.0);
        float rimGlow = type == 0.0 ? 1.5
                      : type == 1.0 ? 2.0
                      : type == 2.0 ? 5.0
                      : 0.0;
        float aoGlow = type == 0.0 ? 20.0 : ((type == 1.0 || type == 2.0) ? 5.0 : 0.0);

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = helltideDesaturate(fish);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv8.zw, uv8.xy)).x;
        s.normal = n;
        s.emission = env::propGlow(uv9.zw, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);

        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(tangentToView(n, i)));
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float rim = saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, rimPower));
        float occluded = powExp2(1.0 - s.ao, 3.0);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) *
                     ((s.emission + occluded * aoGlow) + rimGlow * rim);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return env::layered2Translucency(s, i.texcoord7().xy); }
};
