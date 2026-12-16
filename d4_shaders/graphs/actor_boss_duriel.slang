// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Duriel's abdomen (`boss_duriel_abdomen`): the monster skin with wounds in place of
// blood. As the boss bleeds, a mask opens the wounds: their normal map is blended in,
// a parallaxed noise reads a colour ramp over the skin, and the damage glows.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the wound noise and
/// normal in 14, the normal in 15, the translucency and emissive maps in 16, the emissive
/// colour map in 17, the wound mask in 18.
public struct DurielAbdomenLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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
float durielWoundsOpen() { return saturate(1.5 - actor::bloodiness() * 1.5); }

public struct DurielAbdomen : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = DurielAbdomenLayout.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(n, tbn);

        float3 vneg = -viewPos;
        float3 vd = normalize(vneg);
        float3 viewVec = normalize(vd);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, vd);

        // The wounds: the mask, sharpened by the harshness, opens with the bleeding.
        float harsh = mat(DamageWoundDissolveHarshness);
        float wound = saturate((((1.0 / harsh + 0.899999976) * durielWoundsOpen() - 0.899999976) +
                                sampleMap(tex94, uv.dissolveNoise).x) * harsh);
        float2 wb = sampleMap(tex50, i.texcoord14().zw).xy * 2.0 - 1.0;
        float wz = normalZ(wb);
        float keep = (wz - 1.0) * wound + 1.0;
        float lean = wound * n.z;
        float3 nw = normalize(float3(keep * n.x + lean * wb.x, keep * n.y + lean * wb.y, keep * n.z));
        float3 nv2 = mul(nw, tbn);

        // The wound noise, parallaxed by the normal map's z along the tangent-space view.
        float3 vts = tangentView(vneg, geomNormal, tangent);
        float r = rsqrt(dot(vts, vts));
        float depth = (n.z - 0.5) * 0.0299999993;
        float2 uvNoise = float2(i.texcoord14().x - (depth * vts.x) * r, (depth * vts.y) * r + i.texcoord14().y);
        float woundNoise = sampleMap(tex98, uvNoise).x;

        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;

        actor::Frost frost = actor::Frost(actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) *
                      (1.0 - sampleMap(tex145, uv.subsurface).x) * actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);

        // The damage: a glow toward the silhouette of the half-flattened normal, and the ramp
        // the wound noise reads where the wounds are open.
        float facing = saturate(dot((geomNormal - nv2) * 0.75 + nv2, vd));
        float open = durielWoundsOpen();
        color = lerp(color, mat(DamageGlowColor).xyz, (powExp2(facing, mat(DamageColorFresnelPower)) * 0.899999976) * open);
        float ramped = saturate((wound * 2.0) * woundNoise);
        color = lerp(color, sampleMap(tex89, float2(woundNoise, 0.0)).xyz, ramped) * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        float pulse = sin(scene::time() * 3.0) * asfloat(0x3E4CCCD0u) + 0.899999976;
        float damage = ((powExp2(open, mat(DamageEmissivePower)) * powExp2(facing, mat(DamageEmissiveFresnelPower))) *
                        mat(DamageEmissiveIntensity)) * pulse;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(sampleMap(roughness, uv0.xy).x, 0.300000012, ramped) * wet.smoothing(metalMap);
        s.metal = frost.metal(metalMap);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv2;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + hit.emission()) +
                             damage) /
                     readExposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
