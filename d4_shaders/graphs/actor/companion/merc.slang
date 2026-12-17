// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mercenaries' surface (`merc_opaque`, `merc_opaque_cloth`): the mount's maps and
// detail normals, undyed, under the hero's character fresnel, blood and hit flash; the
// cloth's with the hero cloth's fuzzy sheen and a flow map's anisotropy.

#include "prelude.slangh"

/// Where a mercenary program's emissive maps sit, and its albedo's last step.
public interface IMercFinish
{
    /// The emissive map's UV (xy) and the emissive colour map's (zw).
    static float4 emissiveUvs(Interpolants i);
    /// The albedo from @p overlaid, the lit colour under the rim's override colour.
    static float3 albedo(float3 overlaid, float3 viewDir, float3 unitViewNormal, float metal, float2 uv0);
}

struct MercFinishPlainUvs
{
    float2 emissive, emissiveColor;
    [ForceInline] __init(Interpolants i) { split(i.texcoord16(), emissive, emissiveColor); }
};

/// `merc_opaque`: the emissive maps in TEXCOORD16; the albedo as it is.
public struct MercFinishPlain : IMercFinish
{
    public static float4 emissiveUvs(Interpolants i)
    {
        MercFinishPlainUvs uv = MercFinishPlainUvs(i);
        return float4(uv.emissive, uv.emissiveColor);
    }
    public static float3 albedo(float3 overlaid, float3 viewDir, float3 unitViewNormal, float metal, float2 uv0)
    {
        return overlaid;
    }
};

struct MercFinishClothUvs
{
    float2 emissive, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        emissive = i.texcoord16().zw;
        emissiveColor = i.texcoord17().xy;
    }
};

/// `merc_opaque_cloth`: the emissive maps in TEXCOORD16's zw and 17's xy (the flow map
/// takes 16's xy); the cloth's sheen where the cloth mask and the metal leave it.
public struct MercFinishCloth : IMercFinish
{
    public static float4 emissiveUvs(Interpolants i)
    {
        MercFinishClothUvs uv = MercFinishClothUvs(i);
        return float4(uv.emissive, uv.emissiveColor);
    }
    public static float3 albedo(float3 overlaid, float3 viewDir, float3 unitViewNormal, float metal, float2 uv0)
    {
        float3 fuzzy = actor::clothFuzz(overlaid, viewDir, unitViewNormal, mat(FuzzyShadingEffect),
                                        mat(FuzzyShadingPower));
        return lerp(fuzzy, overlaid, saturate((metal + 1.0) - sampleMap(actor::clothMaskMap, uv0).x));
    }
};

struct MercUvs
{
    float vertexMask;
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        split(i.texcoord14(), detail1, detail2);
        split(i.texcoord15(), detail3, dyeMask);
    }
};

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, the detail maps in 14 and
/// 15's xy, the dye mask (which picks the detail set alone) in 15's zw, the emissive maps
/// where the finish says. The override colour lands on the rim twice: by the mapped
/// normal's glow before the fresnel, that glow dimmed by the blood with the emission, and
/// last by the frosted normal's.
public struct Merc<F : IMercFinish> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MercUvs uv = MercUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 uvE = F.emissiveUvs(i);
        float vertexMask = uv.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));
        float height = actor::boundsHeight(px.objectPos);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float twoSided = mat(FresnelDoubleSided);
        actor::Emissive em = actor::Emissive(mask, px, uvE.xy, uvE.zw);

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;

        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 color = em.over(albedoMap.xyz);
        color = lerp(color, over.xyz, over.w * glowBefore);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        actor::Blood blood = px.blood();
        color = blood.albedo(color);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        actor::HitFlash hit = px.hit(viewNormal);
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
        s.albedo = F.albedo(lerp(lit, over.xyz, over.w * glow), px.viewDir, nvFrostedUnit, s.metal, px.uv0.xy);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, (em.term() + glowBefore) * blood.emissionScale() + hit.emission()) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};

public typealias MercOpaque = Merc<MercFinishPlain>;

struct MercClothUvs
{
    float2 flow;
    [ForceInline] __init(Interpolants i) { flow = i.texcoord16().xy; }
};

/// The mercenary cloth's surface, and its flow map in TEXCOORD16's xy.
public struct MercCloth : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        MercClothUvs uv = MercClothUvs(i);
        float2 flowXy = toSigned(sampleMap(flowMap, uv.flow).xy);
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i) { return Merc<MercFinishCloth>.evaluate(i); }
};
