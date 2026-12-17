// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's directional blend (`scene_def_gbuff_blenddir`, its
// alpha-blended variant and `prop_def_gbuff_blenddir`).

#include "prelude.slangh"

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
    l.albedo = sampleMap(layer1AlbedoMap, uv);
    l.normal = unpackNormal(sampleMap(layer1NormalMap, uv).xy);
    l.roughness = sampleMap(layer1RoughnessMap, uv).x;
    l.metal = sampleMap(layer1MetalMap, uv).x;
    l.ao = sampleMap(layer1AoMap, uv).x;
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

/// A directional blend's sets: the base's maps and the layer's.
public struct BlendDirLayout
{
    public env::Uvs maps;
    public float2 layer;

    /// The props' places (env::propUvs), the layer where they put the dye's mask and
    /// the dye's mask where they put the emissive map.
    public static BlendDirLayout props(env::Uvs uv)
    {
        BlendDirLayout u;
        u.maps = uv;
        u.layer = uv.dyeMask;
        u.maps.dyeMask = uv.emissive;
        return u;
    }

    public static BlendDirLayout at(float4 set0, float4 set1, float4 set2) { return props(env::propUvs(set0, set1, set2)); }
    public static BlendDirLayout at7(Interpolants i) { return at(i.texcoord7(), i.texcoord8(), i.texcoord9()); }
    public static BlendDirLayout at8(Interpolants i) { return at(i.texcoord8(), i.texcoord9(), i.texcoord10()); }

    /// The banner's: the base on TEXCOORD8.xy, the occlusion's second and third sets
    /// on 9, the layer and the dye's mask on 10.
    public static BlendDirLayout banner(Interpolants i)
    {
        BlendDirLayout u;
        u.maps.albedo = i.texcoord8().xy;
        split(i.texcoord9(), u.maps.aoSecond, u.maps.aoThird);
        split(i.texcoord10(), u.layer, u.maps.dyeMask);
        return u;
    }
};

/// The scene's world dye and HSV shift on the base, the shift on the layer too
/// where UseHSVOnSecondLayer says (masked by the base's alpha either way); the
/// layer laid over every channel by its weight, then the brightness and
/// Helltide.
public struct EnvBlendDir : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendDirLayout uv = BlendDirLayout.at7(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 n = unpackNormal(sampleMap(normal, uv.maps.albedo).xy);
        env::BlendLayer layer = env::blendLayer(uv.layer);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);

        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float hsvMask = lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask));
        color = lerp(color, hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                                  mat(HSVSaturation), mat(HSVValue))),
                     hsvMask);
        float3 layerShifted = hsvToRgb(hsvShift(rgbToHsv(mat(ColorTint).xyz * layer.albedo.rgb), mat(HSVHueShift),
                                                    mat(HSVSaturation), mat(HSVValue)));
        float3 layerColor = (layerShifted - layer.albedo.rgb) * hsvMask * mat(UseHSVOnSecondLayer) + layer.albedo.rgb;
        color = saturate(lerp(color, layerColor, blend) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float2 aoUv = uv.maps.albedo;
        if (mat(OverrideAOUVSet) == AoUvSet.Third)
            aoUv = uv.maps.aoThird;
        else if (mat(OverrideAOUVSet) == AoUvSet.Second)
            aoUv = uv.maps.aoSecond;

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv.maps.albedo).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv.maps.albedo).x, layer.metal, blend));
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
