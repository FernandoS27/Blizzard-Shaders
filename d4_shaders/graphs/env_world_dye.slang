// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's standard surface (`scene_def_gbuff_basic` and its
// alpha-test, two-sided and UV-scale variants).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The world dye laid on @p base: a colour map over world xy, recoloured by the
/// albedo's own HSV, where the surface faces the dye's direction and the mask
/// (in the second UV set) lets it. EnvWorldDyeActive still chooses it.
public float3 worldDyed(float3 base, float3 world, float3 worldNormal, float2 maskUv)
{
    return worldDyeAt(base, float2(-(world.x / mat(EnvWorldDyeSize)), world.y / mat(EnvWorldDyeSize)), worldNormal,
                        maskUv);
}

/// The world dye read at @p dyeUv, for a shader that places the map itself.
public float3 worldDyeAt(float3 base, float2 dyeUv, float3 worldNormal, float2 maskUv)
{
    float facing = saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), worldNormal));
    float3 hsv = rgbToHsv(base);
    float3 preDyed = hsvToRgb(float3(frac(mat(PreDyedAlbedoHueShift) + hsv.x), hsv.y,
                                       saturate(hsv.z + mat(PreDyedAlbedoValue))));
    float blend = saturate(pow(saturate((facing + mat(EnvWorldDyeBlendBias)) * 2.0), mat(EnvWorldDyeBlendPower))) *
                  mat(EnvWorldDyeBlendOpacity);
    if (mat(EnvWorldDyeClamp) > 0.5)
        dyeUv = clamp(dyeUv, 0.0, 1.0);
    preDyed = lerp(lumaNtsc(preDyed), preDyed, mat(PreDyedAlbedoSaturation));
    return lerp(base, sampleMap(worldDye, dyeUv).rgb * preDyed, blend * sampleMap(worldDyeMask, maskUv).x);
}
} // namespace diablo4::env

/// The albedo takes the world dye where the surface faces the dye's direction,
/// then Helltide's desaturation, then an HSV shift masked by the albedo's alpha.
/// The vertex fade dithers the surface out against the blue noise.
public struct EnvWorldDyeHsv : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 world = mul(scene::inverseView(), float4(i.viewPosition(), 1.0)).xyz;
        float3 worldNormal = mul((float3x3)scene::inverseView(), i.viewNormal());
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);

        float3 dyed = env::worldDyed(base.rgb, world, worldNormal, uv23.zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));

        color = helltideDesaturate(color);

        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask)));

        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float2 aoUv = uv;
        if (mat(OverrideAOUVSet) == AoUvSet.Third)
            aoUv = uv23.xy;
        else if (mat(OverrideAOUVSet) == AoUvSet.Second)
            aoUv = uv01.zw;

        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);
        float roughnessLerp = mat(EnvRoughnessLerp) * 2.0;

        Surface s;
        s.albedo = color;
        s.roughness = lerp(sampleMap(roughness, uv).x * saturate(roughnessLerp), 1.0, saturate(roughnessLerp - 1.0));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, aoUv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
