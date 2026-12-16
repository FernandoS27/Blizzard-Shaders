// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_actor_gbuff_lit_pbr_2sided_Subsurface_vat` and the EPL_1130 one: the IGC actor
// subsurface burning away as a frame map (cut by IGCScalarFrame) runs, through a
// glowing ember band into grey ash.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where a burning actor's maps sit, and the ember's blue.
public interface IIgcEmberLayout
{
    static float2 frameUv(D4Interpolants i);
    static float2 albedoUv(D4Interpolants i);
    static float2 normalUv(D4Interpolants i);
    static float2 thicknessUv(D4Interpolants i);
    static float2 colorUv(D4Interpolants i);
    static float2 maskUv(D4Interpolants i);
    static float4 metalAoUv(D4Interpolants i);
    static float emberBlue();
}

public struct IgcEmberIgc : IIgcEmberLayout
{
    public static float2 frameUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 normalUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 colorUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 maskUv(D4Interpolants i) { return i.texcoord10().xy; }
    public static float4 metalAoUv(D4Interpolants i) { return i.texcoord9(); }
    public static float emberBlue() { return 0.00999999978; }
};

/// The EPL_1130 one: each set one lower, the ember bluer.
public struct IgcEmberEpl : IIgcEmberLayout
{
    public static float2 frameUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord9().zw; }
    public static float2 normalUv(D4Interpolants i) { return i.texcoord10().xy; }
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 colorUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 maskUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float4 metalAoUv(D4Interpolants i) { return i.texcoord8(); }
    public static float emberBlue() { return 0.0299999993; }
};

public struct EnvIgcActorEmber<L : IIgcEmberLayout> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 frame = d4Sample(tex87, L.frameUv(i));
        float r = frame.x / clamp(mat(IGCScalarFrame), 0.0, 1.0);
        float w = (1.0 - r) * frame.y;
        float edge = 1.0 - (w - 0.200000003) * 5.0;
        // Not the nearest float to 0.7541: the game's.
        float charred = 1.0 - clamp((w - asfloat(0x3F410CB2u)) * 1.81488204, 0.0, 1.0);
        float unburnt = 1.0 - clamp(edge, 0.0, 1.0);
        float ember = (w * 5.0) * unburnt;
        float band = (charred * r) * unburnt;
        float glow = ((clamp(ember, 0.0, 1.0) * 1600.0) * band) * clamp(edge * r, 0.0, 1.0);

        float4 base = d4Sample(albedo, L.albedoUv(i));
        float3 lit = base.rgb * mat(EnvAlbedoMultiplier);
        float3 hsv = d4RgbToHsv(lit);
        float3 ash = d4HsvToRgb(float3(hsv.x, saturate(hsv.y - 1.0), saturate(hsv.z)));
        float3 hot = float3(band * ember, ember * 0.200000003 * band, ember * L.emberBlue() * band);
        hot = hot - hot * unburnt;
        float3 burnt = lerp(hot, ash, clamp(clamp(edge, 0.0, 1.0) - glow, 0.0, 1.0));
        // Not the nearest floats to 0.35 and 1 / 0.35: the game's.
        float kept = clamp((asfloat(0x3EB33334u) - r) * asfloat(0x4036DB6Du), 0.0, 1.0);

        float4 uvMa = L.metalAoUv(i);
        D4ActorSurface s;
        s.albedo = lerp(burnt, lit, kept);
        s.roughness = d4IgcRoughness(i.texcoord7().xy);
        s.metal = d4Sample(metal, uvMa.xy).x;
        s.ao = d4Sample(ao, uvMa.zw).x;
        s.viewNormal = d4TangentToView(d4IgcNormal(L.normalUv(i)), i);
        s.emission = glow;
        s.visible = true;
        s.alpha = base.a;
        return s;
    }
};

/// The translucency colour here is tex45, its thickness and mask as IgcActorSubsurface's.
public struct IgcActorEmberTranslucency<L : IIgcEmberLayout> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, L.thicknessUv(i)).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex45, L.colorUv(i)).rgb * t;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, L.maskUv(i)).x > 0.5; }
};
