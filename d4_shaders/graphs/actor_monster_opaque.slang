// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' plain surface (`monster_opaque`, its alpha test, the mummy's flesh
// and the dissolve): one normal map bent by the frost, the vertex colour and the
// death darkening; the vertex fade on the second colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14; the dissolve wraps around the bounds.
public struct MonsterLayoutOpaque : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.ao = i.texcoord12().zw;
        u.emissive = i.texcoord13().xy;
        u.albedo = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.emissiveColor = i.texcoord14().zw;
        float4 obj = i.texcoord7();
        u.dissolveNoise = float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// The mummy's flesh: albedo and the emissive map trade places.
public struct MonsterLayoutMummy : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = MonsterLayoutOpaque.uvs(i);
        u.albedo = i.texcoord13().xy;
        u.emissive = i.texcoord13().zw;
        return u;
    }
};

/// What the albedo and roughness maps make of the flesh.
public interface IMonsterFlesh
{
    static float3 albedo(float3 map, float rough);
    static float roughness(float rough, float3 map);
}

public struct MonsterFleshPlain : IMonsterFlesh
{
    public static float3 albedo(float3 map, float rough) { return map; }
    public static float roughness(float rough, float3 map) { return rough; }
};

/// The mummy's: the albedo darkened by the roughness map, its hue turned and paled;
/// rougher where the map is smooth and the flesh dark.
public struct MonsterFleshMummy : IMonsterFlesh
{
    public static float3 albedo(float3 map, float rough)
    {
        float3 hsv = d4RgbToHsv(map * rough);
        return d4HsvToRgb(float3(hsv.x + 0.0450000018, hsv.y - 0.0350000001, hsv.z));
    }
    public static float roughness(float rough, float3 map)
    {
        return exp2(log2((1.0 - rough) + d4RgbToHsv(map * rough).z) * 1.20000005);
    }
};

/// What both monster graphs take before they part: the mapped and frosted normals,
/// the frost, the hit flash, blood and the emissive inputs.
struct MonsterOpaqueFront
{
    float3 nv, nf, vd, v, emColor, flashColor;
    float3x3 tbn;
    float ao, frost, flash, flashBoosted, tintWeight, mask, emMap, emLerp;
    float blood, metalness, gDotV, proximity, wet, height, death;
};

/// Where the fronts part: the vertex mask, the frost's last factors and the emissive mask.
public interface IMonsterFront
{
    static float vertexMask(D4Interpolants i);
    static float frost(float frost, MonsterUvs uv);
    static float mask(D4Interpolants i);
}

public struct MonsterFrontPlain : IMonsterFront
{
    public static float vertexMask(D4Interpolants i) { return i.texcoord11().z; }
    public static float frost(float frost, MonsterUvs uv) { return d4ActorSurfaceState().y * frost; }
    public static float mask(D4Interpolants i)
    {
        return d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord9().xy : i.texcoord8().xy).x;
    }
};

MonsterOpaqueFront monsterOpaqueFront(D4Interpolants i, MonsterUvs uv) { return monsterFrontWith<MonsterFrontPlain>(i, uv); }

MonsterOpaqueFront monsterFrontWith<F : IMonsterFront>(D4Interpolants i, MonsterUvs uv)
{
    MonsterOpaqueFront f = monsterFrontBare<F>(i, uv);
    f.blood = d4ActorBlood(tex159, i.texcoord7(), mat(BloodinessBias), mat(BloodColor).w);
    float metalMap = d4Sample(metal, uv.metal).x;
    f.metalness = metalMap - metalMap * f.blood;
    return f;
}

