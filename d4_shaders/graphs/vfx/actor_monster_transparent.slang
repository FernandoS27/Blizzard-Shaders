// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_transparent` (V5 round 5, fork T1): the monsters' surface drawn forward, in the order
// the dissolve lays it (graphs/actor/monster/opaque.slang's MonsterDissolveSurface) with no
// emissive maps and no wetness: blood, the override colour on the rim, the hit flash, the vertex
// colour, frost and the death darkening. Lit by the simple light with its metal and AO
// (nodes/vfx/simple_occluded.slang), its point shadows at the fine bias; then the fog volumes;
// its alpha the albedo map's by Alpha Brightness Global. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

/// Metal and AO in TEXCOORD12, albedo and the normal in 13.
public struct MonsterLayoutForward : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.ao);
        split(i.texcoord13(), u.maps.albedo, u.maps.normal);
        return u;
    }
};

/// The transparent monster, its back faces' normal turned by @p F.
public struct VfxMonsterTransparent<F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutForward.uvs(i);
        actor::Pixel px = actor::Pixel(i);

        float2 raw = sampleMap(normal, uv.maps.normal).xy * 2.0;
        float2 baseXy = raw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);
        actor::HitFlash hit = px.hit(viewNormal);
        actor::Blood blood = px.blood();
        float occlusion = sampleMap(ao, uv.maps.ao).x;
        actor::Frost frost = actor::Frost(MonsterFrontPlain.frost(
            actor::frostCover(MonsterFrontPlain.vertexMask(i), occlusion, px.objectPos, px.uv0.xy), uv));
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), actor::boundsHeight(px.objectPos)));
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = rim.over(blood.albedo(base.xyz));
        color = frost.albedo(actor::vertexColorTinted(hit.over(color), i));
        float3 highlight = actor::highlight(px.gDotV);
        float emission = actor::emitted(highlight, (hit.proximity * hit.boosted + rim.glow) +
                                                   MonsterFrontPlain.mask(i) * blood.emissionScale());

        float3 P = i.viewPosition();
        float3 N = F.turn(normalize(mul(frost.normalFromRaw(raw, baseXy, baseZ, px.objectPos), px.tbn)), i);
        float3 lit = simplelight::shadeOccluded(P, N, saturate(actor::darkenAndHighlight(color, death, highlight)),
                                                saturate(frost.metal(metalness)), emission,
                                                saturate(mat(AOMultiplier) * occlusion), simplelight::shadowsFine(P));
        // The fog volumes read through the pass's first sampler, their far depth the exposure's.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                             passSampler1, exposureSampler),
                      mat(AlphaBrightnessGlobal) * base.w);
    }
};
