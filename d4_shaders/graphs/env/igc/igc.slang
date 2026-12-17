// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' props (`IGC_opaque_subsurface_pbr`, its
// `_LSC_2080` variant and `IGC_emissive_eyeControl`): plain PBR maps, a
// normal and roughness the material scales, and light passing through where
// a mask says.

#include "prelude.slangh"

/// Which UV set each of an IGC program's maps reads (the programs differ).
public interface IIgcLayout
{
    static IgcUvs uvs(Interpolants i);
}

public struct IgcLayoutStandard : IIgcLayout
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.standard(i); }
};

/// `_LSC_2080`: its vertex animation's sets push the maps' up.
public struct IgcLayoutAnimated : IIgcLayout
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.animated(i); }
};

namespace diablo4::env
{

/// The IGC normal map, its tilt scaled by IGCNormalIntensity.
float3 igcNormal(float2 uv)
{
    return igcTilt(unpackNormal(sampleMap(normal, uv).xy), mat(IGCNormalIntensity));
}

/// The IGC roughness map, its contrast and level.
float igcRoughness(float2 uv) { return igcContrast(sampleMap(roughness, uv).x); }

/// A colour map at a strength from a thickness map the blue noise dithers, where
/// subsurfaceMaskMap marks it.
float4 igcTranslucency(Interpolants i, IgcUvs uv)
{
    float noise = kThicknessNoiseBase - ditherNoise(i.position().xy) * kThicknessNoiseScale;
    float strength = saturate(max(mat(TranslucencyIntensity) * (noise + sampleMap(thicknessMap, uv.thickness).x),
                                  mat(TranslucencyMinimumBrightness)));
    bool on = sampleMap(subsurfaceMaskMap, uv.translucencyMask).x > 0.5;
    return thinTranslucency(on, sampleMap(translucencyColorMap, uv.translucency).rgb * strength);
}

/// The IGC actors (`igc_actor_gbuff_lit_pbr`): the IGC maps on an actor's UV
/// sets, @p color scaled by ColorIntensity, the emissive map on either set.
Surface igcActor(Interpolants i, IgcUvs uv, float3 color, float emissiveScale)
{
    float2 emissiveUv = uv.switchedEmissive();
    Surface s;
    s.albedo = saturate(color * mat(ColorIntensity));
    s.roughness = igcRoughness(uv.roughness);
    s.metal = sampleMap(metal, uv.metal).x;
    s.ao = sampleMap(ao, uv.ao).x;
    s.normal = igcNormal(uv.normal);
    s.emission = sampleMap(emissiveMaskMap, emissiveUv).x * emissiveScale;
    s.coverage = 1.0;
    s.alpha = 1.0;
    return s;
}
} // namespace diablo4::env

/// The IGC surface: the maps as they are (metal unscaled), the normal map's
/// tilt scaled by IGCNormalIntensity, the roughness's contrast and level, and
/// a translucency colour at a strength from a thickness map the blue
/// noise dithers, where subsurfaceMaskMap marks it.
public struct EnvIgc<L : IIgcLayout> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        float4 base = sampleMap(albedo, uv.albedo);
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = env::igcNormal(uv.normal);
        s.emission = sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return env::igcTranslucency(i, L.uvs(i)); }
};

public struct EnvIgcActor : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.actor(i);
        return env::igcActor(i, uv, sampleMap(albedo, uv.albedo).rgb, mat(EmissiveMultiplier));
    }
};

/// The colour picker: the albedo towards `color` by ColorLerp, the emissive map as it is.
public struct EnvIgcActorColorPicker : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.actor(i);
        return env::igcActor(i, uv, lerp(sampleMap(albedo, uv.albedo).rgb, mat(Color).xyz, mat(ColorLerp)), 1.0);
    }
};

/// `igc_character_gbuff_lit_pbr`: a character's maps with three detail maps a
/// mask's channels lay on, each adding to the roughness and tilting the normal
/// (its depth eased in by the mask) before the overall IGC tilt and contrast.
public struct EnvIgcCharacter : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.character(i);
        float3 mask = sampleMap(dyeMaskMap, uv.detailMask).rgb;
        float rough1 = toSigned(sampleMap(detailRoughnessMap1, uv.detail1).x) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = toSigned(sampleMap(detailRoughnessMap2, uv.detail2).x) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = toSigned(sampleMap(detailRoughnessMap3, uv.detail3).x) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, uv.roughness).x);

        // Each blend leaves its normal unnormalised; the next takes it through its rsqrt.
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 detail1 = unpackNormal(sampleMap(detailNormalMap1, uv.detail1).xy);
        float3 detail2 = unpackNormal(sampleMap(detailNormalMap2, uv.detail2).xy);
        float3 detail3 = unpackNormal(sampleMap(detailNormalMap3, uv.detail3).xy);
        float3 nLaid = DetailNormal(n, DetailLayer(detail1.xy, mask.r, mat(NormalIntensityDetailMap1)))
                           .overStepwise(DetailLayer(detail2.xy, mask.g, mat(NormalIntensityDetailMap2)))
                           .over(DetailLayer(detail3.xy, mask.b, mat(NormalIntensityDetailMap3)))
                           .unit();

        actor::Surface s;
        s.albedo = mat(IGCColorTint).xyz * sampleMap(albedo, uv.albedo).rgb;
        s.roughness = env::igcContrast(rough);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x + mat(AOReduction);
        s.viewNormal = tangentToView(env::igcTilt(nLaid, mat(IGCOverallNormalIntensity)), i);
        s.emission = 0.0;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// The character's translucency: a colour map at a strength from a
/// thickness map the blue noise dithers, where subsurfaceMaskMap marks it.
public struct IgcCharacterTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcUvs uv = IgcUvs.character(i);
        float noise = env::kThicknessNoiseBase - ditherNoise(i.position().xy) * env::kThicknessNoiseScale;
        float strength = saturate(max(mat(TranslucencyIntensity) * (noise + sampleMap(env::thicknessMap, uv.thickness).x),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(env::translucencyColorMap, uv.translucency).rgb * strength;
    }
    public override static bool on(Interpolants i)
    {
        return sampleMap(subsurfaceMaskMap, IgcUvs.character(i).translucencyMask).x > 0.5;
    }
};
