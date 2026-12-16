// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's directional blend (`scene_def_gbuff_blenddir`, its
// alpha-blended variant and `prop_def_gbuff_blenddir`).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The second layer: albedo (height in alpha), normal, roughness, metalness
/// and occlusion, all in the second UV set's zw.
struct BlendLayer
{
    float4 albedo;
    float3 normal;
    float roughness, metal, ao;
}

BlendLayer blendLayer(float2 uv)
{
    BlendLayer l;
    l.albedo = sampleMap(tex11, uv);
    l.normal = unpackNormal(sampleMap(tex47, uv).xy);
    l.roughness = sampleMap(tex112, uv).x;
    l.metal = sampleMap(tex116, uv).x;
    l.ao = sampleMap(tex120, uv).x;
    return l;
}

/// Where the layer shows: where the base's mapped normal faces EnvDir, above
/// the layer's height.
float blendDirWeight(float3 baseNormal, float height, Interpolants i)
{
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    float facing = saturate((saturate(dot(dir, viewToWorld(tangentToView(baseNormal, i)))) + mat(EnvBlendBias)) * 2.0);
    return saturate(saturate(saturate(facing - saturate(height * mat(EnvHeightMapIntensity1))) * mat(EnvBlendPower)));
}
} // namespace diablo4::env

/// The scene's world dye and HSV shift on the base, the shift on the layer too
/// where UseHSVOnSecondLayer says (masked by the base's alpha either way); the
/// layer laid over every channel by its weight, then the brightness and
/// Helltide.
public struct EnvBlendDir : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float3 n = unpackNormal(sampleMap(normal, uv01.xy).xy);
        env::BlendLayer layer = env::blendLayer(uv23.zw);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord9().xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float hsvMask = lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask));
        color = lerp(color, hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                                  mat(HSVSaturation), mat(HSVValue))),
                     hsvMask);
        float3 layerShifted = hsvToRgb(hsvShift(rgbToHsv(mat(ColorTint).xyz * layer.albedo.rgb), mat(HSVHueShift),
                                                    mat(HSVSaturation), mat(HSVValue)));
        float3 layerColor = (layerShifted - layer.albedo.rgb) * hsvMask * mat(UseHSVOnSecondLayer) + layer.albedo.rgb;
        color = saturate(lerp(color, layerColor, blend) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float2 aoUv = uv01.xy;
        if (mat(OverrideAOUVSet) == AoUvSet.Third)
            aoUv = uv23.xy;
        else if (mat(OverrideAOUVSet) == AoUvSet.Second)
            aoUv = uv01.zw;

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv01.xy).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv01.xy).x, layer.metal, blend));
        s.ao = lerp(sampleMap(ao, aoUv).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// `prop_def_gbuff_blenddir`: the same, with the props' hit flash.
public struct EnvPropBlendDir : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvBlendDir.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
