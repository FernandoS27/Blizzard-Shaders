// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_pbr_celetial_ditherBlur`: the mount surface with a night sky in it.
// Constellations and a nebula, parallaxed by the view in tangent space and the nebula
// distorted around the actor's centre on screen, and twinkling stars brighten the
// albedo; the sky glows by a fresnel and lays the emissive colour.

#include "prelude.slangh"
__include "graphs/actor/mount/holo";

/// The constellations' and the nebula's parallax depth.
static const float kCelestialParallaxDepth = 1.5;

/// Metal and AO in TEXCOORD11, albedo and the normal in 12, the detail maps in 13 and
/// 14's zw, the dye mask in 15's xy, the emissive map in 16's zw and its colour in 17's xy.
public struct MountCelestialLayout : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.frostMask = i.texcoord10().z;
        split(i.texcoord11(), uv.maps.metal, uv.maps.ao);
        split(i.texcoord12(), uv.maps.albedo, uv.maps.normal);
        split(i.texcoord13(), uv.detail1, uv.detail2);
        uv.detail3 = i.texcoord14().zw;
        uv.dyeMask = i.texcoord15().xy;
        uv.maps.emissive = i.texcoord16().zw;
        uv.maps.emissiveColor = i.texcoord17().xy;
        return uv;
    }
    public override static float2 emissiveMaskUv(float4 uv0, HeroUvs uv) { return uv0.xy; }
};

struct MountCelestialUvs
{
    float2 skyMask, starMask, center;
    float depth;
    [ForceInline] __init(Interpolants i)
    {
        skyMask = i.texcoord15().zw;
        starMask = i.texcoord17().zw;
        center = i.texcoord18().xy;
        depth = i.texcoord18().w;
    }
};

public struct MountCelestial : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountCelestialUvs uvs = MountCelestialUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        HeroUvs uv = MountCelestialLayout.uvs(i);
        float vertexMask = uv.frostMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        float2 baseXy = toSigned(sampleMap(normal, uv.maps.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 n = sets.laid(float3(baseXy, baseZ));

        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(n, tbn);

        // The sky's UVs: around the actor's centre on screen (TEXCOORD18), the nebula's
        // distorted; both parallaxed by the tangent-space view where the sky mask allows.
        float radius = length(actor::boundsMin().xyz - actor::boundsMax().xyz) * 0.5;
        float2 centred = (px.viewPos.xy - uvs.center) / radius + float2(0.5, -0.5);
        float2 distort = sampleMap(actor::distortionMap, matTexTransform(D4_MATTEX_SKY_DISTORTION, centred)).xy;
        float depth = saturate(uvs.depth) * (1.0 - sampleMap(actor::skyMaskMap, uvs.skyMask).x);
        float3 vdRaw = -px.viewPos;
        float3 tanView = tangentView(vdRaw, px.geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float constOffset = mat(CelestialConstellationBumpOffset) * depth,
                            nebulaOffset = mat(CelestialNebularBumpOffset) * depth;
        float2 uvConst = float2(((constOffset * -kCelestialParallaxDepth) * tanView.x) * invLenView + px.uv0.x,
                                ((constOffset * kCelestialParallaxDepth) * tanView.y) * invLenView + px.uv0.y);
        float2 uvNebula = matTexTransform(D4_MATTEX_NEBULA, mat(UVDistortionColorStrength) * distort + centred) +
                          float2(((nebulaOffset * -kCelestialParallaxDepth) * tanView.x) * invLenView,
                                 ((nebulaOffset * kCelestialParallaxDepth) * tanView.y) * invLenView);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The sky's fresnel, on the base normal leant toward the vertex normal.
        float fresnel = powExp2(1.0 - actor::holoFacing(px.viewVec, mul(float3(baseXy, baseZ), tbn), px.geomNormal),
                                mat(FresnelPower)) * (1.0 - mat(FresnelBias)) + mat(FresnelBias);
        float skyFresnel = mat(FresnelStrength) * invertBy(fresnel, asSwitch(mat(FresnelInverse)));
        float3 stars = sampleMap(actor::starMap, uv.maps.emissive).xyz * sampleMap(actor::starMaskMap, uvs.starMask).x;
        float3 constellation = sampleMap(actor::constellationMap, uvConst).xyz;
        float nebula = sampleMap(emissiveMaskMap, uvNebula).x;

        float4 albedoTex = sampleMap(albedo, uv.maps.albedo);
        float3 albedoMap = ((albedoTex.xyz + mat(CelestialConstellationColorIntensity) * constellation) +
                            albedoTex.xyz * nebula) +
                           mat(CelestialStarColorIntensity) * stars;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? MountCelestialLayout.packedMetal(dye.tex) :
                          sampleMap(metal, uv.maps.metal).x;

        // Emission: the sky's glow by its fresnel is the mask.
        float skyGlow = (mat(CelestialNebularEmissiveMultiplier) * nebula +
                         mat(CelestialConstellationEmissiveMultiplier) * constellation.x) +
                        mat(CelestialStarEmissiveIntensity) * stars.x;
        float mask = (skyFresnel * skyGlow) * mat(CelestialFresnelEmissiveMultiplier);
        actor::Emissive em = actor::Emissive(mask, px, uv.maps.emissive, uv.maps.emissiveColor);

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = MountCelestialLayout.dye(albedoMap, dye);
        float3 color = em.over(base);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = actor::emitted(highlight, em.term() + glow);
        s.visible = fadeKept(i);
        // Every other pixel in a checker, the albedo's alpha by its influence.
        s.alpha = (mat(AlphaTextureInfluence) * (albedoTex.w - 1.0) + 1.0) * MountOpacityChecker.alpha(albedoTex.w, i);
        return s;
    }
};
