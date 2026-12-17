// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_emissiveFlicker` and its alpha test: the item surface without detail
// sets, its emissive mask flickering by two sines, one offset per vertex (TEXCOORD14.x).

#include "prelude.slangh"

/// The two sines' average, about a half.
static const float kFlickerAverage = 0.25;

/// The flicker, Min..Intensity: two sines of the time, one of them shifted by @p offset.
float itemFlicker(float offset)
{
    float a = mat(EnvFlickerSpeed2) * mat(EnvFlickerSpeedFinalMult) * scene::time() +
              mat(EnvFlickerPositionalOffsetMult) * offset;
    float b = scene::time() * mat(EnvFlickerSpeedFinalMult) * mat(EnvFlickerSpeed);
    return ((sin(b) + sin(a)) * kFlickerAverage + 0.5) * (mat(EnvFlickerIntensity) - mat(EnvFlickerMin)) +
        mat(EnvFlickerMin);
}

struct ItemEmissiveFlickerUvs
{
    float2 metal, ao, albedo, normal, opacity, emissive, emissiveColor;
    float flickerOffset;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord10(), metal, ao);
        split(i.texcoord11(), albedo, normal);
        split(i.texcoord12(), opacity, emissive);
        emissiveColor = i.texcoord13().xy;
        flickerOffset = i.texcoord14().x;
    }
};

/// Metal and AO in TEXCOORD10, albedo and the normal in 11, the opacity mask and the
/// emissive fresnel map in 12, the emissive colour map in 13; the opacity mask scales
/// the vertex dither.
public struct ItemEmissiveFlicker : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemEmissiveFlickerUvs uv = ItemEmissiveFlickerUvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // The mask, scaled by the emissive multiplier plus its flickering self.
        float emMask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float mask = (mat(EmissiveMultiplier) + emMask * itemFlicker(uv.flickerOffset)) * emMask;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 nfin = normalize(viewNormal);
        float glow = actor::rimGlow(nfin, actor::boundsHeight(px.objectPos));
        float4 over = actor::overrideColor();

        float4 albedoBase = sampleMap(albedo, uv.albedo);
        float3 color = em.over(albedoBase.xyz);
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        float emission = actor::itemEmission(mask + em.map, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(px.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rim2 * actor::pvpTint() + emission;
        s.visible = sampleMap(actor::opacityMap, uv.opacity).x *
                    i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = albedoBase.w;
        return s;
    }
};
