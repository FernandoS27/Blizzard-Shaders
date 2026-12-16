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

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vneg = -p;
        float3 vd = normalize(vneg);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The wounds: the mask, sharpened by the harshness, opens with the bleeding.
        float harsh = mat(DamageWoundDissolveHarshness);
        float wound = saturate((((1.0 / harsh + 0.899999976) * durielWoundsOpen() - 0.899999976) +
                                d4Sample(tex94, uv.dissolveNoise).x) * harsh);
        float2 wb = d4Sample(tex50, i.texcoord14().zw).xy * 2.0 - 1.0;
        float wz = d4NormalZ(wb);
        float keep = (wz - 1.0) * wound + 1.0;
        float lean = wound * n.z;
        float3 nw = normalize(float3(keep * n.x + lean * wb.x, keep * n.y + lean * wb.y, keep * n.z));
        float3 nv2 = mul(nw, tbn);

        // The wound noise, parallaxed by the normal map's z along the tangent-space view.
        float3 vts = d4TangentView(vneg, g, t);
        float r = rsqrt(dot(vts, vts));
        float depth = (n.z - 0.5) * 0.0299999993;
        float2 uvNoise = float2(i.texcoord14().x - (depth * vts.x) * r, (depth * vts.y) * r + i.texcoord14().y);
        float woundNoise = d4Sample(tex98, uvNoise).x;

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;

        float frost = d4FrostCoverFlat(vertexMask, obj, uv0.xy) *
                      (1.0 - d4Sample(tex145, uv.subsurface).x) * d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        float wet = d4ActorWetness();
        color = hit.over(color);

        // The damage: a glow toward the silhouette of the half-flattened normal, and the ramp
        // the wound noise reads where the wounds are open.
        float facing = saturate(dot((g - nv2) * 0.75 + nv2, vd));
        float open = durielWoundsOpen();
        color = lerp(color, mat(DamageGlowColor).xyz, (d4Pow(facing, mat(DamageColorFresnelPower)) * 0.899999976) * open);
        float ramped = saturate((wound * 2.0) * woundNoise);
        color = lerp(color, d4Sample(tex89, float2(woundNoise, 0.0)).xyz, ramped) * d4WetDarkenMonster(metalMap, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        float pulse = sin(d4Time() * 3.0) * asfloat(0x3E4CCCD0u) + 0.899999976;
        float damage = ((d4Pow(open, mat(DamageEmissivePower)) * d4Pow(facing, mat(DamageEmissiveFresnelPower))) *
                        mat(DamageEmissiveIntensity)) * pulse;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.300000012, ramped) * d4WetRoughnessMonster(metalMap, wet);
        s.metal = d4FrostedMetal(metalMap, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv2;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + hit.emission()) +
                             damage) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
