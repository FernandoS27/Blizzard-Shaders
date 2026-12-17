// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Duriel's abdomen (`boss_duriel_abdomen`): the monster skin with wounds in place of
// blood. As the boss bleeds, a mask opens the wounds: their normal map is blended in,
// a parallaxed noise reads a colour ramp over the skin, and the damage glows.

#include "prelude.slangh"

/// The wounds' opening by the bloodiness, their edge, the parallax depth, the facing's
/// lean, the damage glow's strength, the pulse's rate, swing (0.2 folded) and base, and the
/// wound's roughness.
static const float kDurielWoundsOpen = 1.5;
static const float kDurielWoundEdge = 0.9;
static const float kDurielDepth = 0.03;
static const float kDurielLean = 0.75;
static const float kDurielDamageGlow = 0.9;
static const float kDurielPulseRate = 3.0;
static const float kDurielPulseSwing = asfloat(0x3E4CCCD0u);
static const float kDurielPulseBase = 0.9;
static const float kDurielWoundRoughness = 0.3;

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the wound noise and
/// normal in 14, the normal in 15, the translucency and emissive maps in 16, the emissive
/// colour map in 17, the wound mask in 18.
public struct DurielAbdomenLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        split(i.texcoord12(), u.maps.metal, u.maps.albedo);
        split(i.texcoord13(), u.subsurface, u.maps.ao);
        u.maps.normal = i.texcoord15().xy;
        split(i.texcoord16(), u.translucency, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord17().xy;
        u.dissolveNoise = i.texcoord18().xy;
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// How far the wounds are open: the bloodiness, 0 at two thirds and up.
float durielWoundsOpen() { return saturate(kDurielWoundsOpen - actor::bloodiness() * kDurielWoundsOpen); }

struct DurielAbdomenUvs
{
    float vertexMask;
    float2 noise, woundNormal;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord14(), noise, woundNormal);
    }
};

public struct DurielAbdomen : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        DurielAbdomenUvs uvs = DurielAbdomenUvs(i);
        MonsterUvs uv = DurielAbdomenLayout.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float vertexMask = uvs.vertexMask;

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(n, tbn);

        float3 vneg = -px.viewPos;
        float3 vd = normalize(vneg);
        float3 viewVec = normalize(vd);
        float gDotV = dot(viewVec, normalize(px.geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, px.geomNormal, vd);

        // The wounds: the mask, sharpened by the harshness, opens with the bleeding.
        float harsh = mat(DamageWoundDissolveHarshness);
        float wound = saturate((((1.0 / harsh + kDurielWoundEdge) * durielWoundsOpen() - kDurielWoundEdge) +
                                sampleMap(actor::dissolveSwipeMap, uv.dissolveNoise).x) * harsh);
        float2 wb = toSigned(sampleMap(actor::woundNormalMap, uvs.woundNormal).xy);
        float wz = normalZ(wb);
        float keep = (wz - 1.0) * wound + 1.0;
        float lean = wound * n.z;
        float3 nw = normalize(float3(keep * n.x + lean * wb.x, keep * n.y + lean * wb.y, keep * n.z));
        float3 nv2 = mul(nw, tbn);

        // The wound noise, parallaxed by the normal map's z along the tangent-space view.
        float3 vts = tangentView(vneg, px.geomNormal, tangent);
        float r = rsqrt(dot(vts, vts));
        float depth = (n.z - 0.5) * kDurielDepth;
        float2 uvNoise = float2(uvs.noise.x - (depth * vts.x) * r, (depth * vts.y) * r + uvs.noise.y);
        float woundNoise = sampleMap(actor::woundNoiseMap, uvNoise).x;

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.maps.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(px.objectPos, uv.maps.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::HitFlash hit = actor::HitFlash(flash, px.viewPos);
        float metalMap = sampleMap(metal, uv.maps.metal).x;

        actor::Frost frost = actor::Frost(actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) *
                                          (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x) *
                                          actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.maps.albedo).xyz, emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);

        // The damage: a glow toward the silhouette of the half-flattened normal, and the ramp
        // the wound noise reads where the wounds are open.
        float facing = saturate(dot((px.geomNormal - nv2) * kDurielLean + nv2, vd));
        float open = durielWoundsOpen();
        color = lerp(color, mat(DamageGlowColor).xyz,
                     (powExp2(facing, mat(DamageColorFresnelPower)) * kDurielDamageGlow) * open);
        float ramped = saturate((wound * 2.0) * woundNoise);
        color = lerp(color, sampleMap(actor::colorRampMap, float2(woundNoise, 0.0)).xyz, ramped) *
                wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        float pulse = sin(scene::time() * kDurielPulseRate) * kDurielPulseSwing + kDurielPulseBase;
        float damage = ((powExp2(open, mat(DamageEmissivePower)) * powExp2(facing, mat(DamageEmissiveFresnelPower))) *
                        mat(DamageEmissiveIntensity)) * pulse;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(sampleMap(roughness, px.uv0.xy).x, kDurielWoundRoughness, ramped) * wet.smoothing(metalMap);
        s.metal = frost.metal(metalMap);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = nv2;
        s.emission = actor::emitted(highlight,
                                    ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) +
                                     hit.emission()) + damage);
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
