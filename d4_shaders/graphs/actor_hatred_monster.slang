// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred monsters (`hatred_monster_opaque_pbr`): the maps read through a distortion
// and scrolling up, the albedo turned to the Hatred colour by the vertex colour's red,
// frost and blood; no metal, no coverage dither, and an emission left unexposed. The
// add-on's gradient colour and dissolve come from the vertex.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The maps' UV: uv0 bent by the distortion map, through @p row's transform, scrolled in v.
float2 hatredUv(uint row, float2 bent)
{
    float2 uv = d4MatTexTransform(row, bent);
    return float2(uv.x, uv.y + d4Time() * mat(HatredTextureVScrollSpeed));
}

/// The translucency, dimmed where the translucency's mask (tex86 on TEXCOORD13) is off.
public struct HatredMonsterTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord13().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * (t * (d4Sample(tex86, i.texcoord13().xy).x * 0.75 + 0.25));
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord12().xy).x > 0.5; }
};

public struct HatredMonster : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float red = i.color0().x;
        float vertexMask = i.texcoord10().z;
        bool addon = mat(EnableHatredAddonLerpFunction) > 0.5;

        float2 bend = d4SampleWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 bent = float2(bend.x * mat(UVDistortionGlobalStrength) + uv0.x, bend.y * mat(UVDistortionGlobalStrength) + uv0.y);

        float2 nbRaw = d4Sample(normal, hatredUv(12, bent)).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The Hatred colour where the vertex's red is up, over the albedo.
        float4 a = d4Sample(albedo, hatredUv(4, bent));
        float3 hatred = saturate((a.xyz * mat(HatredColorMultiplier)) * mat(HatredColor).xyz);
        float3 base = lerp(mat(HatredBaseColorMultiplier) * a.xyz, hatred, saturate(red * 2.0 - 0.200000003));
        float3 gradient = ((i.texcoord17().yzw - base) * i.texcoord18().x) * mat(EmissiveGradientColorContribution) + base;
        base = addon ? gradient : base;

        // The emissive mask, shaped by the vertex's red.
        float shape = red >= 0.5 ? ((red * 2.0 - 1.0) / (red * 1.5 - 0.5)) * 0.5 + 0.5 : ((red * 2.0) / (4.0 - red * 6.0)) * 0.5;
        float mask = d4Sample(tex86, hatredUv(16, bent)).x * shape;
        mask = addon ? max(i.texcoord17().x, mask) : mask;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord14().xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord15().xy;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        // Frost, spared where the AO (lifted by the vertex's red) is dark.
        float occlusion = d4Sample(ao, hatredUv(0, bent)).x * (red + 0.300000012);
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(occlusion) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((0.800000012 - nbRaw.x) + ice.x * 0.400000006) + nb.x,
                           frost * ((0.800000012 - nbRaw.y) + ice.y * 0.400000006) + nb.y,
                           frost * ((1.0 - zb) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + zb);

        float3 color = lerp(base, emColor, mask * mat(EmissiveColorLerp) + emMap);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp(color * (1.0 - wet * 0.519999981), float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float rough = lerp(d4Sample(roughness, hatredUv(36, bent)).x, 0.100000001, blood) * (1.0 - wet * asfloat(0x3E8F5C2Au));

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(rough, 0.800000012, frost);
        s.metal = 0.0;
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(nf, tbn);
        s.emission = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                     (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017);
        s.visible = true;
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(d4SampleWith(tex46, uvNoiseSampler, i.texcoord16().xy).x));
        s.alpha = addon ? saturate(saturate(i.texcoord18().y) * dissolve) : 1.0;
        return s;
    }
};
