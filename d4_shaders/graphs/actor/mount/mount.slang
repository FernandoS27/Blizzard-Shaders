// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' surface (`mount_opaque`, its alpha test, the vertex-animated rig and
// the dithered blur): the hero's detail normals and dyes, frost, wetness and the
// death darkening; no hit flash and no blood.

#include "prelude.slangh"

/// Where a mount's emissive map (xy) and emissive colour map (zw) sit.
public interface IMountEmissiveUvs
{
    static float4 uvs(Interpolants i);
}

/// Both in TEXCOORD16.
public struct MountEmissiveUvs16 : IMountEmissiveUvs
{
    public static float4 uvs(Interpolants i) { return i.texcoord16(); }
};

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, the detail maps in 14 and
/// 15's xy, the dye mask in 15's zw, the emissive maps where @p E says.
public struct MountLayout<E : IMountEmissiveUvs> : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        split(i.texcoord12(), uv.maps.metal, uv.maps.ao);
        split(i.texcoord13(), uv.maps.albedo, uv.maps.normal);
        split(E.uvs(i), uv.maps.emissive, uv.maps.emissiveColor);
        return uv;
    }
};

public struct MountOpaque<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        return MountSurface<O, MountLayout<MountEmissiveUvs16>, HeroFinishNone>.evaluate(i);
    }
};

/// The mount's surface, laid out as @p L says (the hero's variants), finished by @p X.
public struct MountSurface<O : IMountOpacity, L : IHeroVariant, X : IHeroFinish> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return MountSurfaceE<O, L, X, HeroEmissiveMapped>.evaluate(i); }
};

/// The mount's surface, its emissive colour and fresnel inverse as @p E says.
public struct MountSurfaceE<O : IMountOpacity, L : IHeroVariant, X : IHeroFinish, E : IHeroEmissive> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        HeroUvs uv = L.uvs(i);
        float vertexMask = uv.frostMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.maps.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? L.packedMetal(dye.tex) : sampleMap(metal, uv.maps.metal).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, L.emissiveMaskUv(px.uv0, uv)).x;
        float emFresnel = actor::fresnel(px.gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                         mat(FresnelSlopeEmissive));
        float emMap = sampleMap(actor::emissiveTextureMap, uv.maps.emissive).x * invertBy(emFresnel, E.inverse());
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? E.color(uv.maps.emissiveColor, px.objectPos, i) :
                         mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = L.dye(albedoMap, dye);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off; the mounts hold
        // it on row 59's x.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, E.term(mask, emMap, uv.maps.emissive) + glow);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.maps.albedo).w, i);
        float3 nvFrost = mul(nFrost, px.tbn);
        HeroFinishIn finishIn;
        finishIn.viewVec = px.viewVec;
        finishIn.viewNormal = nvFrost;
        finishIn.unitViewNormal = normalize(nvFrost);
        finishIn.geomNormal = px.geomNormal;
        finishIn.dyeMaskUv = uv.dyeMask;
        X.finish(s, s.albedo, finishIn, i);
        return s;
    }
};
