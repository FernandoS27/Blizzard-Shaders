// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The brambles monster (`brambles_monster_opaque_pbr`): branches and procedural growths
// coloured from palettes by the albedo's channels, the growth laid on by the vertex's
// values; the vertex colour, the hit flash, the highlight and the rim glow over it.

#include "prelude.slangh"

/// The growth map's tiling, the growth's and the twig's curves, the twigs' floor and light.
static const float kBramblesGrowthTiling = 8.0;
static const float kBramblesGrowthCurve = 1.5;
static const float kBramblesTwigFloor = 0.3;
static const float kBramblesTwigLight = 1.75;
/// The twigs' roughness (0.2 as the graph folds it).
static const float kBramblesTwigRoughScale = asfloat(0x3E4CCCCCu);
static const float kBramblesTwigRoughBase = 0.8;

struct BramblesMonsterUvs
{
    float2 metal, albedo, emissive, normal, emissiveColor, growth;
    float growthAmount, vertexAo, spread, twig;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord11(), metal, albedo);
        split(i.texcoord12(), emissive, normal);
        emissiveColor = i.texcoord13().xy;
        growthAmount = i.texcoord14().y;
        vertexAo = i.texcoord14().z;
        spread = i.texcoord15().x;
        growth = i.texcoord15().yz;
        twig = i.texcoord15().w;
    }
};

/// Metal and albedo in TEXCOORD11, the emissive map and the normal in 12, the emissive
/// colour map in 13; the growth's amount in TEXCOORD14.y and 15, the vertex AO in 14.z.
public struct BramblesMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        BramblesMonsterUvs uv = BramblesMonsterUvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // The growths: where the vertex grows them (or the growth map does), and the twigs.
        float4 a = sampleMap(albedo, uv.albedo);
        float spread = uv.spread * 2.0;
        float growthMap = sampleMap(actor::growthMap,
                                    float2(uv.growth.x * kBramblesGrowthTiling, uv.growth.y * kBramblesGrowthTiling)).x;
        float growth = max(clamp(powExp2(uv.spread * kBramblesGrowthCurve, kBramblesGrowthCurve), 0.0, 1.0), growthMap);
        float twig = max(clamp(spread * spread, 0.0, 1.0) - uv.twig * kBramblesGrowthCurve, kBramblesTwigFloor);
        float lit = (uv.twig * kBramblesTwigLight) * uv.growthAmount;
        float growthGlow = min(lit * lit, 0.5);

        float3 dark = lerp(mat(BrambleProcgenGrowthsDarkPrimaryColor).xyz,
                           mat(BrambleProcgenGrowthsDarkSecondaryColor).xyz, a.y);
        float3 light = lerp(mat(BrambleProcgenGrowthLightPrimaryColor).xyz,
                            mat(BrambleProcgenGrowthLightSecondaryColor).xyz, a.x);
        float3 darkByMap = lerp(mat(BrambleProcgenGrowthsDarkSecondaryColor).xyz,
                                mat(BrambleProcgenGrowthsDarkPrimaryColor).xyz,
                                growthMap);
        float3 branch = mat(BramblesBranchTint).xyz * a.xyz;
        float3 mixed = lerp(lerp(darkByMap, branch, twig), lerp(light, dark, growth), uv.growthAmount);
        float3 base = matOn(SkinEmissive) ? lerp(mixed, mat(Color).xyz, mat(ColorLerp)) : mixed;

        actor::Emissive em = actor::Emissive(growthGlow, px, uv.emissive, uv.emissiveColor);
        float3 color = em.over(base);

        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.metal).x;
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));

        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = hit.over(color);
        float3 vertexColor = mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0;
        color = (matOn(UseVertexColor) ? color * vertexColor : color) * wet.darkening(metalMap);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        color = actor::darkenAndHighlight(color, death, highlight);

        float emission = em.term();
        emission = matOn(SkinEmissive) ? mat(EmissiveMin) * (1.0 - emission) + emission : emission;

        float rough = sampleMap(roughness, px.uv0.xy).x;
        float twigRough = (twig * kBramblesTwigRoughScale + kBramblesTwigRoughBase) * rough;

        actor::Surface s;
        s.albedo = rim.over(color);
        s.roughness = lerp(twigRough, lerp(a.z, rough, growth), uv.growthAmount) *
                      (wet.amount * (metalMap * kWetHero.w + -kWetHero.z) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * (mat(VertexAOIntensity) * (uv.vertexAo - 1.0) + 1.0);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, emission + hit.emission()) + rim.glow;
        s.visible = fadeKept(i);
        s.alpha = a.w - ((1.0 - mat(ChinaHarmAlpha)) * a.w) * floor(px.uv0.x);
        return s;
    }
};
