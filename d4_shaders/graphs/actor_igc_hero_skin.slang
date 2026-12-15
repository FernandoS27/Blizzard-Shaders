// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_hero_opaque_subsurface_pbr_bloodLerp`: the hero's skin tone, recolour and body
// art under the IGC program's procedural blood (or masked normal map), without frost,
// the actor's blood or the emissive colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The IGC sets: metal and albedo (the blood's flow) in TEXCOORD12, the normal and the
/// skin's mask in 13, the translucency and the distortion in 14, the normal mask and AO
/// in 15, the subsurface mask and the masked normal in 16, the detail sets in 17 and
/// 18.zw, the dye mask in 18.xy, the cavity map in 19.
public struct IgcHeroSkinLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.normal = i.texcoord13().xy;
        u.translucency = i.texcoord14().xy;
        u.ao = i.texcoord15().zw;
        u.subsurface = i.texcoord16().xy;
        return u;
    }
};

public struct IgcHeroSkinBlood : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 tc12 = i.texcoord12(), tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc17 = i.texcoord17(),
               tc18 = i.texcoord18();
        IgcPbrUvs uv = igcPbrUvs(float4(tc12.xy, tc16.zw), float4(tc12.zw, tc15.zw), float4(i.texcoord13().xy, tc17.xy),
                                 float4(tc17.zw, tc18.zw), float4(tc18.xy, i.texcoord14().zw), float4(tc15.xy, 0.0, 0.0));
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        IgcPbrNormals nn = igcPbrNormals(uv, i);
        float3 v = normalize(nn.vd);

        // The skin tone: the ramp at the mask's place, where the subsurface mask is.
        float subsurface = d4Sample(tex145, tc16.xy).x;
        float3 skinMask = d4Sample(tex228, i.texcoord13().zw).xyz;
        float tonePos = skinMask.y * subsurface;
        float t2 = tonePos * 2.0;
        float3 tone;
        if (tonePos > 0.5)
            tone = lerp(d4HeroSkinTone(1), d4HeroSkinTone(2), t2 - 1.0);
        else
            tone = lerp(d4HeroSkinTone(0), d4HeroSkinTone(1), t2);
        float skinArea = skinMask.x * subsurface;

        // The albedo recoloured where the subsurface is; the tone, shaded by the recolour,
        // over it where the mask covers; then the body art and the blood's dark red.
        float4 albedoMap = d4Sample(albedo, uv.b.xy);
        float4 recolor = d4SkinRecolor();
        float3 recolored = saturate(d4HsvToRgb(d4HsvShift(d4RgbToHsv(albedoMap.xyz), recolor.x, recolor.y, recolor.z)) *
                                    recolor.w);
        float3 base = lerp(albedoMap.xyz, recolored, subsurface);
        float shade = d4HeroSkin().x;
        float3 color = ((tone - base) + shade * (recolored * tone - tone)) * skinArea + base;
        float4 art = d4Sample(tex230, uv0.xy);
        float artAmount = d4HeroSkin().y * (mat(IsBodyMaterial) > 0.5 ? 0.0 : art.w);
        color = lerp(color, art.xyz, artAmount);
        color = float3(color.x + (0.0511219986 - color.x) * nn.cover, color.y - color.y * nn.cover,
                       color.z - color.z * nn.cover);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, nn.flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, nn.flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;

        // Metal: the skin's where the mask covers (less by the mask's blue), the art's over it.
        float4 skinSurface = d4HeroSkinSurface();
        float metalMap = d4Sample(metal, uv.a.xy).x;
        float skinMetal = skinSurface.z * ((skinMask.z - 1.0) * d4HeroSkin().w + 1.0);
        float metalSkin = (skinMetal - metalMap) * skinArea + metalMap;
        float metalness = (d4HeroSkinArtMetal() - metalSkin) * artAmount + metalSkin;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = color * wetDarken;

        // Roughness: the detail sets' over the map, less in the cavities, plus the skin's;
        // the skin's own where the mask covers (kept by row 20's x), the art's offset over it.
        float roughDetail = (((d4Sample(tex218, uv.c.zw).x * 2.0 - 1.0) * nn.d1) * mat(RoughnessIntensityDetailMap1) +
                             ((d4Sample(tex219, uv.d.xy).x * 2.0 - 1.0) * nn.d2) * mat(RoughnessIntensityDetailMap2)) +
                            ((d4Sample(tex220, uv.d.zw).x * 2.0 - 1.0) * nn.d3) * mat(RoughnessIntensityDetailMap3);
        float cavity = 1.0 - mat(CavityMapRoughnessBlend) * d4Sample(tex120, i.texcoord19().xy).x;
        float rough = mat(SkinRoughness) + cavity * saturate(roughDetail + d4Sample(roughness, uv0.xy).x);
        float toSkin = (skinSurface.y - rough) * skinArea;
        float roughSkin = (toSkin + rough) - shade * toSkin;
        float roughArt = (saturate((skinSurface.w * 2.0 - 1.0) + roughSkin) - roughSkin) * artAmount + roughSkin;

        // Emission: the mask leaning to the skin's glow.
        float toneMax = max(max(tone.x, tone.y), tone.z);
        float skinGlow = (((skinMask.x * skinMask.z) * (1.0 / max(toneMax, 0.100000001))) * (1.0 - d4HeroSkin().w)) *
                         d4HeroSkin().z;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float emMask = d4Sample(tex86, uvEm).x;

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughArt, 0.100000001, nn.cover) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = mat(AOMultiplier) * saturate(d4Sample(ao, uv.b.zw).x + mat(SkinAOAdd));
        s.viewNormal = mul(nn.blood, nn.tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (emMask + proximity * flashBoosted) + (skinGlow - emMask) * skinArea) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
