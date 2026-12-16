// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_twitch`: an item whose maps blend toward a second, twitching UV set.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The item surface without detail sets: the normal, albedo, emissive mask and roughness
/// each blend their base sample toward one at TEXCOORD13's twitch UV by its weight (x),
/// and the opacity mask scales the vertex dither.
public struct ItemTwitch : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float w = i.texcoord13().x, iw = 1.0 - w;
        float2 tuv = i.texcoord13().yz;

        float3 n = unpackNormal(sampleMap(normal, tuv).xy) * w + unpackNormal(sampleMap(normal, i.texcoord10().zw).xy) * iw;

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float mask = sampleMap(tex86, tuv).x * w + sampleMap(tex86, uv0).x * iw;
        float emMap = actor::emissiveMap(i.texcoord11().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord12().xy, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, i.texcoord9().xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 nfin = normalize(viewNormal);
        float glow = actor::rimGlow(nfin, actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        float4 albedoBase = sampleMap(albedo, i.texcoord10().xy);
        float3 albedoMix = sampleMap(albedo, tuv).xyz * w + albedoBase.xyz * iw;
        float3 color = lerp(albedoMix, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float rough = sampleMap(roughness, tuv).x * w + sampleMap(roughness, uv0).x * iw;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(rough) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, i.texcoord9().zw).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rim2 * actor::pvpTint() + emission;
        s.visible = sampleMap(tex87, i.texcoord11().xy).x * i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = albedoBase.w;
        return s;
    }
};
