// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_SLA_amalgam_monster_opaque_subsurface_pbr`: the monster skin without the rim glow
// and the override colour; its emissive colour is two maps added, its emission a
// third map's cubed glow, lifted by a vertex value and lerped by the world dye mask.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal and the
/// translucency in 14; the emissive mask in 15.zw, the glow and the first colour map in
/// 16, the second colour map and the world dye mask in 17.
public struct IgcAmalgamLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.subsurface = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord14().zw;
        u.emissive = i.texcoord15().zw;
        u.emissiveColor = i.texcoord16().zw;
        return u;
    }
};

public struct IgcAmalgamSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = IgcAmalgamLayout.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float vertexGlow = i.texcoord18().x;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 viewNormal = mul(n, i.tangentFrame());
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask by the emissive map; the colour from two maps added.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emLerp = saturate((mask * sampleMap(tex202, uv.emissive).x) * mat(EmissiveColorLerp) + vertexGlow);
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture
                             ? sampleMap(tex11, uv.emissiveColor).xyz + sampleMap(tex13, i.texcoord17().xy).xyz
                             : mat(EmissiveColor).xyz;

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) *
                       (1.0 - sampleMap(tex145, uv.subsurface).x)) *
                      actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        // The glow: the third map cubed, five times, at least 1, by the mask.
        float glow = mat(EmissiveTextureMultiplier) *
                     (max(powExp2(sampleMap(tex203, i.texcoord16().xy).x, 3.0) * 5.0, 1.0) * mask + vertexGlow);
        glow = lerp(glow, mat(EmissiveMultiplier2) * glow, sampleMap(worldDyeMask, i.texcoord17().zw).x);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, uv0.xy).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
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
