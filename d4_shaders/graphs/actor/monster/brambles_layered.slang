// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The brambles monster's layered dissolve (`brambles_monster_opaque_pbr_layeredDissolve`):
// the brambles' palettes, the growths' dark tones a shade of the primary colour, eaten
// through three bands of colour by a masked dissolve map.

#include "prelude.slangh"
__include "graphs/actor/monster/brambles";

/// The growth light's shade.
static const float kBramblesLayeredShade = 0.75;

/// The interpolants this file's graphs read, by the map or value each feeds.
struct BramblesLayeredUvs
{
    [ForceInline] static float2 swipeSecond(Interpolants i) { return i.texcoord11().zw; }
    [ForceInline] static float2 dissolveNoise(Interpolants i) { return i.texcoord12().zw; }
    [ForceInline] static float2 swipe(Interpolants i) { return i.texcoord14().zw; }
    [ForceInline] static float2 metal(Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] static float2 albedo(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] static float2 normal(Interpolants i) { return i.texcoord13().xy; }
    [ForceInline] static float2 emissive(Interpolants i) { return i.texcoord13().zw; }
    [ForceInline] static float2 emissiveColor(Interpolants i) { return i.texcoord14().xy; }
    [ForceInline] static float growthAmount(Interpolants i) { return i.texcoord15().y; }
    [ForceInline] static float vertexAo(Interpolants i) { return i.texcoord15().z; }
    [ForceInline] static float spread(Interpolants i) { return i.texcoord16().x; }
    [ForceInline] static float2 growth(Interpolants i) { return i.texcoord16().yz; }
    [ForceInline] static float twig(Interpolants i) { return i.texcoord16().w; }
};

/// The dissolve, the mask in TEXCOORD12's zw and the map on the material's choice of UV.
float bramblesLayeredDissolve(Interpolants i)
{
    actor::Pixel px = actor::Pixel(i);
    float method = mat(DissolveUVMethod);
    float2 uv = method == LayerUv.First ? BramblesLayeredUvs.swipe(i)
              : method == LayerUv.Second ? BramblesLayeredUvs.swipeSecond(i)
              : actor::boundsCylinderUv(px.objectPos);
    return saturate(toSigned(mat(AlphaDissolve)) + sampleMap(actor::dissolveSwipeMap, uv).x *
                    sampleMap(actor::dissolveNoiseMap, BramblesLayeredUvs.dissolveNoise(i)).x);
}

/// Metal in TEXCOORD11, albedo in 12, the normal and the emissive map in 13, the emissive
/// colour map in 14; the growth in TEXCOORD16, its amount in 15.y, the vertex AO in 15.z.
public struct BramblesMonsterLayered : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, BramblesLayeredUvs.normal(i)).xy);
        float3 viewNormal = mul(n, px.tbn);

        float4 a = sampleMap(albedo, BramblesLayeredUvs.albedo(i));
        float spread = BramblesLayeredUvs.spread(i) * 2.0;
        float growthMap = sampleMap(actor::growthMap,
                                    float2(BramblesLayeredUvs.growth(i).x * kBramblesGrowthTiling, BramblesLayeredUvs.growth(i).y * kBramblesGrowthTiling)).x;
        float growth = max(clamp(powExp2(BramblesLayeredUvs.spread(i) * kBramblesGrowthCurve, kBramblesGrowthCurve), 0.0, 1.0), growthMap);
        float twig = max(clamp(spread * spread, 0.0, 1.0) - BramblesLayeredUvs.twig(i) * kBramblesGrowthCurve, kBramblesTwigFloor);
        float lit = (BramblesLayeredUvs.twig(i) * kBramblesTwigLight) * BramblesLayeredUvs.growthAmount(i);
        float growthGlow = min(lit * lit, 0.5);

        float3 shade = mat(BrambleProcgenGrowthLightPrimaryColor).xyz * kBramblesLayeredShade;
        float3 dark = shade - shade * a.y;
        float3 light = lerp(mat(BrambleProcgenGrowthLightPrimaryColor).xyz,
                            mat(BrambleProcgenGrowthLightSecondaryColor).xyz, a.x);
        // The map darkens to the primary shade's red alone, on every channel (as the game does).
        float3 darkByMap = (growthMap * shade.x).xxx;
        float3 branch = mat(BramblesBranchTint).xyz * a.xyz;
        float3 mixed = lerp(lerp(darkByMap, branch, twig), lerp(light, dark, growth), BramblesLayeredUvs.growthAmount(i));
        float3 base = matOn(SkinEmissive) ? lerp(mixed, mat(Color).xyz, mat(ColorLerp)) : mixed;

        actor::Emissive em = actor::Emissive(growthGlow, px, BramblesLayeredUvs.emissive(i), BramblesLayeredUvs.emissiveColor(i));
        float3 color = em.over(base);

        // The dissolve's bands: the first two colours, the third, then the skin.
        float dissolve = bramblesLayeredDissolve(i);
        float first = asSwitch(dissolve + mat(DissolveLayer1Thickness));
        float inner = dissolve + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness));
        float second = asSwitch(inner);
        float skin = asSwitch(inner + mat(DissolveLayer3Thickness));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz,
                           second);
        color = lerp(band, color, skin);

        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, BramblesLayeredUvs.metal(i)).x;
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
        emission = (mat(DissolveEmissiveIntensity) * (1.0 - second) + hit.emission()) + emission;

        float rough = sampleMap(roughness, px.uv0.xy).x;
        float twigRough = (twig * kBramblesTwigRoughScale + kBramblesTwigRoughBase) * rough;

        actor::Surface s;
        s.albedo = rim.over(color);
        s.roughness = lerp(twigRough, lerp(a.z, rough, growth), BramblesLayeredUvs.growthAmount(i)) *
                      (wet.amount * (metalMap * kWetHero.w + -kWetHero.z) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * (mat(VertexAOIntensity) * (BramblesLayeredUvs.vertexAo(i) - 1.0) + 1.0);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, emission) + rim.glow;
        s.visible = fadeKept(i);
        float china = a.w - ((1.0 - mat(ChinaHarmAlpha)) * a.w) * floor(px.uv0.x);
        s.alpha = asSwitch(bramblesLayeredDissolve(i)) * china;
        return s;
    }
};
