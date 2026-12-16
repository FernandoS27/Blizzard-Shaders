// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_emissiveFlicker` and its alpha test: the item surface without detail
// sets, its emissive mask flickering by two sines, one offset per vertex (TEXCOORD14.x).

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The flicker, Min..Intensity: two sines of the time, one of them shifted by @p offset.
float itemFlicker(float offset)
{
    float a = mat(EnvFlickerSpeed2) * mat(EnvFlickerSpeedFinalMult) * d4Time() + mat(EnvFlickerPositionalOffsetMult) * offset;
    float b = d4Time() * mat(EnvFlickerSpeedFinalMult) * mat(EnvFlickerSpeed);
    return ((sin(b) + sin(a)) * 0.25 + 0.5) * (mat(EnvFlickerIntensity) - mat(EnvFlickerMin)) + mat(EnvFlickerMin);
}

/// Metal and AO in TEXCOORD10, albedo and the normal in 11, the opacity mask and the
/// emissive fresnel map in 12, the emissive colour map in 13; the opacity mask scales
/// the vertex dither.
public struct ItemEmissiveFlicker : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = d4UnpackNormal(d4Sample(normal, i.texcoord11().zw).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The mask, scaled by the emissive multiplier plus its flickering self.
        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float mask = (mat(EmissiveMultiplier) + emMask * itemFlicker(i.texcoord14().x)) * emMask;
        float emMap = d4ActorEmissiveMap(i.texcoord12().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord13().xy, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hf.y);
        float metalMap = d4Sample(metal, i.texcoord10().xy).x;
        float metalness = metalMap - metalMap * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        float4 albedoBase = d4Sample(albedo, i.texcoord11().xy);
        float3 color = lerp(albedoBase.xyz, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float emission = d4ItemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = d4PvpTinted(lit, pvp);
        s.roughness = d4BloodiedRoughness(d4Sample(roughness, uv0.xy).x, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = d4Sample(ao, i.texcoord10().zw).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rim2 * d4PvpTint() + emission;
        s.visible = d4Sample(tex87, i.texcoord12().xy).x * i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoBase.w;
        return s;
    }
};
