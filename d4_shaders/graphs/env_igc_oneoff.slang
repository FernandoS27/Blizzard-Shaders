// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_prop_gbuff_lit_pbr_detail`: EnvIgcCharacter2Sided's detail maps (the third blend
// scaled by rs2 first) on a prop, without the translucency; `IGC_opaque_subsurface_pbr_HSV`:
// EnvIgc with its colour turned in HSV; and the BLB sleeve, burning away.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvIgcPropDetail : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(), uv12 = i.texcoord12();
        IgcDetail detail = igcDetailRs1FirstWith(i, sampleMap(tex54, uv12.xy).rgb, uv11.xy, uv11.zw, uv12.zw, uv10.zw,
                                                 i.texcoord7().xy, true);
        float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord8().xy : i.texcoord7().xy;

        actor::Surface s;
        s.albedo = mat(IGCColorTint).xyz * sampleMap(albedo, uv10.xy).rgb;
        s.roughness = env::igcContrast(detail.rough);
        s.metal = sampleMap(metal, uv9.xy).x;
        s.ao = sampleMap(ao, uv9.zw).x;
        s.viewNormal = tangentToView(env::igcTilt(detail.normal, mat(IGCOverallNormalIntensity)), i);
        s.emission = sampleMap(tex86, emissiveUv).x;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// The HSV program's sets: the albedo and the translucency mask swap with the AO.
public struct IgcLayoutHsv : IIgcLayout
{
    public static float2 albedoUv(Interpolants i) { return i.texcoord9().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord10().zw; }
    public static float2 thicknessUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 translucencyUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 translucencyMaskUv(Interpolants i) { return i.texcoord9().xy; }
};

/// The albedo turned in HSV, its value scaled by ColorIntensity before the chroma.
public struct EnvIgcHsv : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 base = sampleMap(albedo, IgcLayoutHsv.albedoUv(i));
        float3 hsv = hsvShift(rgbToHsv(base.rgb), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue));
        float h6 = hsv.x * 6.0;
        float3 hue = saturate(float3(abs(h6 - 3.0) - 1.0, 2.0 - abs(h6 - 2.0), 2.0 - abs(h6 - 4.0)));
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = saturate((mat(ColorIntensity) * hsv.z) * ((hue - 1.0) * hsv.y + 1.0));
        s.roughness = env::igcRoughness(i.texcoord7().xy);
        s.metal = sampleMap(metal, i.texcoord8().xy).x;
        s.ao = sampleMap(ao, i.texcoord8().zw).x;
        s.normal = env::igcNormal(i.texcoord10().xy);
        s.emission = sampleMap(tex86, IgcLayoutHsv.emissiveUv(i)).x * mat(EmissiveMultiplier);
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
    public static Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float cut = saturate(sampleMap(tex97, uv8.zw).x / (mat(IGCBLBSleeveScalarFrame) + mat(IGCScalarFrameOffset)));
        float kept = saturate(pow(1.0 - cut, 0.800000012) * 3.0);
        float glow = saturate(1.0 - kept) * 10.0;
        float4 base = sampleMap(albedo, uv9.xy);

        Surface s;
        s.albedo = base.rgb * float3(-0.800000012, -0.800000012, 2.0) * saturate(glow) + base.rgb;
        s.roughness = env::igcRoughness(i.texcoord7().xy);
        s.metal = sampleMap(metal, uv8.xy).x;
        s.ao = sampleMap(ao, uv9.zw).x;
        s.normal = env::igcNormal(i.texcoord10().xy);
        s.emission = glow;
        s.coverage = 1.0;
        s.alpha = kept;
        return s;
    }
};
