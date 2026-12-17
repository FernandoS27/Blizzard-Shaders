// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_opaque_veinPulsing`: the hero surface with veins. A flow map drags a vein
// normal along the base normal's UV set; a sharpened mask lays the vein normal, a
// colour ramp and an emissive ramp, both read by the flow's phase, over the surface.

#include "prelude.slangh"
/// Metal and albedo on 11, AO and the normal on 12's zw (the vein normal on its xy), the
/// detail sets on 13 and 14 (the dye mask on 14's zw), the emissive maps on 15; frost on
/// 10's z.
public struct HeroVeinLayout : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.frostMask = i.texcoord10().z;
        split(i.texcoord11(), uv.maps.metal, uv.maps.albedo);
        uv.maps.ao = i.texcoord12().zw;
        uv.maps.normal = i.texcoord12().zw;
        split(i.texcoord13(), uv.detail1, uv.detail2);
        split(i.texcoord14(), uv.detail3, uv.dyeMask);
        split(i.texcoord15(), uv.maps.emissive, uv.maps.emissiveColor);
        return uv;
    }
    public override static float2 emissiveMaskUv(float4 uv0, HeroUvs uv) { return uv0.xy; }
};

struct HeroVeinPulsingUvs
{
    float2 vein;
    [ForceInline] __init(Interpolants i) { vein = i.texcoord12().xy; }
};

public struct HeroVeinPulsing<D : IHeroDissolve, L : IHeroVariant> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroVeinPulsingUvs uvs = HeroVeinPulsingUvs(i);
        actor::Pixel px = actor::Pixel(i);
        HeroUvs uv = L.uvs(i);
        float vertexMask = uv.frostMask;

        // The flow: the clock less and plus the flow map's push, one phase per axis.
        float push = mat(FlowPower) * toSigned(sampleMap(flowMap, px.uv0.xy).x);
        float clock = scene::time() * mat(FlowSpeed);
        float phaseA = clock - push, phaseB = push + clock;
        float2 uvVein = float2(phaseA + uvs.vein.x, phaseB + uvs.vein.y);

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // The base normal, the vein normal blended over it and laid on by the sharpened mask.
        float2 baseXy = toSigned(sampleMap(normal, uv.maps.normal).xy);
        float baseZ = normalZ(baseXy);
        float2 veinXy = toSigned(sampleMap(actor::veinNormalMap, uvVein).xy);
        float veinZ = normalZ(veinXy);
        float sharpen = min(mat(SharpenMiddleValue), mat(SharpenWidth));
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 blend = float3(strength * veinXy.x + baseXy.x, strength * veinXy.y + baseXy.y, strength * (veinZ - baseZ) + baseZ);
        float veins = saturate(((sharpen - mat(SharpenMiddleValue)) + sampleMap(actor::veinMaskMap, px.uv0.xy).x) /
                               (sharpen * 2.0));
        float3 baseN = (rsqrt(dot(blend, blend)) * blend - float3(baseXy, baseZ)) * veins + float3(baseXy, baseZ);

        // Each detail set's map laid over it.
        float3 n = sets.laidStepwise(baseN);

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // The ramps, read by each phase's distance from its middle within the colour range.
        float invRange = 1.0 / mat(FlowColorRange);
        float2 uvRamp = float2(invRange * (abs(frac(phaseA) - 0.5) - (0.5 - mat(FlowColorRange))),
                               invRange * (abs(frac(phaseB) - 0.5) - (0.5 - mat(FlowColorRange))));
        float3 veinColor = sampleMapWith(actor::colorRampMap, rampSampler, uvRamp).xyz;
        float veinGlow = sampleMapWith(actor::veinGlowRampMap, rampSampler, uvRamp).x;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = lerp(sampleMap(albedo, uv.maps.albedo).xyz, veinColor, veins);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the mask toward the emissive ramp in the veins, the fresnel-weighted map
        // and the colour.
        float twoSided = mat(FresnelDoubleSided);
        float emMask = sampleMap(emissiveMaskMap, L.emissiveMaskUv(px.uv0, uv)).x;
        float mask = (mat(EmissiveAddMultiplier) * veinGlow - emMask) * veins + emMask;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps.emissive, uv.maps.emissiveColor);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = em.over(base);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? L.packedMetal(dye.tex) : sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);
        float emissive = em.term() * blood.emissionScale();

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, (emissive + glowBefore) + hit.emission()) + glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uv.maps.albedo).w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};
