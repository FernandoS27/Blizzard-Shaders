// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The NPCs' surface (`npc_opaque`, `_mixed` and their alpha test): the hero's dyes
// and character fresnel, a recoloured skin, the vertex colour and the death
// darkening; the vertex fade on the second colour. The skin (`npc_opaque_skin` and
// its alpha test) as the monsters' skin, over a recoloured albedo.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// One normal map, a skin mask, dyes; frost, blood, wetness, the hit flash and the
/// highlight; darker once dead.
public struct NpcOpaque : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14();
        float vertexMask = i.texcoord11().z;

        float2 nbRaw = d4Sample(normal, uvC.xy).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));

        // The dye: as the hero's.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        D4Dye dye = D4Dye(uv0.xy, d4Sample(tex54, uvC.zw).x, albedoMap, d4Sample(roughness, uv0.xy).x);
        float3 base = dye.over(albedoMap);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * dye.roughness;
        float3 color = saturate(base * chrFresnel * mat(CharacterFresnelToggle) + base);

        // The skin's recolour, in HSV, where the skin mask is set.
        float4 skin = d4SkinRecolor();
        float3 recolored = saturate(d4HsvToRgb(d4HsvShift(d4RgbToHsv(color), skin.x, skin.y, skin.z)) * skin.w);
        color = lerp(color, recolored, d4Sample(tex145, uvB.zw).x);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float ao = d4Sample(ao, uvB.xy).x;
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nf = d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj);

        float highlightFresnel = d4ActorHighlightFresnel(dot(v, normalize(g)));
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = d4Frosted(color, frost);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float skinRough = mat(SkinRoughness) + dye.roughness;
        float roughWet = d4BloodiedRoughness(skinRough, blood) * d4WetRoughness(metalness, wet);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             d4BloodEmissionScale(blood) * d4Sample(tex86, uvEm).x) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uvA.zw).w;
        return s;
    }
};

/// `npc_opaque_skin`'s maps: metal and the translucency in TEXCOORD12, albedo and the
/// subsurface mask in 13, AO and the normal in 14.
public struct NpcLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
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
public struct NpcSkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = NpcLayoutSkin.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);
        float3 vd = normalize(-p);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        // The skin's recolour, in HSV, where the skin mask is set.
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        float4 skin = d4SkinRecolor();
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float3 recolored = saturate(d4HsvToRgb(d4HsvShift(d4RgbToHsv(albedoMap), skin.x, skin.y, skin.z)) * skin.w);
        float3 color = lerp(albedoMap, recolored, subsurface);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float frost = (d4FrostCoverFlat(vertexMask, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(dot(normalize(vd), normalize(g)));

        // Dead: darker over the darkening's duration, unless held off.
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(d4Sample(roughness, uv0.xy).x + mat(SkinRoughness), blood) *
                      d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) + d4BloodEmissionScale(blood) * d4Sample(tex86, uvEm).x) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
