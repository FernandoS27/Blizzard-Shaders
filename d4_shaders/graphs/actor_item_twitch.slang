// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_twitch`: an item whose maps blend toward a second, twitching UV set.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The item surface without detail sets: the normal, albedo, emissive mask and roughness
/// each blend their base sample toward one at TEXCOORD13's twitch UV by its weight (x),
/// and the opacity mask scales the vertex dither.
public struct ItemTwitch : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float w = i.texcoord13().x, iw = 1.0 - w;
        float2 tuv = i.texcoord13().yz;

        float3 n = d4UnpackNormal(d4Sample(normal, tuv).xy) * w + d4UnpackNormal(d4Sample(normal, i.texcoord10().zw).xy) * iw;

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float mask = d4Sample(tex86, tuv).x * w + d4Sample(tex86, uv0).x * iw;
        float emMap = d4ActorEmissiveMap(i.texcoord11().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord12().xy, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hf.y);
        float metalMap = d4Sample(metal, i.texcoord9().xy).x;
        float metalness = metalMap - metalMap * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        float4 albedoBase = d4Sample(albedo, i.texcoord10().xy);
        float3 albedoMix = d4Sample(albedo, tuv).xyz * w + albedoBase.xyz * iw;
        float3 color = lerp(albedoMix, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float emission = d4ItemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float rough = d4Sample(roughness, tuv).x * w + d4Sample(roughness, uv0).x * iw;
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = d4PvpTinted(lit, pvp);
        s.roughness = d4BloodiedRoughness(rough, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = d4Sample(ao, i.texcoord9().zw).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rim2 * d4PvpTint() + emission;
        s.visible = d4Sample(tex87, i.texcoord11().xy).x * i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoBase.w;
        return s;
    }
};
