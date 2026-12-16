// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' surface (`mount_opaque`, its alpha test, the vertex-animated rig and
// the dithered blur): the hero's detail normals and dyes, frost, wetness and the
// death darkening; no hit flash and no blood.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// What a mount's alpha test compares.
public interface IMountOpacity
{
    static float alpha(float albedoAlpha, Interpolants i);
}

public struct MountOpacityAlbedo : IMountOpacity
{
    public static float alpha(float albedoAlpha, Interpolants i) { return albedoAlpha; }
};

/// `_ditherBlur`: every other pixel, in a checker.
public struct MountOpacityChecker : IMountOpacity
{
    public static float alpha(float albedoAlpha, Interpolants i)
    {
        float2 pixel = i.position().xy;
        return float(float((uint(pixel.y) + uint(pixel.x)) & 1u) < 0.100000001);
    }
};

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
    public override static float4 baseUvs(Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public override static float4 aoNormalUvs(Interpolants i) { return float4(i.texcoord12().zw, i.texcoord13().zw); }
    public override static float4 emissiveUvs(Interpolants i) { return E.uvs(i); }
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
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, uvA.zw).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : sampleMap(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, L.emissiveMaskUv(uv0, i)).x;
        float emFresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = sampleMap(tex201, uvE.xy).x * invertBy(emFresnel, E.inverse());
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? E.color(uvE.zw, objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = L.dye(albedoMap, dye);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off; the mounts hold
        // it on row 59's x.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         E.term(mask, emMap, uvE) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uvA.zw).w, i);
        float3 nvFrost = mul(nFrost, tbn);
        HeroFinishIn finishIn;
        finishIn.viewVec = viewVec;
        finishIn.viewNormal = nvFrost;
        finishIn.unitViewNormal = normalize(nvFrost);
        finishIn.geomNormal = geomNormal;
        finishIn.dyeMaskUv = uvD.zw;
        X.finish(s, s.albedo, finishIn, i);
        return s;
    }
};
