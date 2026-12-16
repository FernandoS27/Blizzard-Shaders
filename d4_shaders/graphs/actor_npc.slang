// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The NPCs' surface (`npc_opaque`, `_mixed` and their alpha test): the hero's dyes
// and character fresnel, a recoloured skin, the vertex colour and the death
// darkening; the vertex fade on the second colour. The skin (`npc_opaque_skin` and
// its alpha test) as the monsters' skin, over a recoloured albedo.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// One normal map, a skin mask, dyes; frost, blood, wetness, the hit flash and the
/// highlight; darker once dead.
public struct NpcOpaque : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14();
        float vertexMask = i.texcoord11().z;

        float2 baseRaw = sampleMap(normal, uvC.xy).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, uvA.zw).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, uvC.zw).x, albedoMap, sampleMap(roughness, uv0.xy).x);
        float3 base = dye.over(albedoMap);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * dye.roughness;
        float3 color = saturate(base * chrFresnel * mat(CharacterFresnelToggle) + base);

        // The skin's recolour, in HSV, where the skin mask is set.
        float4 skin = actor::skinRecolor();
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(color), skin.x, skin.y, skin.z)) * skin.w);
        color = lerp(color, recolored, sampleMap(tex145, uvB.zw).x);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        float ao = sampleMap(ao, uvB.xy).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);

        float highlightFresnel = actor::highlightFresnel(dot(viewVec, normalize(geomNormal)));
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
        s.viewNormal = mul(frostNormal, tbn);
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             blood.emissionScale() * sampleMap(tex86, uvEm).x) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uvA.zw).w;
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
        u.metal = i.texcoord12().xy;
        u.translucency = i.texcoord12().zw;
        u.albedo = i.texcoord13().xy;
        u.subsurface = i.texcoord13().zw;
        u.ao = i.texcoord14().xy;
        u.normal = i.texcoord14().zw;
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
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);
        float3 viewDir = normalize(-viewPos);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        // The skin's recolour, in HSV, where the skin mask is set.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float4 skin = actor::skinRecolor();
        float subsurface = sampleMap(tex145, uv.subsurface).x;
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(albedoMap), skin.x, skin.y, skin.z)) * skin.w);
        float3 color = lerp(albedoMap, recolored, subsurface);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(dot(normalize(viewDir), normalize(geomNormal)));

        // Dead: darker over the darkening's duration, unless held off.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, uv0.xy).x + mat(SkinRoughness)) *
                      wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) + blood.emissionScale() * sampleMap(tex86, uvEm).x) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
