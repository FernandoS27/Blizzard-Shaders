// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_POP_torch_cloth_opaque_pbr`: the IGC character without the procedural blood, a
// fire mask (45) wobbled by a distortion map (107) burning where the dye mask is set.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and AO in TEXCOORD12, albedo and normal in 13, the detail sets in 14 and 15.xy,
/// the dye mask in 15.zw, the distortion and the fire in 16.
public struct IgcTorchCloth : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(),
               tc16 = i.texcoord16();
        actor::DetailSets sets = actor::DetailSets(tc15.zw, tc14.xy, tc14.zw, tc15.xy);
        float3 n = sets.laid(unpackNormal(sampleMap(normal, tc13.zw).xy));
        float3 viewNormal = mul(n, i.tangentFrame());
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));

        // The dye: as the hero's.
        float4 albedoMap = sampleMap(albedo, tc13.xy);
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap.xyz, sampleMap(roughness, uv0.xy).x);
        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(dye.color * chrFresnel * mat(CharacterFresnelToggle) + dye.color);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? 0.0 : sampleMap(metal, tc12.xy).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float3 lit = actor::darkenAndHighlight(color, death, highlight);
        float glow = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         sampleMap(tex86, uvEm).x + hit.emission()) /
                     readExposure(tex151, exposureSampler);

        // The fire: its mask, wobbled, to the fifth lifted; it burns orange where the dye
        // mask is, by the emissive multiplier.
        float2 wobble = clamp(sampleMap(tex107, tc16.xy).xy, 0.0, 1.0);
        float fire = sampleMap(tex45, (tc16.zw + -0.400000006) + wobble * 0.800000012).x;
        fire = powExp2(fire, 5.0) * 5.0 + fire;
        float occlusion = sampleMap(ao, tc12.zw).x;
        float glowFire = (fire * 20.0) * glow;
        float burn = (mat(EmissiveMultiplier) * sets.mask) *
                     ((clamp(mat(EmissiveMultiplier), 0.0, 1.0) * fire) * occlusion + glowFire);

        actor::Surface s;
        s.albedo = lerp(lit, float3(sets.mask * 1.39999998, sets.mask * 0.349999994, sets.mask * 0.0350000001),
                        clamp(burn, 0.0, 1.0));
        s.roughness = roughDetail * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = occlusion;
        s.viewNormal = viewNormal;
        s.emission = burn + glowFire;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
