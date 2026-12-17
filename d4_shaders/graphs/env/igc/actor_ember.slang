// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_actor_gbuff_lit_pbr_2sided_Subsurface_vat` and the EPL_1130 one: the IGC actor
// subsurface burning away as a frame map (cut by IGCScalarFrame) runs, through a
// glowing ember band into grey ash.

#include "prelude.slangh"
__include "graphs/env/igc/igc";

/// Where a burning actor's maps sit, and the ember's blue.
public interface IIgcEmberLayout
{
    static IgcUvs uvs(Interpolants i);
    static float emberBlue();
}

/// IgcUvs.ember from TEXCOORD9.
public struct IgcEmberIgc : IIgcEmberLayout
{
    static const float kEmberBlue = 0.01;
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.emberAt9(i); }
    public static float emberBlue() { return kEmberBlue; }
};

/// The EPL_1130 one: each set one lower, the ember bluer.
public struct IgcEmberEpl : IIgcEmberLayout
{
    static const float kEmberBlue = 0.03;
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.emberAt8(i); }
    public static float emberBlue() { return kEmberBlue; }
};

public struct EnvIgcActorEmber<L : IIgcEmberLayout> : actor::IGraph
{
    /// Where the burn's edge starts and how steeply it rises; the glow's gain; the
    /// ember's green.
    static const float kEdgeStart = 0.2, kEdgeGain = 5.0, kGlowGain = 1600.0, kEmberGreen = 0.2;
    /// Where the char starts and how steeply: not the nearest float to 0.7541 but the game's.
    static const float kCharStart = asfloat(0x3F410CB2u), kCharSlope = 1.814882;
    /// Where the albedo is kept: not the nearest floats to 0.35 and 1 / 0.35 but the game's.
    static const float kKeptEnd = asfloat(0x3EB33334u), kKeptSlope = asfloat(0x4036DB6Du);

    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        float4 frame = sampleMap(env::frameMap, uv.frame);
        float r = frame.x / clamp(mat(IGCScalarFrame), 0.0, 1.0);
        float w = (1.0 - r) * frame.y;
        float edge = 1.0 - (w - kEdgeStart) * kEdgeGain;
        float charred = 1.0 - clamp((w - kCharStart) * kCharSlope, 0.0, 1.0);
        float unburnt = 1.0 - clamp(edge, 0.0, 1.0);
        float ember = (w * kEdgeGain) * unburnt;
        float band = (charred * r) * unburnt;
        float glow = ((clamp(ember, 0.0, 1.0) * kGlowGain) * band) * clamp(edge * r, 0.0, 1.0);

        float4 base = sampleMap(albedo, uv.albedo);
        float3 lit = base.rgb * mat(EnvAlbedoMultiplier);
        float3 hsv = rgbToHsv(lit);
        float3 ash = hsvToRgb(float3(hsv.x, saturate(hsv.y - 1.0), saturate(hsv.z)));
        float3 hot = float3(band * ember, ember * kEmberGreen * band, ember * L.emberBlue() * band);
        hot = hot - hot * unburnt;
        float3 burnt = lerp(hot, ash, clamp(clamp(edge, 0.0, 1.0) - glow, 0.0, 1.0));
        float kept = clamp((kKeptEnd - r) * kKeptSlope, 0.0, 1.0);

        actor::Surface s;
        s.albedo = lerp(burnt, lit, kept);
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = tangentToView(env::igcNormal(uv.normal), i);
        s.emission = glow;
        s.visible = true;
        s.alpha = base.a;
        return s;
    }
};

/// The translucency colour here is emberColorMap, its thickness and mask as IgcActorSubsurface's.
public struct IgcActorEmberTranslucency<L : IIgcEmberLayout> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        float t = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return sampleMap(env::emberColorMap, uv.translucency).rgb * t;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, L.uvs(i).translucencyMask).x > 0.5; }
};
