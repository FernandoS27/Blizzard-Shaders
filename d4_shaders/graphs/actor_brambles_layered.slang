// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The brambles monster's layered dissolve (`brambles_monster_opaque_pbr_layeredDissolve`):
// the brambles' palettes, the growths' dark tones a shade of the primary colour, eaten
// through three bands of colour by a masked dissolve map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The dissolve, the mask in TEXCOORD12's zw and the map on the material's choice of UV.
float bramblesLayeredDissolve(Interpolants i)
{
    float4 objectPos = i.texcoord7();
    float method = mat(DissolveUVMethod);
    float2 uv = method == LayerUv.First ? i.texcoord14().zw
              : method == LayerUv.Second ? i.texcoord11().zw
              : actor::boundsCylinderUv(objectPos);
    return saturate((mat(AlphaDissolve) * 2.0 - 1.0) + sampleMap(tex94, uv).x * sampleMap(tex97, i.texcoord12().zw).x);
}

/// Metal in TEXCOORD11, albedo in 12, the normal and the emissive map in 13, the emissive
/// colour map in 14; the growth in TEXCOORD16, its amount in 15.y, the vertex AO in 15.z.
public struct BramblesMonsterLayered : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float4 v15 = i.texcoord15(), v16 = i.texcoord16();

        float3 n = unpackNormal(sampleMap(normal, i.texcoord13().xy).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float4 a = sampleMap(albedo, i.texcoord12().xy);
        float spread = v16.x * 2.0;
        float growthMap = sampleMap(tex108, float2(v16.y * 8.0, v16.z * 8.0)).x;
        float growth = max(clamp(powExp2(v16.x * 1.5, 1.5), 0.0, 1.0), growthMap);
        float twig = max(clamp(spread * spread, 0.0, 1.0) - v16.w * 1.5, 0.300000012);
        float lit = (v16.w * 1.75) * v15.y;
        float growthGlow = min(lit * lit, 0.5);

        float3 shade = mat(BrambleProcgenGrowthLightPrimaryColor).xyz * 0.75;
        float3 dark = shade - shade * a.y;
        float3 light = lerp(mat(BrambleProcgenGrowthLightPrimaryColor).xyz, mat(BrambleProcgenGrowthLightSecondaryColor).xyz, a.x);
        // The map darkens to the primary shade's red alone, on every channel (as the game does).
        float3 darkByMap = (growthMap * shade.x).xxx;
        float3 branch = mat(BramblesBranchTint).xyz * a.xyz;
        float3 mixed = lerp(lerp(darkByMap, branch, twig), lerp(light, dark, growth), v15.y);
        float3 base = mat(SkinEmissive) > 0.5 ? lerp(mixed, mat(Color).xyz, mat(ColorLerp)) : mixed;

        float emMap = actor::emissiveMap(i.texcoord13().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * growthGlow + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().xy, D4_MATTEX_EMISSIVE);
        float3 color = lerp(base, emColor, emLerp);

        // The dissolve's bands: the first two colours, the third, then the skin.
        float dissolve = bramblesLayeredDissolve(i);
        float first = asSwitch(dissolve + mat(DissolveLayer1Thickness));
        float inner = dissolve + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness));
        float second = asSwitch(inner);
        float skin = asSwitch(inner + mat(DissolveLayer3Thickness));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first), mat(DissolveLayer3Color).xyz,
                           second);
        color = lerp(band, color, skin);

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
        emission = (mat(DissolveEmissiveIntensity) * (1.0 - second) + hit.emission()) + emission;

        float rough = sampleMap(roughness, i.texcoord8().xy).x;
        float twigRough = (twig * asfloat(0x3E4CCCCCu) + 0.800000012) * rough;

        actor::Surface s;
        s.albedo = lerp(color, over.xyz, over.w * glow);
        s.roughness = lerp(twigRough, lerp(a.z, rough, growth), v15.y) *
                      (wet.amount * (metalMap * asfloat(0x3DAC0833u) + asfloat(0xBE8F5C2Au)) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * (mat(VertexAOIntensity) * (v15.z - 1.0) + 1.0);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), emission) / readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        float china = a.w - ((1.0 - mat(ChinaHarmAlpha)) * a.w) * floor(i.texcoord8().x);
        s.alpha = asSwitch(bramblesLayeredDissolve(i)) * china;
        return s;
    }
};
