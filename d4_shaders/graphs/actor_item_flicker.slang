// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_emissiveFlicker` and its alpha test: the item surface without detail
// sets, its emissive mask flickering by two sines, one offset per vertex (TEXCOORD14.x).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The flicker, Min..Intensity: two sines of the time, one of them shifted by @p offset.
float itemFlicker(float offset)
{
    float a = mat(EnvFlickerSpeed2) * mat(EnvFlickerSpeedFinalMult) * scene::time() + mat(EnvFlickerPositionalOffsetMult) * offset;
    float b = scene::time() * mat(EnvFlickerSpeedFinalMult) * mat(EnvFlickerSpeed);
    return ((sin(b) + sin(a)) * 0.25 + 0.5) * (mat(EnvFlickerIntensity) - mat(EnvFlickerMin)) + mat(EnvFlickerMin);
}

/// Metal and AO in TEXCOORD10, albedo and the normal in 11, the opacity mask and the
/// emissive fresnel map in 12, the emissive colour map in 13; the opacity mask scales
/// the vertex dither.
public struct ItemEmissiveFlicker : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = unpackNormal(sampleMap(normal, i.texcoord11().zw).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The mask, scaled by the emissive multiplier plus its flickering self.
        float emMask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float mask = (mat(EmissiveMultiplier) + emMask * itemFlicker(i.texcoord14().x)) * emMask;
        float emMap = actor::emissiveMap(i.texcoord12().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord13().xy, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, i.texcoord10().xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 nfin = normalize(viewNormal);
        float glow = actor::rimGlow(nfin, actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        float4 albedoBase = sampleMap(albedo, i.texcoord11().xy);
        float3 color = lerp(albedoBase.xyz, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(sampleMap(roughness, uv0.xy).x) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, i.texcoord10().zw).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rim2 * actor::pvpTint() + emission;
        s.visible = sampleMap(tex87, i.texcoord12().xy).x * i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = albedoBase.w;
        return s;
    }
};
