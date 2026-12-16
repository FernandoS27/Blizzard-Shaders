// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_POP_torch_cloth_opaque_pbr`: the IGC character without the procedural blood, a
// fire mask (45) wobbled by a distortion map (107) burning where the dye mask is set.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and AO in TEXCOORD12, albedo and normal in 13, the detail sets in 14 and 15.xy,
/// the dye mask in 15.zw, the distortion and the fire in 16.
public struct IgcTorchCloth : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(),
               tc16 = i.texcoord16();
        D4DetailSets sets = D4DetailSets(tc15.zw, tc14.xy, tc14.zw, tc15.xy);
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, tc13.zw).xy));
        float3 nv = mul(n, i.tangentFrame());
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float flash = d4HitFlashFresnel(nv, g, vd);
        float nDotV = dot(v, normalize(nv));

        // The dye: as the hero's.
        float4 albedoMap = d4Sample(albedo, tc13.xy);
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap.xyz, d4Sample(roughness, uv0.xy).x);
        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(dye.color * chrFresnel * mat(CharacterFresnelToggle) + dye.color);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? 0.0 : d4Sample(metal, tc12.xy).x;
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float3 lit = d4DarkenAndHighlight(color, death, highlight);
        float glow = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4Sample(tex86, uvEm).x + hit.emission()) /
                     d4Exposure(tex151, exposureSampler);

        // The fire: its mask, wobbled, to the fifth lifted; it burns orange where the dye
        // mask is, by the emissive multiplier.
        float2 wobble = clamp(d4Sample(tex107, tc16.xy).xy, 0.0, 1.0);
        float fire = d4Sample(tex45, (tc16.zw + -0.400000006) + wobble * 0.800000012).x;
        fire = d4Pow(fire, 5.0) * 5.0 + fire;
        float occlusion = d4Sample(ao, tc12.zw).x;
        float glowFire = (fire * 20.0) * glow;
        float burn = (mat(EmissiveMultiplier) * sets.mask) *
                     ((clamp(mat(EmissiveMultiplier), 0.0, 1.0) * fire) * occlusion + glowFire);

        D4ActorSurface s;
        s.albedo = lerp(lit, float3(sets.mask * 1.39999998, sets.mask * 0.349999994, sets.mask * 0.0350000001),
                        clamp(burn, 0.0, 1.0));
        s.roughness = roughDetail * d4WetRoughness(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = occlusion;
        s.viewNormal = nv;
        s.emission = burn + glowFire;
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
