// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' skin with a fluid mask (`monster_opaque_skin_layeredDissolve_bloodMask`):
// the layered dissolve's mask lays the first layer's colour, a metalness and a roughness
// of their own where it is clear; the dissolve map alone cuts the alpha.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The skin as `MonsterSkin<MonsterLayoutSkinLayered, ...>` lays it, the fluid where
/// the mask (texture 97) is clear.
public struct MonsterSkinBloodMask : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkinLayered.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = MonsterSkinPlain.vertexMask(i);

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float mask = MonsterSkinPlain.emissiveMask(uv0, i);
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        // The fluid: the mask's whole part, and its edge sharpened.
        float fluidMap = d4Sample(tex97, uv.dissolveNoise).x;
        float fluid = saturate(floor(fluidMap) + saturate((mat(ColorLerp) - 1.0) + fluidMap) * mat(BlendSharpness));

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = lerp(mat(FluidMetalness), metalMap - metalMap * blood, fluid);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();

        float frost = MonsterSkinPlain.frost(d4FrostCoverFlat(vertexMask, obj, uv0.xy), uv) * d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = lerp(mat(DissolveLayer1Color).xyz, lerp(color, mat(BloodColor).xyz, blood), fluid);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        color = d4Frosted(color, frost);
        float3 highlight = d4HighlightColor() * highlightFresnel;

        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float rough = d4BloodiedRoughness(d4Sample(roughness, MonsterSkinPlain.roughnessUv(uv0, i)).x, blood);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(mat(FluidRoughness), rough, fluid) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(blood)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        float cut = saturate((mat(AlphaDissolve) * 2.0 - 1.0) + d4Sample(tex94, uv.dissolveSwipe).x);
        s.alpha = d4Switch(cut) * d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
