// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vines monster (`vines_monster_opaque_pbr`): the monster's plain surface over an
// albedo turned in HSV, tinted where it is bright and the vertex says it is lush, and
// lit through where the vertex marks it translucent.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the emissive map in 13, the normal and the
/// emissive colour in 14.
MonsterUvs vinesUvs(D4Interpolants i)
{
    MonsterUvs u = (MonsterUvs)0;
    u.metal = i.texcoord12().xy;
    u.albedo = i.texcoord12().zw;
    u.ao = i.texcoord13().xy;
    u.emissive = i.texcoord13().zw;
    u.normal = i.texcoord14().xy;
    u.emissiveColor = i.texcoord14().zw;
    return u;
}

/// How lush the vertex says the vine is (TEXCOORD15's x or z), squared.
float vinesLush(D4Interpolants i)
{
    float lush = max(i.texcoord15().x, i.texcoord15().z) * 1.20000005;
    return lush * lush;
}

/// The albedo turned in HSV, tinted where bright by the lushness, and darkened by
/// TEXCOORD15's z off where the vertex (15.y) says.
float3 vinesColor(D4Interpolants i)
{
    float3 a = d4Sample(albedo, i.texcoord12().zw).xyz;
    float3 rgb = d4HsvToRgb(d4HsvShift(d4RgbToHsv(a), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
    float4 v15 = i.texcoord15();
    float bright = dot(rgb, float3(0.333000004, 0.333000004, 0.333000004)) * 3.5;
    float3 tint = mat(ColorTint).xyz * saturate(bright * bright);
    float3 shade = float3(v15.z * 0.994477987 + 0.00552200014, v15.z * 0.991626978 + 0.00837299973,
                          v15.z * 0.997067988 + 0.00293199997) * rgb;
    return ((rgb - shade) + saturate(vinesLush(i)) * (tint - rgb)) * v15.y + shade;
}

/// Lit through on the silhouette where TEXCOORD15's y is set.
public struct VinesTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float3 vd = normalize(-i.viewPosition());
        float facing = saturate(exp2(log2(abs(dot(vd, i.viewNormal())) * 1.29999995) * 1.29999995));
        return ((1.0 - facing) * vinesColor(i)) * mat(TranslucencyAlbedoMultiplier);
    }
    public static bool on(D4Interpolants i) { return i.texcoord15().y > 0.5; }
};

public struct VinesMonster : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = vinesUvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float3 base = vinesColor(i);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, f.emColor, f.emLerp);
        color = lerp(color, mat(BloodColor).xyz, f.blood);
        color = monsterFlashWet(f, color, i);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), f.frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - f.gDotV) * mat(ChrHighlightFresnelPower));
        float3 nvf = mul(f.nf, f.tbn);
        float glow = d4ActorRimGlow(normalize(nvf), f.height);
        float4 over = d4ActorOverrideColor();

        // Rougher where the vertex is lush.
        float rough = exp2(log2(d4Sample(roughness, uv0).x) * 1.29999995);
        rough = lerp(rough, saturate(rough + 0.300000012), saturate((i.texcoord15().y - 1.0) + vinesLush(i)));
        float roughWet = lerp(rough, 0.100000001, f.blood) * (f.wet * (f.metalness * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(f.metalness * 1.20000005);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp(mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, f.death)), over.xyz,
                        over.w * glow);
        s.roughness = lerp(roughWet, 0.800000012, f.frost);
        s.metal = metalSat - metalSat * f.frost;
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (1.0 - clamp(f.blood, 0.0, 1.0) * 0.920000017) * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             f.proximity * f.flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
