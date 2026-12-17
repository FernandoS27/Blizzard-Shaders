// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_twitch`: an item whose maps blend toward a second, twitching UV set.

#include "prelude.slangh"

struct ItemTwitchUvs
{
    float2 ao, albedo, normal, opacity, emissive, emissiveColor, twitch;
    float twitchWeight;
    [ForceInline] __init(Interpolants i)
    {
        ao = i.texcoord9().zw;
        split(i.texcoord10(), albedo, normal);
        split(i.texcoord11(), opacity, emissive);
        emissiveColor = i.texcoord12().xy;
        twitchWeight = i.texcoord13().x;
        twitch = i.texcoord13().yz;
    }
};

/// The item surface without detail sets: the normal, albedo, emissive mask and roughness
/// each blend their base sample toward one at TEXCOORD13's twitch UV by its weight (x),
/// and the opacity mask scales the vertex dither.
public struct ItemTwitch : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemTwitchUvs uv = ItemTwitchUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float w = uv.twitchWeight, iw = 1.0 - w;
        float2 tuv = uv.twitch;

        float3 n = unpackNormal(sampleMap(normal, tuv).xy) * w + unpackNormal(sampleMap(normal, uv.normal).xy) *
                   iw;

        float3 viewNormal = mul(n, px.tbn);

        float mask = sampleMap(emissiveMaskMap, tuv).x * w + sampleMap(emissiveMaskMap, px.uv0.xy).x * iw;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, px.uv0.zw).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 nfin = normalize(viewNormal);
        float glow = actor::rimGlow(nfin, actor::boundsHeight(px.objectPos));
        float4 over = actor::overrideColor();

        float4 albedoBase = sampleMap(albedo, uv.albedo);
        float3 albedoMix = sampleMap(albedo, tuv).xyz * w + albedoBase.xyz * iw;
        float3 color = em.over(albedoMix);
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        float emission = actor::itemEmission(mask + em.map, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(px.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float rough = sampleMap(roughness, tuv).x * w + sampleMap(roughness, px.uv0.xy).x * iw;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(rough) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rim2 * actor::pvpTint() + emission;
        s.visible = sampleMap(actor::opacityMap, uv.opacity).x *
                    i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = albedoBase.w;
        return s;
    }
};
