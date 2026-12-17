// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' VFX layer (`hero_opaque_vfxLayer_vertAnim_noise_directional`): the
// standard hero surface, its emission and fresnel lift replaced by an effect laid
// over it, two scrolling noises through a colour gradient or map, masked by a
// shape and distorted.

#include "prelude.slangh"

/// What the layer's alpha test compares: the albedo's alpha, or the layer's shape and noises.
/// `layerUnderDye`: the layer's colour lies on the albedo under the dye, not over it (its
/// detail normal and roughness then sum in another order too).
public interface IHeroVfxAlpha
{
    static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, Interpolants i);
    static bool layerUnderDye();
}

namespace diablo4::actor
{
/// The noises' alpha, lifted to white and contrasted, leaning to the emission's by
/// the fresnel influence.
float heroVfxNoiseAlpha(float emNoise, float noise1, float noise2)
{
    float alpha1 = mat(Noise1AlphaMultiply) * noise1, alpha2 = mat(Noise2AlphaMultiply) * noise2;
    float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - alpha1) + alpha1,
                      mat(Noise2AlphaLerpToWhite) * (1.0 - alpha2) + alpha2);
    float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
    return (emNoise - noise) * mat(FresnelAlphaInfluence) + noise;
}
} // namespace diablo4::actor

/// The albedo's alpha, times the noises' under the shape, through a hero dissolve.
public struct HeroVfxAlphaOf<D : IHeroDissolve> : IHeroVfxAlpha
{
    public static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, Interpolants i)
    {
        float layer = actor::heroVfxNoiseAlpha(emNoise, noise1, noise2) * albedoAlpha;
        return D.alpha((layer - albedoAlpha) * mask + albedoAlpha, actor::boundsAngle(ObjectLayout.objectPos(i)),
                       i);
    }
    public static bool layerUnderDye() { return false; }
};

/// `_ditherBlur`: the noises' alpha over the albedo's under the shape; every other
/// pixel, in a checker.
public struct HeroVfxAlphaDitherBlur : IHeroVfxAlpha
{
    public static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, Interpolants i)
    {
        float layer = actor::heroVfxNoiseAlpha(emNoise, noise1, noise2);
        float base = mat(ChrVfxLayerAlphaLerp) * (albedoAlpha - 1.0) + 1.0;
        return ((layer - base) * mask + base) * MountOpacityChecker.alpha(albedoAlpha, i);
    }
    public static bool layerUnderDye() { return true; }
};

public struct HeroVfxLayer<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return HeroVfxLayerWith<HeroVfxAlphaOf<D>>.evaluate(i); }
};

struct HeroVfxLayerWithUvs
{
    float vertexMask;
    float2 metal, albedo, normal, ao, detail1, detail2, dyeMask, detail3;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, albedo);
        normal = i.texcoord13().xy;
        ao = i.texcoord16().zw;
        split(i.texcoord17(), detail1, detail2);
        split(i.texcoord18(), dyeMask, detail3);
    }
};

/// Metal and albedo in TEXCOORD12, the normal in 13's xy, AO in 16's zw; detail sets 1
/// and 2 in 17, the dye mask and set 3 in 18.
public struct HeroVfxLayerWith<A : IHeroVfxAlpha> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroVfxLayerWithUvs uv = HeroVfxLayerWithUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvNormal = uv.normal, uvAo = uv.ao;
        float vertexMask = uv.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it (the second
        // stepwise too where the layer goes under the dye).
        float3 baseN = unpackNormal(sampleMap(normal, uvNormal).xy);
        float3 n = A.layerUnderDye() ? sets.laidStepwise(baseN) : sets.laidLastStepwise(baseN);

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uvAo).x;

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(px.uv0, px.objectPos);
        float mask = layer.mask, noise1 = layer.noise1, noise2 = layer.noise2;
        float3 layerColor = layer.color;
        float colorWeight = layer.colorWeight;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float3 under = A.layerUnderDye() ? lerp(albedoMap, layerColor, colorWeight) : albedoMap;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, under, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the layer's noise through its map, over the emissive mask.
        float emWeight = layer.emWeight, emNoise = layer.emNoise;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * emNoise) * layer.emissiveMap();
        float emTerm = lerp(sampleMap(emissiveMaskMap, uvEm).x * mat(ChrVfxLayerEmissiveTextureMultiplier), layerEm,
                            emWeight);

        float roughDetail = A.layerUnderDye() ?
                            saturate(((sets.rough1() + sets.rough2()) + dye.roughness) + sets.rough3())
                                              : sets.roughnessMount(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = dye.over(under);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float3 color = A.layerUnderDye() ? base : lerp(base, layerColor, colorWeight);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        actor::Rim rim = actor::Rim(actor::rimGlow(nvFrostedUnit, height));
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.albedo = rim.over(lit);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, blood.emissionScale() * emTerm + hit.emission()) + rim.glow;
        s.visible = fadeKept(i);
        s.alpha = A.alpha(sampleMap(albedo, uv.albedo).w, mask, emNoise, noise1, noise2, i);
        return s;
    }
};
