// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_opaque_veinPulsing`: the hero surface with veins. A flow map drags a vein
// normal along the base normal's UV set; a sharpened mask lays the vein normal, a
// colour ramp and an emissive ramp, both read by the flow's phase, over the surface.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo on 11, AO and the normal on 12's zw (the vein normal on its xy), the
/// detail sets on 13 and 14 (the dye mask on 14's zw), the emissive maps on 15; frost on
/// 10's z.
public struct HeroVeinLayout : IHeroVariant
{
    public override static float4 baseUvs(D4Interpolants i) { return i.texcoord11(); }
    public override static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord12().zw, i.texcoord12().zw); }
    public override static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return uv0.xy; }
    public override static float frostMask(D4Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(D4Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(D4Interpolants i) { return i.texcoord14(); }
    public override static float4 emissiveUvs(D4Interpolants i) { return i.texcoord15(); }
};

public struct HeroVeinPulsing<D : IHeroDissolve, L : IHeroVariant> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        // The flow: the clock less and plus the flow map's push, one phase per axis.
        float push = mat(FlowPower) * (d4Sample(tex88, uv0.xy).x * 2.0 - 1.0);
        float clock = d4Time() * mat(FlowSpeed);
        float phaseA = clock - push, phaseB = push + clock;
        float2 uvVein = float2(phaseA + i.texcoord12().x, phaseB + i.texcoord12().y);

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // The base normal, the vein normal blended over it and laid on by the sharpened mask.
        float2 baseXy = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float2 veinXy = d4Sample(tex51, uvVein).xy * 2.0 - 1.0;
        float veinZ = d4NormalZ(veinXy);
        float sharpen = min(mat(SharpenMiddleValue), mat(SharpenWidth));
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 blend = float3(strength * veinXy.x + baseXy.x, strength * veinXy.y + baseXy.y, strength * (veinZ - baseZ) + baseZ);
        float veins = saturate(((sharpen - mat(SharpenMiddleValue)) + d4Sample(tex221, uv0.xy).x) / (sharpen * 2.0));
        float3 baseN = (rsqrt(dot(blend, blend)) * blend - float3(baseXy, baseZ)) * veins + float3(baseXy, baseZ);

        // Each detail set's map laid over it.
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        // The ramps, read by each phase's distance from its middle within the colour range.
        float invRange = 1.0 / mat(FlowColorRange);
        float2 uvRamp = float2(invRange * (abs(frac(phaseA) - 0.5) - (0.5 - mat(FlowColorRange))),
                               invRange * (abs(frac(phaseB) - 0.5) - (0.5 - mat(FlowColorRange))));
        float3 veinColor = d4SampleWith(tex89, rampSampler, uvRamp).xyz;
        float veinGlow = d4SampleWith(tex90, rampSampler, uvRamp).x;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = lerp(d4Sample(albedo, uvA.zw).xyz, veinColor, veins);
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);

        // Emission: the mask toward the emissive ramp in the veins, the fresnel-weighted map
        // and the colour.
        float twoSided = mat(FresnelDoubleSided);
        float emMask = d4Sample(tex86, L.emissiveMaskUv(uv0, i)).x;
        float mask = (mat(EmissiveAddMultiplier) * veinGlow - emMask) * veins + emMask;
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);
        float emissive = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                         d4BloodEmissionScale(blood);

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (emissive + glowBefore) + hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(d4Sample(albedo, uvA.zw).w, d4BoundsAngle(obj), i);
        return s;
    }
};
