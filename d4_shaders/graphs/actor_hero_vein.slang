// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_opaque_veinPulsing`: the hero surface with veins. A flow map drags a vein
// normal along the base normal's UV set; a sharpened mask lays the vein normal, a
// colour ramp and an emissive ramp, both read by the flow's phase, over the surface.

implementing d4_shaders;
using namespace diablo4;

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
    public override static float4 baseUvs(Interpolants i) { return i.texcoord11(); }
    public override static float4 aoNormalUvs(Interpolants i) { return float4(i.texcoord12().zw, i.texcoord12().zw); }
    public override static float2 emissiveMaskUv(float4 uv0, Interpolants i) { return uv0.xy; }
    public override static float frostMask(Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(Interpolants i) { return i.texcoord14(); }
    public override static float4 emissiveUvs(Interpolants i) { return i.texcoord15(); }
};

public struct HeroVeinPulsing<D : IHeroDissolve, L : IHeroVariant> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        // The flow: the clock less and plus the flow map's push, one phase per axis.
        float push = mat(FlowPower) * (sampleMap(tex88, uv0.xy).x * 2.0 - 1.0);
        float clock = scene::time() * mat(FlowSpeed);
        float phaseA = clock - push, phaseB = push + clock;
        float2 uvVein = float2(phaseA + i.texcoord12().x, phaseB + i.texcoord12().y);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // The base normal, the vein normal blended over it and laid on by the sharpened mask.
        float2 baseXy = sampleMap(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float2 veinXy = sampleMap(tex51, uvVein).xy * 2.0 - 1.0;
        float veinZ = normalZ(veinXy);
        float sharpen = min(mat(SharpenMiddleValue), mat(SharpenWidth));
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 blend = float3(strength * veinXy.x + baseXy.x, strength * veinXy.y + baseXy.y, strength * (veinZ - baseZ) + baseZ);
        float veins = saturate(((sharpen - mat(SharpenMiddleValue)) + sampleMap(tex221, uv0.xy).x) / (sharpen * 2.0));
        float3 baseN = (rsqrt(dot(blend, blend)) * blend - float3(baseXy, baseZ)) * veins + float3(baseXy, baseZ);

        // Each detail set's map laid over it.
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        // The ramps, read by each phase's distance from its middle within the colour range.
        float invRange = 1.0 / mat(FlowColorRange);
        float2 uvRamp = float2(invRange * (abs(frac(phaseA) - 0.5) - (0.5 - mat(FlowColorRange))),
                               invRange * (abs(frac(phaseB) - 0.5) - (0.5 - mat(FlowColorRange))));
        float3 veinColor = sampleMapWith(tex89, rampSampler, uvRamp).xyz;
        float veinGlow = sampleMapWith(tex90, rampSampler, uvRamp).x;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = lerp(sampleMap(albedo, uvA.zw).xyz, veinColor, veins);
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask toward the emissive ramp in the veins, the fresnel-weighted map
        // and the colour.
        float twoSided = mat(FresnelDoubleSided);
        float emMask = sampleMap(tex86, L.emissiveMaskUv(uv0, i)).x;
        float mask = (mat(EmissiveAddMultiplier) * veinGlow - emMask) * veins + emMask;
        float emMap = actor::emissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);
        float emissive = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                         blood.emissionScale();

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (emissive + glowBefore) + hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uvA.zw).w, actor::boundsAngle(objectPos), i);
        return s;
    }
};
