// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The NPCs' surface (`npc_opaque`, `_mixed` and their alpha test): the hero's dyes
// and character fresnel, a recoloured skin, the vertex colour and the death
// darkening; the vertex fade on the second colour. The skin (`npc_opaque_skin` and
// its alpha test) as the monsters' skin, over a recoloured albedo.

#include "prelude.slangh"

/// The interpolants this file's graphs read, by the map or value each feeds.
struct NpcUvs
{
    [ForceInline] static float vertexMask(Interpolants i) { return i.texcoord11().z; }
    [ForceInline] static float2 metal(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] static float2 albedo(Interpolants i) { return i.texcoord12().zw; }
    [ForceInline] static float2 ao(Interpolants i) { return i.texcoord13().xy; }
    [ForceInline] static float2 subsurfaceMask(Interpolants i) { return i.texcoord13().zw; }
    [ForceInline] static float2 normal(Interpolants i) { return i.texcoord14().xy; }
    [ForceInline] static float2 dyeMask(Interpolants i) { return i.texcoord14().zw; }
};

/// One normal map, a skin mask, dyes; frost, blood, wetness, the hit flash and the
/// highlight; darker once dead.
public struct NpcOpaque : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = NpcUvs.vertexMask(i);

        float2 baseRaw = sampleMap(normal, NpcUvs.normal(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);

        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, NpcUvs.albedo(i)).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, NpcUvs.dyeMask(i)).x, albedoMap,
                                    sampleMap(roughness, px.uv0.xy).x);
        float3 base = dye.over(albedoMap);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
             mat(FresnelStrength)) * dye.roughness;
        float3 color = saturate(base * chrFresnel * mat(CharacterFresnelToggle) + base);

        // The skin's recolour, in HSV, where the skin mask is set.
        float4 skin = actor::skinRecolor();
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(color), skin.x, skin.y, skin.z)) * skin.w);
        color = lerp(color, recolored, sampleMap(subsurfaceMaskMap, NpcUvs.subsurfaceMask(i)).x);

        actor::HitFlash hit = px.hit(viewNormal);

        actor::Blood blood = px.blood();
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, NpcUvs.metal(i)).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        float ao = sampleMap(ao, NpcUvs.ao(i)).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);

        float highlightFresnel = actor::highlightFresnel(dot(px.viewVec, normalize(px.geomNormal)));
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = frost.albedo(color);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float skinRough = mat(SkinRoughness) + dye.roughness;
        float roughWet = blood.roughness(skinRough) * wet.smoothing(metalness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, px.tbn);
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + blood.emissionScale() *
                                    sampleMap(emissiveMaskMap, uvEm).x);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, NpcUvs.albedo(i)).w;
        return s;
    }
};

/// `npc_opaque_skin`'s maps: metal and the translucency in TEXCOORD12, albedo and the
/// subsurface mask in 13, AO and the normal in 14.
public struct NpcLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.translucency);
        split(i.texcoord13(), u.maps.albedo, u.subsurface);
        split(i.texcoord14(), u.maps.ao, u.maps.normal);
        return u;
    }
};

/// `npc_opaque_skin`: the monster skin's order over a recoloured albedo, the emission
/// the mask alone; the vertex fade on the first colour.
public struct NpcSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = NpcLayoutSkin.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = NpcUvs.vertexMask(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        // The skin's recolour, in HSV, where the skin mask is set.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        float4 skin = actor::skinRecolor();
        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(albedoMap), skin.x, skin.y, skin.z)) * skin.w);
        float3 color = lerp(albedoMap, recolored, subsurface);

        actor::Blood blood = px.blood();
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Rim rim = actor::Rim(px.glow(viewNormal));
        color = blood.albedo(color);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        actor::Frost frost =
            actor::Frost((actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(dot(normalize(px.viewDir), normalize(px.geomNormal)));

        // Dead: darker over the darkening's duration, unless held off.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, px.uv0.xy).x + mat(SkinRoughness)) *
                      wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + blood.emissionScale() *
                                    sampleMap(emissiveMaskMap, uvEm).x);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
