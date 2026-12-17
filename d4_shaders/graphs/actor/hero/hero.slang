// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' standard surface (`hero_opaque` and its alpha-test and vertex
// animation variants).

#include "prelude.slangh"
public struct HeroDissolveOff : IHeroDissolve
{
    public static float alpha(float albedoAlpha, float angle, Interpolants i) { return albedoAlpha; }
};

/// "Override Druid Form": 0 dissolves by the two dissolve maps along the bounds'
/// height, 1 shows the form, else hides it; under a quarter is cut.
public struct HeroDissolveDruid : IHeroDissolve
{
    public static float alpha(float albedoAlpha, float angle, Interpolants i)
    {
        float form = actor::druidForm(actor::heroShapeshiftRampMap, actor::heroShapeshiftNoiseMap, angle, i);
        float alpha = saturate(form * albedoAlpha);
        portableClip(alpha - kAlphaCutoff);
        return alpha;
    }
};

public struct HeroStandard : IHeroVariant
{
};

/// `_vertanim_vrig_directional`: the packed texture carries no metal, and a dye covers.
public struct HeroVrig : IHeroVariant
{
    public override static float packedMetal(float4 dyeTex) { return 0.0; }
    public override static float3 dye(float3 albedo, actor::Dye dyed) { return dyed.color; }
};

/// HeroNoise's places.
struct HeroNoiseUvs
{
    [ForceInline] static HeroUvs read(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.detail1 = i.texcoord14().zw;
        uv.detail2 = i.texcoord15().zw;
        split(i.texcoord16(), uv.detail3, uv.dyeMask);
        split(i.texcoord17(), uv.maps.emissive, uv.maps.emissiveColor);
        return uv;
    }
};

/// `_vertAnim_noise_directional`: the vertex noise takes TEXCOORD14's and 15's xy, so
/// the detail sets move up a set.
public struct HeroNoise : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i) { return HeroNoiseUvs.read(i); }
};

/// What a hero program adds to the shared body: the cloth's override colour before the
/// hit flash and its albedo's sheen.
public interface IHeroBodyKind
{
    /// The colour before the hit flash, @p glowBefore the mapped normal's rim glow.
    static float3 beforeFlash(float3 color, float4 over, float glowBefore);
    /// The albedo from @p overlaid, the lit colour under the rim's override colour.
    static float3 albedo(float3 overlaid, float3 viewDir, float3 unitViewNormal, float tangentZ, float metal, float2 uv0);
    /// The emission before the highlight's and the rim's, from the emissive maps' (@p emissive),
    /// the hit flash's (@p flash) and the mapped normal's rim glow.
    static float emission(float emissive, float flash, float glowBefore);
}

/// `hero_opaque`: the override colour on the rim once, the albedo as it is.
public struct HeroBodyOpaque : IHeroBodyKind
{
    public static float3 beforeFlash(float3 color, float4 over, float glowBefore) { return color; }
    public static float3 albedo(float3 overlaid, float3 viewDir, float3 unitViewNormal, float tangentZ, float metal, float2 uv0)
    {
        return overlaid;
    }
    public static float emission(float emissive, float flash, float glowBefore) { return emissive + flash; }
};

/// Detail normals by the dye mask's channel, blood, frost, wetness, the hit
/// flash and the highlight over a dyed albedo; emission by mask, fresnel and an
/// emissive colour map; the override colour on the rim, and what the kind adds.
public struct HeroBody<D : IHeroDissolve, L : IHeroVariant, K : IHeroBodyKind> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        HeroUvs uv = L.uvs(i);
        float vertexMask = uv.frostMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidLastStepwise(unpackNormal(sampleMap(normal, uv.maps.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(px.uv0, uv);
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        actor::Emissive em = actor::Emissive(mask, px, uv.maps.emissive, uv.maps.emissiveColor);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = em.over(base);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? L.packedMetal(dye.tex) : sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = K.beforeFlash(color, over, glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.albedo = K.albedo(lerp(lit, over.xyz, over.w * glow), px.viewDir, nvFrostedUnit, nFrosted.z, s.metal, px.uv0.xy);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, K.emission(em.term() * blood.emissionScale(), hit.emission(), glowBefore)) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uv.maps.albedo).w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};

public typealias HeroOpaque<D : IHeroDissolve, L : IHeroVariant> = HeroBody<D, L, HeroBodyOpaque>;
