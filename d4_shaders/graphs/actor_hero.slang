// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' standard surface (`hero_opaque` and its alpha-test and vertex
// animation variants).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The druid's shapeshift dissolve, which the alpha carries (CBActor 62).
public interface IHeroDissolve
{
    static float alpha(float albedoAlpha, float angle, Interpolants i);
}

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
        float form = 0.0;
        if (mat(OverrideDruidForm) == DruidForm.Shapeshift)
        {
            float4 dissolve = actor::dissolve();
            float2 uv = float2(angle, (1.5 - actor::boundsAt(i.texcoord7(), 2)) - dissolve.y * 1.5);
            float4 ramp = sampleMapWith(tex160, dissolveSampler, uv);
            float noise = sampleMap(tex161, float2(i.texcoord8().x * 4.0, i.texcoord8().y * 0.5)).x;
            form = saturate(floor(ramp.y * 2.0 * (dissolve.x == 0.0 ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
        }
        else if (mat(OverrideDruidForm) == DruidForm.Shown)
        {
            form = 1.0;
        }
        float alpha = saturate(form * albedoAlpha);
        portableClip(alpha - kAlphaCutoff);
        return alpha;
    }
};

/// Where a hero variant's UV sets sit, and what its packed dye texture's blue is.
public interface IHeroVariant
{
    /// Metal (xy) and albedo (zw); AO (xy) and the normal (zw).
    static float4 baseUvs(Interpolants i) { return i.texcoord12(); }
    static float4 aoNormalUvs(Interpolants i) { return i.texcoord13(); }
    /// The emissive mask's UV, from the first two sets (@p uv0).
    static float2 emissiveMaskUv(float4 uv0, Interpolants i) { return mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy; }
    /// The vertex colour's mask the frost reads.
    static float frostMask(Interpolants i) { return i.texcoord11().z; }
    /// The detail sets' UVs (1 in xy, 2 in zw; 3 in the second's xy, the dye mask in its zw).
    static float4 detailUvs(Interpolants i) { return i.texcoord14(); }
    static float4 detailUvs2(Interpolants i) { return i.texcoord15(); }
    /// The emissive map's UV (xy) and the emissive colour map's (zw).
    static float4 emissiveUvs(Interpolants i) { return i.texcoord16(); }
    static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    /// The albedo under a dye: the packed texture's green is the dye's opacity.
    static float3 dye(float3 albedo, actor::Dye dyed) { return dyed.over(albedo); }
}

public struct HeroStandard : IHeroVariant
{
};

/// `_vertanim_vrig_directional`: the packed texture carries no metal, and a dye covers.
public struct HeroVrig : IHeroVariant
{
    public override static float packedMetal(float4 dyeTex) { return 0.0; }
    public override static float3 dye(float3 albedo, actor::Dye dyed) { return dyed.color; }
};

/// `_vertAnim_noise_directional`: the vertex noise takes TEXCOORD14's and 15's xy, so
/// the detail sets move up a set.
public struct HeroNoise : IHeroVariant
{
    public override static float4 detailUvs(Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().zw); }
    public override static float4 detailUvs2(Interpolants i) { return i.texcoord16(); }
    public override static float4 emissiveUvs(Interpolants i) { return i.texcoord17(); }
};

/// Detail normals by the dye mask's channel, blood, frost, wetness, the hit
/// flash and the highlight over a dyed albedo; emission by mask, fresnel and an
/// emissive colour map.
public struct HeroOpaque<D : IHeroDissolve, L : IHeroVariant> : actor::IGraph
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
        float3 n = sets.laidLastStepwise(unpackNormal(sampleMap(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uvA.zw).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(uv0, i);
        float emMask = sampleMap(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);
        float4 over = actor::overrideColor();

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                             blood.emissionScale() +
                         hit.emission()) / readExposure(tex151, exposureSampler) + glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uvA.zw).w, actor::boundsAngle(objectPos), i);
        return s;
    }
};
