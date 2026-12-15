// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' translucent characters (`IGC_opaque_subsurface_pbr_FullPrecision`):
// three scalar maps, each on its own turned, moved and scaled UV, step on and tint the
// albedo toward a blood colour and bend the normal by their own normal maps.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The second and third scalar maps (the first is 45).
#ifdef D4_VK_BINDINGS
#define D4_IGC_SCALAR_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_IGC_SCALAR_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex216
#define D4_T_tex216 t0
#endif
#ifndef D4_T_tex217
#define D4_T_tex217 t0
#endif
D4_IGC_SCALAR_ROLE(216)
D4_IGC_SCALAR_ROLE(217)

/// TEXCOORD18's xy about its centre, moved by @p offset, scaled by @p scale and turned by
/// @p degrees.
float2 igcScalarUv(float2 uv, float2 offset, float2 scale, float degrees)
{
    float r = degrees * asfloat(0x3C8EFA36u); // the game's degrees to radians, an ulp above the nearest
    float2 q = float2(scale.x * ((uv.x - 0.5) + offset.x), scale.y * ((uv.y - 0.5) + offset.y));
    float s = sin(r), c = cos(r);
    return float2(dot(q, float2(c, -s)) + 0.5, dot(q, float2(s, c)) + 0.5);
}

/// A tangent-space normal from a map's xy.
float3 igcUnpack(float4 m)
{
    float2 n = m.xy * 2.0 - 1.0;
    return float3(n, sqrt(max(1.0 - n.x * n.x - n.y * n.y, 0.0)));
}

/// The translucency map, kept above a floor, tints the colour map (TEXCOORD17) where the
/// subsurface mask is set.
public struct IgcTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord16().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, i.texcoord17().xy).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord13().zw).x > 0.5; }
};

/// Metal and albedo in TEXCOORD12, AO and the subsurface mask in 13, the normal and the
/// first detail set in 14, the second and third in 15, the dye mask in 16; the scalar
/// layers on 18. The specular level, more where the blood covers, rides in RT2.y.
public struct IgcSubsurface : ID4ActorSpecularGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i, out float specular)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvS = i.texcoord18().xy;

        // The scalar layers: each steps on past its frame; the first, by the material's
        // choice, also ramps; their remaps weigh the blood colour.
        float2 uv1 = igcScalarUv(uvS, float2(mat(IGCUVPositionX), mat(IGCUVPositionY)),
                                 float2(mat(IGCUVScaleX), mat(IGCUVScaleY)), mat(IGCUVRotate));
        float2 uv2 = igcScalarUv(uvS, float2(mat(IGCUVPositionX2), mat(IGCUVPositionY2)),
                                 float2(mat(IGCUVScaleX2), mat(IGCUVScaleY2)), mat(IGCUVRotate2));
        float2 uv3 = igcScalarUv(uvS, float2(mat(IGCUVPositionX3), mat(IGCUVPositionY3)),
                                 float2(mat(IGCUVScaleX3), mat(IGCUVScaleY3)), mat(IGCUVRotate3));
        float s1 = d4SampleWith(tex45, uvNoiseSampler, uv1).x;
        float s2 = d4SampleWith(tex216, uvNoiseSampler, uv2).x;
        float s3 = d4SampleWith(tex217, uvNoiseSampler, uv3).x;
        float step1 = mat(IGCScalarFrame) < s1 ? 1.0 : 0.0;
        float step2 = mat(IGCScalarFrame2) < s2 ? 1.0 : 0.0;
        float step3 = mat(IGCScalarFrame3) < s3 ? 1.0 : 0.0;
        float remap1 = saturate((s1 - mat(IGCScalarRemapMin)) / (mat(IGCScalarRemapMax) - mat(IGCScalarRemapMin)));
        float remap2 = saturate((s2 - mat(IGCScalarRemapMin2)) / (mat(IGCScalarRemapMax2) - mat(IGCScalarRemapMin2)));
        float remap3 = saturate((s3 - mat(IGCScalarRemapMin3)) / (mat(IGCScalarRemapMax3) - mat(IGCScalarRemapMin3)));
        float m1 = mat(IGCScalarUseMap) > 0.5 ? remap1 * step1 : step1;
        float bloodMix = max(max(remap1, remap2 * step2), remap3 * step3);
        float cover = max(max(m1, step2), step3);

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, i.texcoord16().xy).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float4 uvB = i.texcoord14(), uvC = i.texcoord15();
        float2 n1 = d4Sample(tex212, uvB.zw).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.xy).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvC.zw).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvB.xy).xy * 2.0 - 1.0;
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

        // The scalar layers' normals, each over the last, then over the detail.
        float3 sn1 = igcUnpack(d4SampleWith(tex52, uvNoiseSampler, uv1));
        float3 sn2 = igcUnpack(d4SampleWith(tex49, uvNoiseSampler, uv2));
        float3 sn3 = igcUnpack(d4SampleWith(tex214, uvNoiseSampler, uv3));
        float j1 = m1 * mat(IGCNormalIntensity), j2 = mat(IGCNormalIntensity2) * step2, j3 = mat(IGCNormalIntensity3) * step3;
        float3 sp = float3((j1 * sn2.z) * sn1.x + (sn2.x * j2) * sn1.z, (j1 * sn2.z) * sn1.y + (sn2.y * j2) * sn1.z,
                           sn1.z * sn2.z);
        float rp = rsqrt(dot(sp, sp));
        float pz = rp * sp.z;
        float3 sq = float3((sn3.z * sp.x) * rp + (sn3.x * j3) * pz, (sn3.z * sp.y) * rp + (sn3.y * j3) * pz, pz * sn3.z);
        float rq = rsqrt(dot(sq, sq));
        float qz = rq * sq.z;
        float3 r = float3(n.x * qz + (n.z * sq.x) * rq, n.y * qz + (n.z * sq.y) * rq, qz * n.z);
        float3 nfin = r * rsqrt(dot(r, r));

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(nfin, tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        float4 albedoMap = d4Sample(albedo, i.texcoord12().zw);
        float3 color = lerp(albedoMap.xyz, mat(IGCBloodColor1).xyz * bloodMix, cover);
        float metalness = d4Sample(metal, i.texcoord12().xy).x;
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = color * wetDarken;

        float roughDetail = saturate((((d4Sample(tex218, uvB.zw).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvC.xy).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvC.zw).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, uv0.xy).x);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4Bloodiness() * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughDetail, mat(FluidRoughness), cover) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, i.texcoord13().xy).x;
        s.viewNormal = nv;
        s.emission = (mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                          d4Sample(tex86, uvEm).x + proximity * flashBoosted) /
                      d4Exposure(tex151, exposureSampler)) *
                     mat(EmissiveMultiplier);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(tex108, i.texcoord17().zw).x;
        specular = min(max(mat(IGCSpecularIntensity) * cover, 0.5), mat(IGCSpecularIntensity));
        return s;
    }
};
