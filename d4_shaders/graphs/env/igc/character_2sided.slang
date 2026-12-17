// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_character_gbuff_lit_pbr_2sided` and `_alphaClip_2sided`: the IGC
// character (EnvIgcCharacter) one UV set up, an emissive map on either first
// set, no AO reduction, and a translucency thickness the blue noise leaves alone.

#include "prelude.slangh"
__include "graphs/env/igc/igc";

/// Where the two-sided programs read the translucency's maps, and their alpha.
public interface IIgcCharacterSides
{
    static IgcUvs uvs(Interpolants i);
    static float alpha(IgcUvs uv);
}

public struct IgcCharacterSidesOpaque : IIgcCharacterSides
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.characterSides(i, false); }
    public static float alpha(IgcUvs uv) { return 1.0; }
};

/// The alpha map on TEXCOORD13.zw pushes the translucency's maps up.
public struct IgcCharacterSidesClip : IIgcCharacterSides
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.characterSides(i, true); }
    public static float alpha(IgcUvs uv) { return sampleMap(env::igcAlphaMap, uv.frame).x; }
};

public struct EnvIgcCharacter2Sided<L : IIgcCharacterSides> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        float3 mask = sampleMap(dyeMaskMap, uv.detailMask).rgb;
        float rough1 = toSigned(sampleMap(detailRoughnessMap1, uv.detail1).x) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = toSigned(sampleMap(detailRoughnessMap2, uv.detail2).x) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = toSigned(sampleMap(detailRoughnessMap3, uv.detail3).x) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, uv.roughness).x);

        // As EnvIgcCharacter (each blend leaves its normal unnormalised for the next's
        // rsqrt), but the second and third blends scale in the other order.
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 detail1 = unpackNormal(sampleMap(detailNormalMap1, uv.detail1).xy);
        float3 detail2 = unpackNormal(sampleMap(detailNormalMap2, uv.detail2).xy);
        float3 detail3 = unpackNormal(sampleMap(detailNormalMap3, uv.detail3).xy);
        float3 nLaid = DetailNormal(n, DetailLayer(detail1.xy, mask.r, mat(NormalIntensityDetailMap1)))
                           .over(DetailLayer(detail2.xy, mask.g, mat(NormalIntensityDetailMap2)))
                           .overStepwise(DetailLayer(detail3.xy, mask.b, mat(NormalIntensityDetailMap3)))
                           .unit();

        float2 emissiveUv = uv.switchedEmissive();
        actor::Surface s;
        s.albedo = mat(IGCColorTint).xyz * sampleMap(albedo, uv.albedo).rgb;
        s.roughness = env::igcContrast(rough);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = tangentToView(env::igcTilt(nLaid, mat(IGCOverallNormalIntensity)), i);
        s.emission = sampleMap(emissiveMaskMap, emissiveUv).x;
        s.visible = true;
        s.alpha = L.alpha(uv);
        return s;
    }
};

/// The colour map at a strength from the thickness map, where subsurfaceMaskMap marks it.
public struct IgcCharacter2SidedTranslucency<L : IIgcCharacterSides> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        float strength = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(env::translucencyColorMap, uv.translucency).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, L.uvs(i).translucencyMask).x > 0.5; }
};
