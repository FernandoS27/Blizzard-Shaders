// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred monsters (`hatred_monster_opaque_pbr`): the maps read through a distortion
// and scrolling up, the albedo turned to the Hatred colour by the vertex colour's red,
// frost and blood; no metal, no coverage dither, and an emission left unexposed. The
// add-on's gradient colour and dissolve come from the vertex.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The maps' UV: uv0 bent by the distortion map, through @p row's transform, scrolled in v.
float2 hatredUv(uint row, float2 bent)
{
    float2 uv = d4MatTexTransform(row, bent);
    return float2(uv.x, uv.y + d4Time() * mat(HatredTextureVScrollSpeed));
}

/// The translucency, dimmed where the translucency's mask (tex86 on TEXCOORD13) is off.
public struct HatredMonsterTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord13().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * (t * (d4Sample(tex86, i.texcoord13().xy).x * 0.75 + 0.25));
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord12().xy).x > 0.5; }
};

public struct HatredMonster : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float red = i.color0().x;
        float vertexMask = i.texcoord10().z;
        bool addon = mat(EnableHatredAddonLerpFunction) > 0.5;

        float2 bend = d4SampleWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 bent = float2(bend.x * mat(UVDistortionGlobalStrength) + uv0.x, bend.y * mat(UVDistortionGlobalStrength) + uv0.y);

        float2 nbRaw = d4Sample(normal, hatredUv(12, bent)).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The Hatred colour where the vertex's red is up, over the albedo.
        float4 a = d4Sample(albedo, hatredUv(4, bent));
        float3 hatred = saturate((a.xyz * mat(HatredColorMultiplier)) * mat(HatredColor).xyz);
        float3 base = lerp(mat(HatredBaseColorMultiplier) * a.xyz, hatred, saturate(red * 2.0 - 0.200000003));
        float3 gradient = ((i.texcoord17().yzw - base) * i.texcoord18().x) * mat(EmissiveGradientColorContribution) + base;
        base = addon ? gradient : base;

        // The emissive mask, shaped by the vertex's red.
        float shape = red >= 0.5 ? ((red * 2.0 - 1.0) / (red * 1.5 - 0.5)) * 0.5 + 0.5 : ((red * 2.0) / (4.0 - red * 6.0)) * 0.5;
        float mask = d4Sample(tex86, hatredUv(16, bent)).x * shape;
        mask = addon ? max(i.texcoord17().x, mask) : mask;
        float emMap = d4ActorEmissiveMap(i.texcoord14().xy, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord15().xy, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        // Frost, spared where the AO (lifted by the vertex's red) is dark.
        float occlusion = d4Sample(ao, hatredUv(0, bent)).x * (red + 0.300000012);
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, occlusion, obj, uv0.xy);
        float3 nf = d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj);

        float3 color = lerp(base, emColor, mask * mat(EmissiveColorLerp) + emMap);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = hit.over(color);
        color = d4VertexColorTinted(color, i);
        float wet = d4ActorWetness();
        color = d4Frosted(color * (1.0 - wet * 0.519999981), frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float rough = d4BloodiedRoughness(d4Sample(roughness, hatredUv(36, bent)).x, blood) * (1.0 - wet * asfloat(0x3E8F5C2Au));

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(rough, frost);
        s.metal = 0.0;
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(nf, tbn);
        s.emission = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                     d4BloodEmissionScale(blood);
        s.visible = true;
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(d4SampleWith(tex46, uvNoiseSampler, i.texcoord16().xy).x));
        s.alpha = addon ? saturate(saturate(i.texcoord18().y) * dissolve) : 1.0;
        return s;
    }
};
