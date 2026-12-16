// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The treasure beast's portal (`worldboss_treasurebeast_portal`): the world boss,
// faded by the portal's gradient in TEXCOORD14.x. Where it fades, a ramp (tex15, by
// the fade) colours the albedo, the emission rises and the alpha falls.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct WorldBossPortal<L : IMonsterLayout> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float2 layer = WorldBossLayerNone.layer(v, nv, uv0, i);
        float mask = layer.y;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 hf = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalness = d4Sample(metal, uv.metal).x;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // The portal: 1 where it has not faded in.
        float fade = 1.0 - saturate(mat(PortalFadeGradientWidth) * i.texcoord14().x);
        float4 ramp = d4SampleWith(tex15, rampSampler, float2(fade, 0.5));

        float4 base = d4Sample(albedo, uv.albedo);
        float3 color = lerp(base.xyz, emColor, emLerp);
        float wet = d4ActorWetness();
        color = hit.over(color);
        color = lerp(color, ramp.xyz, ramp.w * fade) * d4WetDarkenMonster(metalness, wet);
        float highlight = exp2((hf.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(v, normalize(nv)))));
        float emission = (hit.emission() + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) +
                         mat(PortalFadeEmissiveIntensity) * fade;

        D4ActorSurface s;
        s.albedo = lerp((highlight * 0.25) * d4HighlightColor() + color, over.xyz, over.w * glow);
        s.roughness = WorldBossLayerNone.rough(uv0, layer.x, i) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (emission + (highlight * (1.0 - emission)) * d4LumaRec709(d4HighlightColor())) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = base.w * i.texcoord14().x;
        return s;
    }
};
