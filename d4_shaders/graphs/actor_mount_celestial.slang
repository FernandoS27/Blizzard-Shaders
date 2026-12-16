// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_pbr_celetial_ditherBlur`: the mount surface with a night sky in it.
// Constellations and a nebula, parallaxed by the view in tangent space and the nebula
// distorted around the actor's centre on screen, and twinkling stars brighten the
// albedo; the sky glows by a fresnel and lays the emissive colour.

implementing d4_shaders;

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
    public override static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord11().xy, i.texcoord12().xy); }
    public override static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord11().zw, i.texcoord12().zw); }
    public override static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return uv0.xy; }
    public override static float frostMask(D4Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(D4Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(D4Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public override static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

public struct MountCelestial : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = MountCelestialLayout.baseUvs(i), uvB = MountCelestialLayout.aoNormalUvs(i);
        float4 uvC = MountCelestialLayout.detailUvs(i), uvD = MountCelestialLayout.detailUvs2(i);
        float4 uvE = MountCelestialLayout.emissiveUvs(i);
        float vertexMask = MountCelestialLayout.frostMask(i);

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        float2 baseXy = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 n = sets.laid(float3(baseXy, baseZ));

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        // The sky's UVs: around the actor's centre on screen (TEXCOORD18), the nebula's
        // distorted; both parallaxed by the tangent-space view where the sky mask allows.
        float radius = length(d4BoundsMin().xyz - d4BoundsMax().xyz) * 0.5;
        float2 centred = (p.xy - i.texcoord18().xy) / radius + float2(0.5, -0.5);
        float2 distort = d4Sample(tex105, d4MatTexTransform(D4_MATTEX_SKY_DISTORTION, centred)).xy;
        float depth = saturate(i.texcoord18().w) * (1.0 - d4Sample(tex87, i.texcoord15().zw).x);
        float3 vdRaw = -p;
        float3 tanView = d4TangentView(vdRaw, g, t);
        float invLenView = rsqrt(dot(tanView, tanView));
        float constOffset = mat(CelestialConstellationBumpOffset) * depth, nebulaOffset = mat(CelestialNebularBumpOffset) * depth;
        float2 uvConst = float2(((constOffset * -1.5) * tanView.x) * invLenView + uv0.x,
                                ((constOffset * 1.5) * tanView.y) * invLenView + uv0.y);
        float2 uvNebula = d4MatTexTransform(D4_MATTEX_NEBULA, mat(UVDistortionColorStrength) * distort + centred) +
                          float2(((nebulaOffset * -1.5) * tanView.x) * invLenView,
                                 ((nebulaOffset * 1.5) * tanView.y) * invLenView);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The sky's fresnel, on the base normal leant toward the vertex normal.
        float fresnel = d4Pow(1.0 - d4HoloFacing(v, mul(float3(baseXy, baseZ), tbn), g), mat(FresnelPower)) *
                         (1.0 - mat(FresnelBias)) + mat(FresnelBias);
        float skyFresnel = mat(FresnelStrength) * d4InvertBy(fresnel, d4Switch(mat(FresnelInverse)));
        float3 stars = d4Sample(tex201, uvE.xy).xyz * d4Sample(tex108, i.texcoord17().zw).x;
        float3 constellation = d4Sample(tex13, uvConst).xyz;
        float nebula = d4Sample(tex86, uvNebula).x;

        float4 albedoTex = d4Sample(albedo, uvA.zw);
        float3 albedoMap = ((albedoTex.xyz + mat(CelestialConstellationColorIntensity) * constellation) + albedoTex.xyz * nebula) +
                           mat(CelestialStarColorIntensity) * stars;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? MountCelestialLayout.packedMetal(dye.tex) : d4Sample(metal, uvA.xy).x;

        // Emission: the sky's glow by its fresnel is the mask.
        float skyGlow = (mat(CelestialNebularEmissiveMultiplier) * nebula + mat(CelestialConstellationEmissiveMultiplier) * constellation.x) +
                        mat(CelestialStarEmissiveIntensity) * stars.x;
        float mask = (skyFresnel * skyGlow) * mat(CelestialFresnelEmissiveMultiplier);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = MountCelestialLayout.dye(albedoMap, dye);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughDetail * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        // Every other pixel in a checker, the albedo's alpha by its influence.
        s.alpha = (mat(AlphaTextureInfluence) * (albedoTex.w - 1.0) + 1.0) * MountOpacityChecker.alpha(albedoTex.w, i);
        return s;
    }
};
