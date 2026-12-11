// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's directional blend (`scene_def_gbuff_blenddir`, its
// alpha-blended variant and `prop_def_gbuff_blenddir`).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The second layer: albedo (height in alpha), normal, roughness, metalness
/// and occlusion, all in the second UV set's zw.
struct D4BlendLayer
{
    float4 albedo;
    float3 normal;
    float roughness, metal, ao;
}

D4BlendLayer d4BlendLayer(float2 uv)
{
    D4BlendLayer l;
    l.albedo = d4Sample(tex11, uv);
    l.normal = d4UnpackNormal(d4Sample(tex47, uv).xy);
    l.roughness = d4Sample(tex112, uv).x;
    l.metal = d4Sample(tex116, uv).x;
    l.ao = d4Sample(tex120, uv).x;
    return l;
}

/// Where the layer shows: where the base's mapped normal faces EnvDir, above
/// the layer's height.
float d4BlendDirWeight(float3 baseNormal, float height, D4Interpolants i)
{
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    float facing = saturate((saturate(dot(dir, d4ViewToWorld(d4TangentToView(baseNormal, i)))) + mat(EnvBlendBias)) * 2.0);
    return saturate(saturate(saturate(facing - saturate(height * mat(EnvHeightMapIntensity1))) * mat(EnvBlendPower)));
}

/// The scene's world dye and HSV shift on the base, the shift on the layer too
/// where UseHSVOnSecondLayer says (masked by the base's alpha either way); the
/// layer laid over every channel by its weight, then the brightness and
/// Helltide.
public struct EnvBlendDir : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float3 n = d4UnpackNormal(d4Sample(normal, uv01.xy).xy);
        D4BlendLayer layer = d4BlendLayer(uv23.zw);
        float blend = d4BlendDirWeight(n, layer.albedo.w, i);

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord9().xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float hsvMask = lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask));
        color = lerp(color, d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                                  mat(HSVSaturation), mat(HSVValue))),
                     hsvMask);
        float3 layerShifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(mat(ColorTint).xyz * layer.albedo.rgb), mat(HSVHueShift),
                                                    mat(HSVSaturation), mat(HSVValue)));
        float3 layerColor = (layerShifted - layer.albedo.rgb) * hsvMask * mat(UseHSVOnSecondLayer) + layer.albedo.rgb;
        color = saturate(lerp(color, layerColor, blend) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float2 aoUv = uv01.xy;
        if (mat(OverrideAOUVSet) == 1.0)
            aoUv = uv23.xy;
        else if (mat(OverrideAOUVSet) == 2.0)
            aoUv = uv01.zw;

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(lerp(d4Sample(roughness, uv01.xy).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = saturate(lerp(d4Sample(metal, uv01.xy).x, layer.metal, blend) * 1.20000005);
        s.ao = lerp(d4Sample(ao, aoUv).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// `prop_def_gbuff_blenddir`: the same, with the props' hit flash.
public struct EnvPropBlendDir : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvBlendDir.evaluate(i);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
