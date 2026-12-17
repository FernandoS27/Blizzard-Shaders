// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' lightning (`mount_opaque_lightning`): the mount surface whose lightning map
// (94) moves two bolts along its gradient, a sine falloff each; the bolts whiten the
// albedo and add to the emission, one of them read through a bump offset.

#include "prelude.slangh"

/// Pi as the graph has it, the move's lead, and the bump's parallax depth.
static const float kLightningPi = asfloat(0x40490FDCu);
static const float kLightningLead = 0.3;
static const float kLightningBumpDepth = 1.5;

struct MountLightningUvs
{
    float vertexMask;
    float2 metal, albedo, ao, normal, dyeMask, emissive, lightning;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), ao, normal);
        split(i.texcoord14(), dyeMask, emissive);
        lightning = i.texcoord15().xy;
    }
};

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask and the emissive
/// map in 14, the lightning map in 15.
public struct MountLightning<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountLightningUvs uv = MountLightningUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float2 uvLightning = uv.lightning;
        float vertexMask = uv.vertexMask;

        // The bolts: the map's gradient moved, a sine falloff each; the second leads by 0.3.
        float move = (1.0 - sampleMap(actor::lightningMap, uvLightning).z) + mat(LightningHorseMovement);
        // Pi one ulp high, as the game spells it.
        float pi = kLightningPi;
        float sine1 = abs(sin(saturate(move + kLightningLead) * pi));
        float sine2 = abs(sin(saturate(move) * pi));
        float falloff1 = saturate((0.5 / mat(LightningHorseFalloff1)) *
                                  (toSigned(mat(LightningHorseFalloff1)) + sine1));
        float falloff2 = saturate((0.5 / mat(LightningHorseFalloff2)) *
                                  (toSigned(mat(LightningHorseFalloff2)) + sine2));

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 n = float3(baseXy, baseZ);
        float3 viewNormal = mul(n, px.tbn);

        float3 tanView = tangentView(-px.viewPos, px.geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float2 uvBump = float2(((mat(BumpOffsetHeightRatio) * -kLightningBumpDepth) * tanView.x) * invLenView +
                               px.uv0.x,
                               ((mat(BumpOffsetHeightRatio) * kLightningBumpDepth) * tanView.y) * invLenView +
                                   px.uv0.y);
        float bolt2 = sampleMap(actor::lightningMap, uvLightning).y * mat(LightningHorseIntensity2);
        float bolt1 = (sampleMap(actor::lightningMap, uvBump).x * falloff1) * mat(LightningHorseIntensity1);
        float bolt = saturate(bolt1 + falloff2 * bolt2);

        float ao = sampleMap(ao, uv.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        float4 albedoBase = sampleMap(albedo, uv.albedo);
        float3 albedoMap = lerp(albedoBase.xyz, 1.0, bolt * falloff2);
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uv.dyeMask).x, albedoMap,
                                    sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float boltEmission = bolt1 + (bolt2 * 2.0) * falloff2;

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 color = dye.over(albedoMap);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), px.tbn);
        s.emission = actor::emitted(highlight,
                                    (mat(EmissiveTextureMultiplier) *
                                     ((emMap + mat(EmissiveAddMultiplier) * boltEmission) + mask)) *
                                    mat(EmissiveMultiplier) + glow);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(albedoBase.w, i);
        return s;
    }
};
