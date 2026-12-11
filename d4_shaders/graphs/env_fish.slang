// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_legendaryFish`: a prop surface whose colour is a ramp, picked
// by LegendaryFishType and read at the length of its shifted colour, that glows
// at its rim and in its occlusion, and passes light through.

implementing d4_shaders;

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

public struct EnvLegendaryFish : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float4 base = d4Sample(albedo, uv7.zw);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv7.zw : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv9.xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        float at = length(lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))));
        float type = mat(LegendaryFishType);
        float3 fish = d4Sample(tex92, float2(at, at)).rgb;
        if (type == 1.0)
            fish = d4Sample(tex91, float2(at, at)).rgb;
        else if (type == 2.0)
            fish = d4Sample(tex90, float2(at, at)).rgb;
        else if (type == 3.0)
            fish = color;
        fish = saturate(fish * mat(EnvAlbedoBrightness));

        // Each type's rim exponent and strength, and its occlusion glow.
        float rimPower = (type == 0.0 || type == 1.0) ? 1.0 : (type == 2.0 ? 0.5 : 0.0);
        float rimGlow = type == 0.0 ? 1.5 : (type == 1.0 ? 2.0 : (type == 2.0 ? 5.0 : 0.0));
        float aoGlow = type == 0.0 ? 20.0 : ((type == 1.0 || type == 2.0) ? 5.0 : 0.0);

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s;
        s.albedo = lerp(fish, saturate(d4LumaRec709(fish)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, uv8.zw, uv8.xy)).x;
        s.normal = n;
        s.emission = d4PropGlow(uv9.zw, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        d4PropHitFlashOn(s, i);

        float d = dot(normalize(normalize(-i.viewPosition())), normalize(d4TangentToView(n, i)));
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float rim = saturate(exp2(log2((1.0 - d) - (abs(d) - d) * doubleSided) * rimPower));
        float occluded = exp2(log2(1.0 - s.ao) * 3.0);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) *
                     ((s.emission + occluded * aoGlow) + rimGlow * rim);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4Layered2Translucency(s, i.texcoord7().xy); }
};
