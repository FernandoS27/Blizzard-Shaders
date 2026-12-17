// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hollow_monster_opaque_pbr_vertAnim_noise_directional`: the hollow monster
// (graphs/actor/hero/hollow.slang) drawn with the noise vertex animation. Its
// interpolants from TEXCOORD10 on sit one register up, and it has no override colour
// or rim glow.

#include "prelude.slangh"

/// Where a hollow monster program reads its interpolants: the noise vertex animation and
/// the swipe put them in different registers.
public interface IHollowMonsterUvs
{
    static float vertexMask(Interpolants i);
    static float2 layerUv(Interpolants i);
    static float2 baseUv(Interpolants i);
    static float2 emissiveMaskUv(Interpolants i);
    static float2 emissiveUv(Interpolants i);
    static float2 metalUv(Interpolants i);
    static float2 albedoUv(Interpolants i);
}

/// What sets one hollow monster program apart: its UVs and its alpha.
public interface IHollowMonsterPolicy
{
    associatedtype Uvs : IHollowMonsterUvs;
    /// The alpha written (@p albedoAlpha the albedo map's).
    static float alpha(float albedoAlpha, actor::Pixel px);
}

/// The noise vertex animation's registers, one up from the hero's hollow monster.
public struct HollowNoiseUvs : IHollowMonsterUvs
{
    public static float vertexMask(Interpolants i) { return i.texcoord11().z; }
    public static float2 layerUv(Interpolants i) { return i.texcoord16().xy; }
    public static float2 baseUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord15().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord17().xy; }
    public static float2 metalUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord12().zw; }
}

/// The noise vertex animation: the albedo map's alpha.
public struct HollowNoise : IHollowMonsterPolicy
{
    public typealias Uvs = HollowNoiseUvs;
    public static float alpha(float albedoAlpha, actor::Pixel px) { return albedoAlpha; }
}

public struct HollowMonsterBody<P : IHollowMonsterPolicy> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = P.Uvs.vertexMask(i);

        actor::HollowLayer h = actor::hollow(px.uv0.xy, P.Uvs.layerUv(i), D4_MATTEX_HOLLOW_LAYER,
                                             D4_MATTEX_HOLLOW_ALBEDO);
        float m = h.amount;
        float2 uvBase = h.offset + P.Uvs.baseUv(i), uvBase0 = h.offset + px.uv0.xy;

        // Normal: the layer's over the base where it shows.
        float3 n = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                        unpackNormal(sampleMap(actor::hollowNormalMap, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, h.uv)).xy), m);
        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uvBase).x;

        actor::HitFlash hit = px.hit(viewNormal);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normal(n, px.objectPos);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(sampleMap(emissiveMaskMap, uvBase0).x, sampleMap(actor::hollowEmissiveMap, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, h.uv)).x, m);
        actor::Emissive em = actor::Emissive(mask, px, P.Uvs.emissiveMaskUv(i), P.Uvs.emissiveUv(i));

        actor::Blood blood = px.blood();
        float metalMap = lerp(sampleMap(metal, h.offset + P.Uvs.metalUv(i)).x,
                              sampleMap(actor::hollowMetalMap, matTexTransform(D4_MATTEX_HOLLOW_METAL, h.uv)).x, m);
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);

        // Albedo: the layered map, the skin colour where the material says so, toward the
        // emissive colour, then blood, the flash, wetness and frost.
        float4 albedoBase = sampleMap(albedo, h.offset + P.Uvs.albedoUv(i));
        float3 base = lerp(albedoBase.xyz, h.albedo.xyz, m);
        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = em.over(base);
        color = blood.albedo(color);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = frost.albedo(color * wet.darkening(metalness));
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = lerp(sampleMap(roughness, uvBase0).x,
                           sampleMap(actor::hollowRoughnessMap, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, h.uv)).x, m);
        float roughWet = blood.roughness(rough) * wet.smoothing(metalness);
        float emTerm = em.term();

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, px.tbn);
        s.emission = actor::emitted(highlight, blood.emissionScale() *
                                    (skin ? mat(EmissiveMin) * (1.0 - emTerm) + emTerm : emTerm) + hit.emission());
        s.visible = fadeKept(i);
        s.alpha = P.alpha(albedoBase.w, px);
        return s;
    }
};

public typealias HollowMonsterNoise = HollowMonsterBody<HollowNoise>;
