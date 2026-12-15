// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Duriel's abdomen (`boss_duriel_abdomen`): the monster skin with wounds in place of
// blood. As the boss bleeds, a mask opens the wounds: their normal map is blended in,
// a parallaxed noise reads a colour ramp over the skin, and the damage glows.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the wound noise and
/// normal in 14, the normal in 15, the translucency and emissive maps in 16, the emissive
/// colour map in 17, the wound mask in 18.
public struct DurielAbdomenLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.subsurface = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord15().xy;
        u.translucency = i.texcoord16().xy;
        u.emissive = i.texcoord16().zw;
        u.emissiveColor = i.texcoord17().xy;
        u.dissolveNoise = i.texcoord18().xy;
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// How far the wounds are open: the bloodiness, 0 at two thirds and up.
float durielWoundsOpen() { return saturate(1.5 - d4Bloodiness() * 1.5); }

public struct DurielAbdomen : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = DurielAbdomenLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 c = cross(g, t.xyz);
        float3 bitangent = c * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vneg = -p;
        float3 vd = normalize(vneg);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The wounds: the mask, sharpened by the harshness, opens with the bleeding.
        float harsh = mat(DamageWoundDissolveHarshness);
        float wound = saturate((((1.0 / harsh + 0.899999976) * durielWoundsOpen() - 0.899999976) +
                                d4Sample(tex94, uv.dissolveNoise).x) * harsh);
        float2 wb = d4Sample(tex50, i.texcoord14().zw).xy * 2.0 - 1.0;
        float wz = sqrt(max(1.0 - wb.x * wb.x - wb.y * wb.y, 0.0));
        float keep = (wz - 1.0) * wound + 1.0;
        float lean = wound * n.z;
        float3 nw = normalize(float3(keep * n.x + lean * wb.x, keep * n.y + lean * wb.y, keep * n.z));
        float3 nv2 = mul(nw, tbn);

        // The wound noise, parallaxed by the normal map's z along the tangent-space view.
        float3 vts = float3(mad(t.z, vneg.z, mad(t.y, vneg.y, t.x * vneg.x)),
                            mad(bitangent.z, vneg.z, mad(bitangent.y, vneg.y, (t.w * vneg.x) * c.x)),
                            mad(g.z, vneg.z, mad(g.y, vneg.y, g.x * vneg.x)));
        float r = rsqrt(dot(vts, vts));
        float depth = (n.z - 0.5) * 0.0299999993;
        float2 uvNoise = float2(i.texcoord14().x - (depth * vts.x) * r, (depth * vts.y) * r + i.texcoord14().y);
        float woundNoise = d4Sample(tex98, uvNoise).x;

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;

        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                      (1.0 - d4Sample(tex145, uv.subsurface).x) * d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalMap * 0.180000007) * -0.649999976) * wet + 1.0;
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;

        // The damage: a glow toward the silhouette of the half-flattened normal, and the ramp
        // the wound noise reads where the wounds are open.
        float facing = saturate(dot((g - nv2) * 0.75 + nv2, vd));
        float open = durielWoundsOpen();
        color = lerp(color, mat(DamageGlowColor).xyz, (exp2(log2(facing) * mat(DamageColorFresnelPower)) * 0.899999976) * open);
        float ramped = saturate((wound * 2.0) * woundNoise);
        color = lerp(color, d4Sample(tex89, float2(woundNoise, 0.0)).xyz, ramped) * wetDarken;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float metalSat = saturate(metalMap * 1.20000005);

        float pulse = sin(d4Time() * 3.0) * asfloat(0x3E4CCCD0u) + 0.899999976;
        float damage = ((exp2(log2(open) * mat(DamageEmissivePower)) * exp2(log2(facing) * mat(DamageEmissiveFresnelPower))) *
                        mat(DamageEmissiveIntensity)) * pulse;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.300000012, ramped) *
                      (wet * (metalMap * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv2;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + proximity * flashBoosted) +
                             damage) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
