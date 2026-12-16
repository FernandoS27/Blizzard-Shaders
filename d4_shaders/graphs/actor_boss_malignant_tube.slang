// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The malignant boss's tubes (`boss_malignantTube_vertanim_opaque` and its alpha test):
// the vampire's tint layer, the emissive map coloured through a gradient and broken by
// a noise; no rim glow or override colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 14's zw,
/// the emissive map and its noise in 15, the subsurface mask in 18's zw, AO in 19's xy.
public struct MalignantTubeLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.normal = i.texcoord12().zw;
        u.translucency = i.texcoord14().zw;
        u.emissive = i.texcoord15().xy;
        u.subsurface = i.texcoord18().zw;
        u.ao = i.texcoord19().xy;
        return u;
    }
};

public struct MalignantTube : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MalignantTubeLayout.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Where the albedo takes the tint colour: the tint map, or the masked second layer.
        float2 uvTint = mat(ZSwitchUVsetsColor1) == UvSet.Second ? i.texcoord17().zw : i.texcoord16().zw;
        float2 uvLayer = mat(ZSwitchUVsetsEmissive1) == UvSet.Second ? i.texcoord16().xy : i.texcoord15().xy;
        float2 uvMask = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord20().xy : i.texcoord19().zw;
        float tintMap = saturate(sampleMapWith(tex11, dissolveSampler, uvTint).x * mat(ColorTintIntensity));
        float mask = sampleMapWith(tex86, dissolveSampler, uvMask).x;
        float tint = (max(tintMap, mask * sampleMapWith(tex201, dissolveSampler, uvLayer).x) * mask) * mat(EmissiveToAlbedoLerp);

        // The emissive map, its fresnel flipped where the material asks, through the gradient.
        float emFresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = sampleMap(tex201, uv.emissive).x *
                      invertBy(emFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float3 gradient = sampleMap(tex92, float2(saturate(emMap), mat(ColorGradientV))).xyz;
        float noise = sampleMapWith(tex202, dissolveSampler, i.texcoord15().zw).x;
        float emLerp = saturate(mat(EmissiveGradientMultiplier) * emMap) * noise;

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, mat(ColorTint).xyz, tint);
        color = lerp(color, gradient * mat(EmissiveColor).xyz, emLerp);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float glow = sampleMapWith(tex86, dissolveSampler, i.texcoord19().zw).x + (noise * emMap) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(max(sampleMap(roughness, i.texcoord20().zw).x, tint)) *
                      wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         blood.emissionScale() * glow + hit.emission()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
