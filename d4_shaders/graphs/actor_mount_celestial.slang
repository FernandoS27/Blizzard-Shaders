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
    public static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord11().xy, i.texcoord12().xy); }
    public static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord11().zw, i.texcoord12().zw); }
    public static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return uv0.xy; }
    public static float frostMask(D4Interpolants i) { return i.texcoord10().z; }
    public static float4 detailUvs(D4Interpolants i) { return i.texcoord13(); }
    public static float4 detailUvs2(D4Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
    public static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    public static float3 dye(float3 albedo, float3 dyed, float4 dyeTex)
    {
        return lerp(albedo, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
    }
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

        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = b.z * rb;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = c * rsqrt(dot(c, c));

        float3 crossed = cross(g, t.xyz);
        float3 bitangent = crossed * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        // The sky's UVs: around the actor's centre on screen (TEXCOORD18), the nebula's
        // distorted; both parallaxed by the tangent-space view where the sky mask allows.
        float radius = length(d4BoundsMin().xyz - d4BoundsMax().xyz) * 0.5;
        float2 centred = (p.xy - i.texcoord18().xy) / radius + float2(0.5, -0.5);
        float2 distort = d4Sample(tex105, d4MatTexTransform(D4_MATTEX_SKY_DISTORTION, centred)).xy;
        float depth = saturate(i.texcoord18().w) * (1.0 - d4Sample(tex87, i.texcoord15().zw).x);
        float3 vt = -p;
        float3 tv = float3(mad(t.z, vt.z, mad(t.y, vt.y, t.x * vt.x)),
                           mad(bitangent.z, vt.z, mad(bitangent.y, vt.y, (t.w * vt.x) * crossed.x)),
                           mad(g.z, vt.z, mad(g.y, vt.y, g.x * vt.x)));
        float r = rsqrt(dot(tv, tv));
        float kC = mat(CelestialConstellationBumpOffset) * depth, kN = mat(CelestialNebularBumpOffset) * depth;
        float2 uvConst = float2(((kC * -1.5) * tv.x) * r + uv0.x, ((kC * 1.5) * tv.y) * r + uv0.y);
        float2 uvNebula = d4MatTexTransform(D4_MATTEX_NEBULA, mat(UVDistortionColorStrength) * distort + centred) +
                          float2(((kN * -1.5) * tv.x) * r, ((kN * 1.5) * tv.y) * r);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The sky's fresnel, on the base normal leant toward the vertex normal.
        float fres = exp2(log2(1.0 - d4HoloFacing(v, mul(float3(nb, zb), tbn), g)) * mat(FresnelPower)) *
                         (1.0 - mat(FresnelBias)) + mat(FresnelBias);
        float skyFresnel = mat(FresnelStrength) * (saturate(ceil(mat(FresnelInverse))) * (fres * -2.0 + 1.0) + fres);
        float3 stars = d4Sample(tex201, uvE.xy).xyz * d4Sample(tex108, i.texcoord17().zw).x;
        float3 constellation = d4Sample(tex13, uvConst).xyz;
        float nebula = d4Sample(tex86, uvNebula).x;

        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float4 albedoTex = d4Sample(albedo, uvA.zw);
        float3 albedoMap = ((albedoTex.xyz + mat(CelestialConstellationColorIntensity) * constellation) + albedoTex.xyz * nebula) +
                           mat(CelestialStarColorIntensity) * stars;
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? MountCelestialLayout.packedMetal(dyeTex) : d4Sample(metal, uvA.xy).x;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvD.zw).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvD.zw).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        // Emission: the sky's glow by its fresnel is the mask.
        float skyGlow = (mat(CelestialNebularEmissiveMultiplier) * nebula + mat(CelestialConstellationEmissiveMultiplier) * constellation.x) +
                        mat(CelestialStarEmissiveIntensity) * stars.x;
        float mask = (skyFresnel * skyGlow) * mat(CelestialFresnelEmissiveMultiplier);
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uvE.zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = MountCelestialLayout.dye(albedoMap, dyed, dyeTex);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * wetDarken;

        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4Bloodiness() * 10000.0)));
        float roughDetail = saturate(((((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2) +
                                       dyedRough) +
                                      ((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughDetail * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0), 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        // Every other pixel in a checker, the albedo's alpha by its influence.
        s.alpha = (mat(AlphaTextureInfluence) * (albedoTex.w - 1.0) + 1.0) * MountOpacityChecker.alpha(albedoTex.w, i);
        return s;
    }
};
