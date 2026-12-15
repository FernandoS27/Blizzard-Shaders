// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_opaque_subsurface_pbr_doubleSided`: the IGC program's procedural blood and detail
// normals over the undyed albedo, with the subsurface's wetness, lit through by a
// translucency map where its mask is set.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo (the blood's flow) in TEXCOORD12, the normal in 13, the distortion in
/// 14, the normal mask in 15.zw, AO in 16.zw, the masked normal and the first detail set
/// in 17, the second set and the dye mask in 18, the third in 19.
public struct IgcPbrSetsSubsurface : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(D4Interpolants i)
    {
        float4 tc12 = i.texcoord12(), tc17 = i.texcoord17(), tc18 = i.texcoord18();
        return igcPbrUvs(float4(tc12.xy, tc17.xy), float4(tc12.zw, i.texcoord16().zw),
                         float4(i.texcoord13().xy, tc17.zw), float4(tc18.xy, i.texcoord19().xy),
                         float4(tc18.zw, i.texcoord14().xy), float4(i.texcoord15().zw, 0.0, 0.0));
    }
};

/// The translucency map (TEXCOORD13.zw), kept above a floor, tints the colour map (14.zw)
/// where the subsurface mask (16.xy) is set.
public struct IgcTranslucencyTwoSided : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord13().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, i.texcoord14().zw).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord16().xy).x > 0.5; }
};

/// IgcPbr without the dye and the character fresnel; the alpha is its own map (15.xy).
public struct IgcSubsurfaceTwoSided : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcPbrUvs uv = IgcPbrSetsSubsurface.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        IgcPbrNormals nn = igcPbrNormals(uv, i);
        float3 v = normalize(nn.vd);

        // The blood's dark red over the albedo.
        float3 color = d4Sample(albedo, uv.b.xy).xyz;
        color = float3(color.x + (0.0511219986 - color.x) * nn.cover, color.y - color.y * nn.cover,
                       color.z - color.z * nn.cover);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, nn.flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, nn.flash))) * hf.y);
        float metalness = d4Sample(metal, uv.a.xy).x;
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = color * wetDarken;

        float roughDetail = saturate((((d4Sample(tex218, uv.c.zw).x * 2.0 - 1.0) * nn.d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uv.d.xy).x * 2.0 - 1.0) * nn.d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uv.d.zw).x * 2.0 - 1.0) * nn.d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, uv0.xy).x);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughDetail, 0.100000001, nn.cover) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, uv.b.zw).x;
        s.viewNormal = mul(nn.blood, nn.tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4Sample(tex86, uvEm).x + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(tex108, i.texcoord15().xy).x;
        return s;
    }
};
