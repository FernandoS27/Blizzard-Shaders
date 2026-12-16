// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' props (`IGC_opaque_subsurface_pbr`, its
// `_LSC_2080` variant and `IGC_emissive_eyeControl`): plain PBR maps, a
// normal and roughness the material scales, and light passing through where
// a mask says.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Which UV set each of an IGC program's maps reads (the programs differ).
public interface IIgcLayout
{
    static float2 albedoUv(Interpolants i);
    static float2 emissiveUv(Interpolants i);
    static float2 thicknessUv(Interpolants i);
    static float2 translucencyUv(Interpolants i);
    static float2 translucencyMaskUv(Interpolants i);
}

public struct IgcLayoutStandard : IIgcLayout
{
    public static float2 albedoUv(Interpolants i) { return i.texcoord8().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord10().zw; }
    public static float2 thicknessUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 translucencyUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 translucencyMaskUv(Interpolants i) { return i.texcoord9().zw; }
};

/// `_LSC_2080`: its vertex animation's sets push the maps' up.
public struct IgcLayoutAnimated : IIgcLayout
{
    public static float2 albedoUv(Interpolants i) { return i.texcoord9().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 thicknessUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 translucencyUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 translucencyMaskUv(Interpolants i) { return i.texcoord8().zw; }
};

namespace diablo4::env
{
/// @p normal's tilt scaled by @p scale.
float3 igcTilt(float3 normal, float scale)
{
    return float3(normal.x * scale, normal.y * scale, (normal.z - 1.0) * scale + 1.0);
}

/// The IGC normal map, its tilt scaled by IGCNormalIntensity.
float3 igcNormal(float2 uv)
{
    return igcTilt(unpackNormal(sampleMap(normal, uv).xy), mat(IGCNormalIntensity));
}

/// A roughness's contrast about 0.5, then its level.
float igcContrast(float roughness)
{
    return mat(IGCRoughnessIntensity) * saturate(mat(IGCRoughnessContrast) * (roughness - 0.5) + 0.5);
}

/// The IGC roughness map, its contrast and level.
float igcRoughness(float2 uv) { return igcContrast(sampleMap(roughness, uv).x); }

/// The IGC actors (`igc_actor_gbuff_lit_pbr`): the IGC maps on an actor's UV
/// sets, @p color scaled by ColorIntensity, the emissive map on either set.
Surface igcActor(Interpolants i, float3 color, float emissiveScale)
{
    float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
    float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord8().xy : i.texcoord7().xy;
    Surface s;
    s.albedo = saturate(color * mat(ColorIntensity));
    s.roughness = igcRoughness(i.texcoord7().xy);
    s.metal = sampleMap(metal, uv01.xy).x;
    s.ao = sampleMap(ao, uv23.xy).x;
    s.normal = igcNormal(uv23.zw);
    s.emission = sampleMap(tex86, emissiveUv).x * emissiveScale;
    s.coverage = 1.0;
    s.alpha = 1.0;
    return s;
}
} // namespace diablo4::env

/// The IGC surface: the maps as they are (metal unscaled), the normal map's
/// tilt scaled by IGCNormalIntensity, the roughness's contrast and level, and
/// a translucency colour (tex11) at a strength from a thickness map the blue
/// noise dithers, where tex145 marks it.
public struct EnvIgc<L : IIgcLayout> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 base = sampleMap(albedo, L.albedoUv(i));
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(i.texcoord7().xy);
        s.metal = sampleMap(metal, i.texcoord8().xy).x;
        s.ao = sampleMap(ao, i.texcoord9().xy).x;
        s.normal = env::igcNormal(i.texcoord10().xy);
        s.emission = sampleMap(tex86, L.emissiveUv(i)).x * mat(EmissiveMultiplier);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float noise = 0.0299999993 - ditherNoise(i.position().xy) * 0.119999997;
        float strength = saturate(max(mat(TranslucencyIntensity) * (noise + sampleMap(tex104, L.thicknessUv(i)).x),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = sampleMap(tex145, L.translucencyMaskUv(i)).x > 0.5;
        return env::thinTranslucency(on, sampleMap(tex11, L.translucencyUv(i)).rgb * strength);
    }
};

public struct EnvIgcActor : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::igcActor(i, sampleMap(albedo, i.texcoord9().zw).rgb, mat(EmissiveMultiplier));
    }
};

/// The colour picker: the albedo towards `color` by ColorLerp, the emissive map as it is.
public struct EnvIgcActorColorPicker : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::igcActor(i, lerp(sampleMap(albedo, i.texcoord9().zw).rgb, mat(Color).xyz, mat(ColorLerp)), 1.0);
    }
};

/// `igc_character_gbuff_lit_pbr`: a character's maps with three detail maps a
/// mask's channels lay on, each adding to the roughness and tilting the normal
/// (its depth eased in by the mask) before the overall IGC tilt and contrast.
public struct EnvIgcCharacter : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12();
        float3 mask = sampleMap(tex54, uv11.zw).rgb;
        float rough1 = (sampleMap(tex218, uv10.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = (sampleMap(tex219, uv11.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = (sampleMap(tex220, uv12.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, i.texcoord7().xy).x);

        // Each blend leaves its normal unnormalised; the next takes it through its rsqrt.
        float3 n = unpackNormal(sampleMap(normal, uv10.xy).xy);
        float3 detail1 = unpackNormal(sampleMap(tex212, uv10.zw).xy);
        float3 detail2 = unpackNormal(sampleMap(tex213, uv11.xy).xy);
        float3 detail3 = unpackNormal(sampleMap(tex214, uv12.xy).xy);
        float3 nLaid = DetailNormal(n, DetailLayer(detail1.xy, mask.r, mat(NormalIntensityDetailMap1)))
                           .overStepwise(DetailLayer(detail2.xy, mask.g, mat(NormalIntensityDetailMap2)))
                           .over(DetailLayer(detail3.xy, mask.b, mat(NormalIntensityDetailMap3)))
                           .unit();

        actor::Surface s;
        s.albedo = mat(IGCColorTint).xyz * sampleMap(albedo, uv9.zw).rgb;
        s.roughness = env::igcContrast(rough);
        s.metal = sampleMap(metal, uv8.xy).x;
        s.ao = sampleMap(ao, uv9.xy).x + mat(AOReduction);
        s.viewNormal = tangentToView(env::igcTilt(nLaid, mat(IGCOverallNormalIntensity)), i);
        s.emission = 0.0;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// The character's translucency: a colour map (tex11) at a strength from a
/// thickness map the blue noise dithers, where tex145 marks it.
public struct IgcCharacterTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float noise = 0.0299999993 - ditherNoise(i.position().xy) * 0.119999997;
        float strength = saturate(max(mat(TranslucencyIntensity) * (noise + sampleMap(tex104, i.texcoord12().zw).x),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, i.texcoord13().xy).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord8().zw).x > 0.5; }
};
