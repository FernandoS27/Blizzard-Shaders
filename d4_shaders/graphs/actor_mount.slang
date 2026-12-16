// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' surface (`mount_opaque`, its alpha test, the vertex-animated rig and
// the dithered blur): the hero's detail normals and dyes, frost, wetness and the
// death darkening; no hit flash and no blood.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// What a mount's alpha test compares.
public interface IMountOpacity
{
    static float alpha(float albedoAlpha, D4Interpolants i);
}

public struct MountOpacityAlbedo : IMountOpacity
{
    public static float alpha(float albedoAlpha, D4Interpolants i) { return albedoAlpha; }
};

/// `_ditherBlur`: every other pixel, in a checker.
public struct MountOpacityChecker : IMountOpacity
{
    public static float alpha(float albedoAlpha, D4Interpolants i)
    {
        float2 pixel = i.position().xy;
        return float(float((uint(pixel.y) + uint(pixel.x)) & 1u) < 0.100000001);
    }
};

/// Where a mount's emissive map (xy) and emissive colour map (zw) sit.
public interface IMountEmissiveUvs
{
    static float4 uvs(D4Interpolants i);
}

/// Both in TEXCOORD16.
public struct MountEmissiveUvs16 : IMountEmissiveUvs
{
    public static float4 uvs(D4Interpolants i) { return i.texcoord16(); }
};

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, the detail maps in 14 and
/// 15's xy, the dye mask in 15's zw, the emissive maps where @p E says.
public struct MountLayout<E : IMountEmissiveUvs> : IHeroVariant
{
    public override static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public override static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord12().zw, i.texcoord13().zw); }
    public override static float4 emissiveUvs(D4Interpolants i) { return E.uvs(i); }
};

public struct MountOpaque<O : IMountOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        return MountSurface<O, MountLayout<MountEmissiveUvs16>, HeroFinishNone>.evaluate(i);
    }
};

/// The mount's surface, laid out as @p L says (the hero's variants), finished by @p X.
public struct MountSurface<O : IMountOpacity, L : IHeroVariant, X : IHeroFinish> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i) { return MountSurfaceE<O, L, X, HeroEmissiveMapped>.evaluate(i); }
};

/// The mount's surface, its emissive colour and fresnel inverse as @p E says.
public struct MountSurfaceE<O : IMountOpacity, L : IHeroVariant, X : IHeroFinish, E : IHeroEmissive> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The dye: as the hero's.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : d4Sample(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, L.emissiveMaskUv(uv0, i)).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.xy).x * d4InvertBy(emFresnel, E.inverse());
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? E.color(uvE.zw, obj, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = L.dye(albedoMap, dye);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off; the mounts hold
        // it on row 59's x.
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughDetail * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         E.term(mask, emMap, uvE) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(d4Sample(albedo, uvA.zw).w, i);
        float3 nvFrost = mul(nFrost, tbn);
        HeroFinishIn finishIn;
        finishIn.v = v;
        finishIn.nvf = nvFrost;
        finishIn.nfin = normalize(nvFrost);
        finishIn.g = g;
        finishIn.dyeMaskUv = uvD.zw;
        X.finish(s, s.albedo, finishIn, i);
        return s;
    }
};
