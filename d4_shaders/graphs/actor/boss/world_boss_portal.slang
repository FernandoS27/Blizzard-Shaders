// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The treasure beast's portal (`worldboss_treasurebeast_portal`): the world boss,
// faded by the portal's gradient in TEXCOORD14.x. Where it fades, a ramp (tex15, by
// the fade) colours the albedo, the emission rises and the alpha falls.

#include "prelude.slangh"
__include "graphs/actor/boss/world_boss";

struct WorldBossPortalUvs
{
    float alpha, fade;
    [ForceInline] __init(Interpolants i)
    {
        alpha = i.texcoord14().x;
        fade = i.texcoord14().x;
    }
};

public struct WorldBossPortal<L : IMonsterLayout> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        WorldBossPortalUvs uvs = WorldBossPortalUvs(i);
        MonsterUvs uv = L.uvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        float2 layer = WorldBossLayerNone.layer(px.viewVec, viewNormal, px.uv0, i);
        float mask = layer.y;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalness = sampleMap(metal, uv.maps.metal).x;
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        // The portal: 1 where it has not faded in.
        float fade = 1.0 - saturate(mat(PortalFadeGradientWidth) * uvs.fade);
        float4 ramp = sampleMapWith(actor::portalRampMap, rampSampler, float2(fade, 0.5));

        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = em.over(base.xyz);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);
        color = lerp(color, ramp.xyz, ramp.w * fade) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) *
                               log2(1.0 - abs(dot(px.viewVec, normalize(viewNormal)))));
        float emission = (hit.emission() + em.term()) + mat(PortalFadeEmissiveIntensity) * fade;

        actor::Surface s;
        s.albedo = rim.over((highlight * kHighlightWeight) * actor::highlightColor() + color);
        s.roughness = WorldBossLayerNone.rough(px.uv0, layer.x, i) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         viewExposure() +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = base.w * uvs.alpha;
        return s;
    }
};
