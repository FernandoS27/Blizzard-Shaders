// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_pbr_celetial_ditherBlur`: the mount surface with a night sky in it.
// Constellations and a nebula, parallaxed by the view in tangent space and the nebula
// distorted around the actor's centre on screen, and twinkling stars brighten the
// albedo; the sky glows by a fresnel and lays the emissive colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
// The CBMatTex rows of the distortion's and the nebula's transforms.
#ifndef D4_MATTEX_SKY_DISTORTION
#define D4_MATTEX_SKY_DISTORTION 0
#endif
#ifndef D4_MATTEX_NEBULA
#define D4_MATTEX_NEBULA 0
#endif

/// Metal and AO in TEXCOORD11, albedo and the normal in 12, the detail maps in 13 and
/// 14's zw, the dye mask in 15's xy, the emissive map in 16's zw and its colour in 17's xy.
public struct MountCelestialLayout : IHeroVariant
{
    public override static float4 baseUvs(Interpolants i) { return float4(i.texcoord11().xy, i.texcoord12().xy); }
    public override static float4 aoNormalUvs(Interpolants i) { return float4(i.texcoord11().zw, i.texcoord12().zw); }
    public override static float2 emissiveMaskUv(float4 uv0, Interpolants i) { return uv0.xy; }
    public override static float frostMask(Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

public struct MountCelestial : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = MountCelestialLayout.baseUvs(i), uvB = MountCelestialLayout.aoNormalUvs(i);
        float4 uvC = MountCelestialLayout.detailUvs(i), uvD = MountCelestialLayout.detailUvs2(i);
        float4 uvE = MountCelestialLayout.emissiveUvs(i);
        float vertexMask = MountCelestialLayout.frostMask(i);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        float2 baseXy = sampleMap(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3 n = sets.laid(float3(baseXy, baseZ));

        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(n, tbn);

        // The sky's UVs: around the actor's centre on screen (TEXCOORD18), the nebula's
        // distorted; both parallaxed by the tangent-space view where the sky mask allows.
        float radius = length(actor::boundsMin().xyz - actor::boundsMax().xyz) * 0.5;
        float2 centred = (viewPos.xy - i.texcoord18().xy) / radius + float2(0.5, -0.5);
        float2 distort = sampleMap(tex105, matTexTransform(D4_MATTEX_SKY_DISTORTION, centred)).xy;
        float depth = saturate(i.texcoord18().w) * (1.0 - sampleMap(tex87, i.texcoord15().zw).x);
        float3 vdRaw = -viewPos;
        float3 tanView = tangentView(vdRaw, geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float constOffset = mat(CelestialConstellationBumpOffset) * depth, nebulaOffset = mat(CelestialNebularBumpOffset) * depth;
        float2 uvConst = float2(((constOffset * -1.5) * tanView.x) * invLenView + uv0.x,
                                ((constOffset * 1.5) * tanView.y) * invLenView + uv0.y);
        float2 uvNebula = matTexTransform(D4_MATTEX_NEBULA, mat(UVDistortionColorStrength) * distort + centred) +
                          float2(((nebulaOffset * -1.5) * tanView.x) * invLenView,
                                 ((nebulaOffset * 1.5) * tanView.y) * invLenView);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The sky's fresnel, on the base normal leant toward the vertex normal.
        float fresnel = powExp2(1.0 - actor::holoFacing(viewVec, mul(float3(baseXy, baseZ), tbn), geomNormal), mat(FresnelPower)) *
                         (1.0 - mat(FresnelBias)) + mat(FresnelBias);
        float skyFresnel = mat(FresnelStrength) * invertBy(fresnel, asSwitch(mat(FresnelInverse)));
        float3 stars = sampleMap(tex201, uvE.xy).xyz * sampleMap(tex108, i.texcoord17().zw).x;
        float3 constellation = sampleMap(tex13, uvConst).xyz;
        float nebula = sampleMap(tex86, uvNebula).x;

        float4 albedoTex = sampleMap(albedo, uvA.zw);
        float3 albedoMap = ((albedoTex.xyz + mat(CelestialConstellationColorIntensity) * constellation) + albedoTex.xyz * nebula) +
                           mat(CelestialStarColorIntensity) * stars;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? MountCelestialLayout.packedMetal(dye.tex) : sampleMap(metal, uvA.xy).x;

        // Emission: the sky's glow by its fresnel is the mask.
        float skyGlow = (mat(CelestialNebularEmissiveMultiplier) * nebula + mat(CelestialConstellationEmissiveMultiplier) * constellation.x) +
                        mat(CelestialStarEmissiveIntensity) * stars.x;
        float mask = (skyFresnel * skyGlow) * mat(CelestialFresnelEmissiveMultiplier);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = MountCelestialLayout.dye(albedoMap, dye);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        // Every other pixel in a checker, the albedo's alpha by its influence.
        s.alpha = (mat(AlphaTextureInfluence) * (albedoTex.w - 1.0) + 1.0) * MountOpacityChecker.alpha(albedoTex.w, i);
        return s;
    }
};
