// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `boss_butcher_opaque_alphatest`: the plain monster (graphs/actor_monster_opaque.slang)
// with its own blood: two scrolls of a blood map around the bounds, raised by a power
// of the bloodiness, darken the albedo toward red. Its emissive mask is two maps, added
// or multiplied by the blend mode; no skin colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct BossButcher : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;

        float2 nbRaw = d4Sample(normal, i.texcoord12().zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = d4Sample(ao, i.texcoord12().xy).x;
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);
        float3 nf = d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj);

        // Blood: the map scrolled down and up around the bounds, the bloodiness (or the
        // material's override) to a power lifting it.
        float angle = d4BoundsAngle(obj), down = 1.0 - d4BoundsAt(obj, 2);
        float scroll = d4Time() * 0.00499999989;
        float bloodMap = d4Sample(tex12, float2(angle * 0.75, (down + scroll) * 0.75)).x *
                         d4Sample(tex12, float2(angle * 3.0, (down - scroll) * 3.0)).x;
        float bloodiness = mat(BloodinessOverride) >= 0.0 ? mat(BloodinessOverride) : d4Bloodiness();
        float lift = d4Pow(bloodiness, mat(BloodinessPower)) - 1.0;
        float raised = saturate(saturate(bloodMap * mat(BloodinessMultiplier)) + lift) - lift;
        float blood = saturate(raised > -lift ? raised * 1.29999995 : 0.0);

        // Emission: two masks, the fresnel-weighted map and the colour.
        float mask1 = mat(EmissiveMultiplier) * d4Sample(tex86, i.texcoord13().xy).x;
        float mask2 = d4Sample(tex202, i.texcoord14().xy).x * mat(EmissiveMultiplier2);
        float mask = mat(EmissiveBlendMode) == 1.0 ? mask1 * mask2 : mask1 + mask2;
        float emMap = d4ActorEmissiveMap(i.texcoord13().zw, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord14().zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float metalMap = d4Sample(metal, i.texcoord11().xy).x;
        float metalness = metalMap - metalMap * blood;
        float wet = d4ActorWetness();
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        // Albedo: toward the emissive colour, then the blood's red, the flash, the vertex
        // colour, wetness and frost.
        float4 albedoMap = d4Sample(albedo, i.texcoord11().zw);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = float3(lerp(color.x, 0.0511219986, blood), color.y - blood * color.y, color.z - blood * color.z);
        color = hit.over(color);
        color = d4VertexColorTinted(color, i);
        color = d4Frosted(color * d4WetDarken(metalness, wet), frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float3 nvf = mul(nf, tbn);
        float glow = d4ActorRimGlow(normalize(nvf), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float roughWet = d4BloodiedRoughness(d4Sample(roughness, uv0).x, blood) * d4WetRoughness(metalness, wet);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp(d4DarkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), em + hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
