// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The brambles monster (`brambles_monster_opaque_pbr`): branches and procedural growths
// coloured from palettes by the albedo's channels, the growth laid on by the vertex's
// values; the vertex colour, the hit flash, the highlight and the rim glow over it.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD11, the emissive map and the normal in 12, the emissive
/// colour map in 13; the growth's amount in TEXCOORD14.y and 15, the vertex AO in 14.z.
public struct BramblesMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float4 v14 = i.texcoord14(), v15 = i.texcoord15();

        float3 n = unpackNormal(sampleMap(normal, i.texcoord12().zw).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The growths: where the vertex grows them (or the growth map does), and the twigs.
        float4 a = sampleMap(albedo, i.texcoord11().zw);
        float spread = v15.x * 2.0;
        float growthMap = sampleMap(tex108, float2(v15.y * 8.0, v15.z * 8.0)).x;
        float growth = max(clamp(powExp2(v15.x * 1.5, 1.5), 0.0, 1.0), growthMap);
        float twig = max(clamp(spread * spread, 0.0, 1.0) - v15.w * 1.5, 0.300000012);
        float lit = (v15.w * 1.75) * v14.y;
        float growthGlow = min(lit * lit, 0.5);

        float3 dark = lerp(mat(BrambleProcgenGrowthsDarkPrimaryColor).xyz, mat(BrambleProcgenGrowthsDarkSecondaryColor).xyz, a.y);
        float3 light = lerp(mat(BrambleProcgenGrowthLightPrimaryColor).xyz, mat(BrambleProcgenGrowthLightSecondaryColor).xyz, a.x);
        float3 darkByMap = lerp(mat(BrambleProcgenGrowthsDarkSecondaryColor).xyz, mat(BrambleProcgenGrowthsDarkPrimaryColor).xyz,
                                growthMap);
        float3 branch = mat(BramblesBranchTint).xyz * a.xyz;
        float3 mixed = lerp(lerp(darkByMap, branch, twig), lerp(light, dark, growth), v14.y);
        float3 base = mat(SkinEmissive) > 0.5 ? lerp(mixed, mat(Color).xyz, mat(ColorLerp)) : mixed;

        float emMap = actor::emissiveMap(i.texcoord12().xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * growthGlow + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord13().xy, D4_MATTEX_EMISSIVE);
        float3 color = lerp(base, emColor, emLerp);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, i.texcoord11().xy).x;
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();

        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = hit.over(color);
        float3 vertexColor = mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0;
        color = (mat(UseVertexColor) > 0.5 ? color * vertexColor : color) * wet.darkening(metalMap);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        color = actor::darkenAndHighlight(color, death, highlight);

        float emission = (mat(EmissiveTextureMultiplier) * (emMap + growthGlow)) * mat(EmissiveMultiplier);
        emission = mat(SkinEmissive) > 0.5 ? mat(EmissiveMin) * (1.0 - emission) + emission : emission;

        float rough = sampleMap(roughness, i.texcoord8().xy).x;
        float twigRough = (twig * asfloat(0x3E4CCCCCu) + 0.800000012) * rough;

        actor::Surface s;
        s.albedo = lerp(color, over.xyz, over.w * glow);
        s.roughness = lerp(twigRough, lerp(a.z, rough, growth), v14.y) *
                      (wet.amount * (metalMap * asfloat(0x3DAC0833u) + asfloat(0xBE8F5C2Au)) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * (mat(VertexAOIntensity) * (v14.z - 1.0) + 1.0);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), emission + hit.emission()) /
                         readExposure(tex151, exposureSampler) + glow;
        s.visible = fadeKept(i);
        s.alpha = a.w - ((1.0 - mat(ChinaHarmAlpha)) * a.w) * floor(i.texcoord8().x);
        return s;
    }
};
