// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The treasure beast's portal (`worldboss_treasurebeast_portal`): the world boss,
// faded by the portal's gradient in TEXCOORD14.x. Where it fades, a ramp (tex15, by
// the fade) colours the albedo, the emission rises and the alpha falls.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct WorldBossPortal<L : IMonsterLayout> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float2 layer = WorldBossLayerNone.layer(viewVec, viewNormal, uv0, i);
        float mask = layer.y;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalness = sampleMap(metal, uv.metal).x;
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        // The portal: 1 where it has not faded in.
        float fade = 1.0 - saturate(mat(PortalFadeGradientWidth) * i.texcoord14().x);
        float4 ramp = sampleMapWith(tex15, rampSampler, float2(fade, 0.5));

        float4 base = sampleMap(albedo, uv.albedo);
        float3 color = lerp(base.xyz, emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);
        color = lerp(color, ramp.xyz, ramp.w * fade) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(viewVec, normalize(viewNormal)))));
        float emission = (hit.emission() + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) +
                         mat(PortalFadeEmissiveIntensity) * fade;

        actor::Surface s;
        s.albedo = lerp((highlight * 0.25) * actor::highlightColor() + color, over.xyz, over.w * glow);
        s.roughness = WorldBossLayerNone.rough(uv0, layer.x, i) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = base.w * i.texcoord14().x;
        return s;
    }
};
