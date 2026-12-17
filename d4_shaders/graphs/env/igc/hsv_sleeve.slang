// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_prop_gbuff_lit_pbr_detail`: EnvIgcCharacter2Sided's detail maps (the third blend
// scaled by rs2 first) on a prop, without the translucency; `IGC_opaque_subsurface_pbr_HSV`:
// EnvIgc with its colour turned in HSV; and the BLB sleeve, burning away.

#include "prelude.slangh"
__include "graphs/env/igc/blood_tears";
__include "graphs/env/igc/igc";

public struct EnvIgcPropDetail : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.propDetail(i);
        IgcDetail detail = igcDetailRs1FirstWith(i, sampleMap(dyeMaskMap, uv.detailMask).rgb, uv.detail1, uv.detail2,
                                                 uv.detail3, uv.normal, uv.roughness, true);
        float2 emissiveUv = uv.switchedEmissive();

        actor::Surface s;
        s.albedo = mat(IGCColorTint).xyz * sampleMap(albedo, uv.albedo).rgb;
        s.roughness = env::igcContrast(detail.rough);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = tangentToView(env::igcTilt(detail.normal, mat(IGCOverallNormalIntensity)), i);
        s.emission = sampleMap(emissiveMaskMap, emissiveUv).x;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// The HSV program's sets: the albedo and the translucency mask swap with the AO.
public struct IgcLayoutHsv : IIgcLayout
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.hsv(i); }
};

/// The albedo turned in HSV, its value scaled by ColorIntensity before the chroma.
public struct EnvIgcHsv : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcLayoutHsv.uvs(i);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 hsv = hsvShift(rgbToHsv(base.rgb), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue));
        float h6 = hsv.x * 6.0; // formula
        float3 hue = saturate(float3(abs(h6 - 3.0) - 1.0, 2.0 - abs(h6 - 2.0), 2.0 - abs(h6 - 4.0))); // formula
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = saturate((mat(ColorIntensity) * hsv.z) * ((hue - 1.0) * hsv.y + 1.0));
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = env::igcNormal(uv.normal);
        s.emission = sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return EnvIgc<IgcLayoutHsv>.translucency(s, i); }
};

/// `IGC_BLB_1220_FX_igc_actor_gbuff_lit_pbr_2sided_neyrelle`: the IGC actor's maps, kept
/// where a frame map (cut by the sleeve's frame scalar) holds; where it lets go the colour
/// burns blue and glows.
public struct EnvIgcSleeveBurn : IGraph
{
    static const float kKeptPower = 0.8, kKeptGain = 3.0, kGlowGain = 10.0;
    /// What the burn adds to the colour: blue, the red and green taken away.
    static const float3 kBurnTint = float3(-0.8, -0.8, 2.0);

    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.sleeveBurn(i);
        float cut = saturate(sampleMap(env::sleeveFrameMap, uv.frame).x / (mat(IGCBLBSleeveScalarFrame) + mat(IGCScalarFrameOffset)));
        float kept = saturate(pow(1.0 - cut, kKeptPower) * kKeptGain);
        float glow = saturate(1.0 - kept) * kGlowGain;
        float4 base = sampleMap(albedo, uv.albedo);

        Surface s;
        s.albedo = base.rgb * kBurnTint * saturate(glow) + base.rgb;
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = env::igcNormal(uv.normal);
        s.emission = glow;
        s.coverage = 1.0;
        s.alpha = kept;
        return s;
    }
};
