// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred monsters (`hatred_monster_opaque_pbr`): the maps read through a distortion
// and scrolling up, the albedo turned to the Hatred colour by the vertex colour's red,
// frost and blood; no metal, no coverage dither, and an emission left unexposed. The
// add-on's gradient colour and dissolve come from the vertex.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The maps' UV: uv0 bent by the distortion map, through @p row's transform, scrolled in v.
float2 hatredUv(uint row, float2 bent)
{
    float2 uv = matTexTransform(row, bent);
    return float2(uv.x, uv.y + scene::time() * mat(HatredTextureVScrollSpeed));
}

/// The translucency, dimmed where the translucency's mask (tex86 on TEXCOORD13) is off.
public struct HatredMonsterTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float t = saturate(max(sampleMap(tex104, i.texcoord13().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * (t * (sampleMap(tex86, i.texcoord13().xy).x * 0.75 + 0.25));
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord12().xy).x > 0.5; }
};

public struct HatredMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float red = i.color0().x;
        float vertexMask = i.texcoord10().z;
        bool addon = mat(EnableHatredAddonLerpFunction) > 0.5;

        float2 bend = sampleMapWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 bent = float2(bend.x * mat(UVDistortionGlobalStrength) + uv0.x, bend.y * mat(UVDistortionGlobalStrength) + uv0.y);

        float2 baseRaw = sampleMap(normal, hatredUv(12, bent)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The Hatred colour where the vertex's red is up, over the albedo.
        float4 a = sampleMap(albedo, hatredUv(4, bent));
        float3 hatred = saturate((a.xyz * mat(HatredColorMultiplier)) * mat(HatredColor).xyz);
        float3 base = lerp(mat(HatredBaseColorMultiplier) * a.xyz, hatred, saturate(red * 2.0 - 0.200000003));
        float3 gradient = ((i.texcoord17().yzw - base) * i.texcoord18().x) * mat(EmissiveGradientColorContribution) + base;
        base = addon ? gradient : base;

        // The emissive mask, shaped by the vertex's red.
        float shape = red >= 0.5 ? ((red * 2.0 - 1.0) / (red * 1.5 - 0.5)) * 0.5 + 0.5 : ((red * 2.0) / (4.0 - red * 6.0)) * 0.5;
        float mask = sampleMap(tex86, hatredUv(16, bent)).x * shape;
        mask = addon ? max(i.texcoord17().x, mask) : mask;
        float emMap = actor::emissiveMap(i.texcoord14().xy, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord15().xy, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        // Frost, spared where the AO (lifted by the vertex's red) is dark.
        float occlusion = sampleMap(ao, hatredUv(0, bent)).x * (red + 0.300000012);
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, occlusion, objectPos, uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);

        float3 color = lerp(base, emColor, mask * mat(EmissiveColorLerp) + emMap);
        color = blood.albedo(color);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        float wet = actor::wetness();
        color = frost.albedo(color * (1.0 - wet * 0.519999981));
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = blood.roughness(sampleMap(roughness, hatredUv(36, bent)).x) * (1.0 - wet * asfloat(0x3E8F5C2Au));

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(rough);
        s.metal = 0.0;
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(frostNormal, tbn);
        s.emission = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                     blood.emissionScale();
        s.visible = true;
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(sampleMapWith(tex46, uvNoiseSampler, i.texcoord16().xy).x));
        s.alpha = addon ? saturate(saturate(i.texcoord18().y) * dissolve) : 1.0;
        return s;
    }
};