/// The front without blood, for a program with no blood map: WGSL keeps a sample dxc drops.
MonsterOpaqueFront monsterFrontBare<F : IMonsterFront>(D4Interpolants i, MonsterUvs uv)
{
    MonsterOpaqueFront f;
    float3 p = i.viewPosition(), g = i.viewNormal();
    float4 t = i.viewTangent();
    float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
    float vertexMask = F.vertexMask(i);

    float2 nbRaw = d4Sample(normal, uv.normal).xy * 2.0;
    float2 nb = nbRaw - 1.0;
    float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
    float3 bitangent = cross(g, t.xyz) * t.w;
    f.tbn = float3x3(t.xyz, bitangent, g);
    f.nv = mul(float3(nb, zb), f.tbn);

    f.vd = normalize(-p);
    f.v = normalize(f.vd);
    f.gDotV = dot(f.v, normalize(g));

    // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
    float3 nv = f.nv;
    float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
    float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
    f.flash = saturate(exp2(log2(abs(dot(f.vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
    float4 hf = d4HitFlash();
    float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, f.flash))) * hf.y)) * hf.x;
    f.flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
    f.tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, f.flash))) * hf.y);
    f.flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
    f.proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));

    // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
    f.ao = d4Sample(ao, uv.ao).x;
    float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
    float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
    float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
    float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                        saturate(saturate(1.0 - exp2(log2(f.ao) * 15.0)) * frostHigh + frostHigh);
    float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
    f.frost = F.frost(saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))),
                      uv);
    float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
    float2 iceN = ice * 2.0 - 1.0;
    f.nf = float3(f.frost * ((0.800000012 - nbRaw.x) + ice.x * 0.400000006) + nb.x,
                  f.frost * ((0.800000012 - nbRaw.y) + ice.y * 0.400000006) + nb.y,
                  f.frost * ((1.0 - zb) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + zb);

    // Emission: the mask, the fresnel-weighted map and the colour.
    f.mask = F.mask(i);
    float emFresnel = d4ActorFresnel(f.gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
    f.emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
    float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                        : uv.emissiveColor;
    f.emLerp = mat(EmissiveColorLerp) * f.mask + f.emMap;
    f.emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                : mat(EmissiveColor).xyz;

    f.blood = 0.0;
    f.metalness = d4Sample(metal, uv.metal).x;
    f.wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
    f.height = d4BoundsHeight(obj);
    float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
    f.death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));
    return f;
}

/// The flash over a colour, then the vertex colour and the wet darkening.
float3 monsterFlashWet(MonsterOpaqueFront f, float3 color, D4Interpolants i)
{
    float3 tinted = saturate((d4HitFlashTint() - 1.0) * f.tintWeight + 1.0) * color;
    color = f.proximity * ((tinted - color) + (f.flashColor - tinted) * saturate(f.flashBoosted)) + color;
    float wetDarken = (saturate(0.800000012 - f.metalness * 0.24000001) * -0.649999976) * f.wet + 1.0;
    if (mat(UseVertexColor) > 0.5)
        color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
    return color * wetDarken;
}

/// `monster_opaque`: a skin colour laid over the albedo where the material says so,
/// blood, the hit flash, wetness and frost; darker once dead; the override colour
/// last, on the rim of the frosted normal, whose glow adds after the exposure.
public struct MonsterOpaque<L : IMonsterLayout, F : IMonsterFlesh> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float rough = d4Sample(roughness, uv0).x;
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        float3 base = F.albedo(albedoMap, rough);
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
        float roughWet = lerp(F.roughness(rough, albedoMap), 0.100000001, f.blood) *
                         (f.wet * (f.metalness * 0.0840000138 - 0.280000031) + 1.0);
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

/// `monster_opaque_dissolve`: as the skin orders it, the override colour before the
/// flash on the rim of the unfrosted normal, its glow inside the exposure.
public struct MonsterOpaqueDissolve<L : IMonsterLayout, O : IMonsterOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i) { return MonsterDissolveSurface<L, O, MonsterFrontPlain>.evaluate(i); }
};

/// The dissolve's surface on the front @p F.
public struct MonsterDissolveSurface<L : IMonsterLayout, O : IMonsterOpacity, F : IMonsterFront> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterFrontWith<F>(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float glow = d4ActorRimGlow(normalize(f.nv), f.height);
        float4 over = d4ActorOverrideColor();
        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, f.emColor, f.emLerp);
        color = lerp(color, mat(BloodColor).xyz, f.blood);
        color = lerp(color, over.xyz, over.w * glow);
        color = monsterFlashWet(f, color, i);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), f.frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - f.gDotV) * mat(ChrHighlightFresnelPower));
        float roughWet = lerp(d4Sample(roughness, uv0).x, 0.100000001, f.blood) *
                         (f.wet * (f.metalness * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(f.metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, f.death));
        s.roughness = lerp(roughWet, 0.800000012, f.frost);
        s.metal = metalSat - metalSat * f.frost;
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.nf, f.tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (f.proximity * f.flashBoosted + glow) +
                             ((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                 (1.0 - clamp(f.blood, 0.0, 1.0) * 0.920000017)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
