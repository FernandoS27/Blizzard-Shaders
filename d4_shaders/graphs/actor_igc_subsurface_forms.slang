// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC subsurface's other forms (`IGC_opaque_subsurface_pbr_FullPrecision_albedoMult`,
// `_erode`, `_vat`): IgcSubsurface's surface on their own TEXCOORDs, its albedo tinted,
// or worn away by an erode map and lit only by the emissive map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where a form reads each map.
public struct IgcSubsurfaceUvs
{
    public float2 scalar, dyeMask, normal, set1, set2, set3, albedo, metal, ao, subsurface, translucency, translucencyColor;
}

/// A form's TEXCOORDs, its albedo's tint and its last word on the surface: the emission,
/// the albedo's finish and the alpha (@p flashGlow is the hit flash's emission).
public interface IIgcSubsurfaceForm
{
    static IgcSubsurfaceUvs uvs(D4Interpolants i);
    static float3 tint(float3 albedo);
    static void finish(inout D4ActorSurface s, float3 highlight, float flashGlow, D4Interpolants i);
}

/// IgcSubsurface's own TEXCOORDs (and its translucency's).
IgcSubsurfaceUvs igcSubsurfaceUvs(D4Interpolants i)
{
    IgcSubsurfaceUvs u;
    u.scalar = i.texcoord18().xy;
    u.dyeMask = i.texcoord16().xy;
    u.normal = i.texcoord14().xy;
    u.set1 = i.texcoord14().zw;
    u.set2 = i.texcoord15().xy;
    u.set3 = i.texcoord15().zw;
    u.albedo = i.texcoord12().zw;
    u.metal = i.texcoord12().xy;
    u.ao = i.texcoord13().xy;
    u.subsurface = i.texcoord13().zw;
    u.translucency = i.texcoord16().zw;
    u.translucencyColor = i.texcoord17().xy;
    return u;
}

/// `_albedoMult`: IgcSubsurface with the albedo map scaled by the tint intensity.
public struct IgcSubsurfaceAlbedoMult : IIgcSubsurfaceForm
{
    public static IgcSubsurfaceUvs uvs(D4Interpolants i) { return igcSubsurfaceUvs(i); }
    public static float3 tint(float3 albedo) { return mat(ColorTintIntensity) * albedo; }
    public static void finish(inout D4ActorSurface s, float3 highlight, float flashGlow, D4Interpolants i)
    {
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord9().xy : i.texcoord8().xy;
        s.emission = (mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), d4Sample(tex86, uvEm).x + flashGlow) /
                      d4Exposure(tex151, exposureSampler)) *
                     mat(EmissiveMultiplier);
        s.alpha = d4Sample(tex108, i.texcoord17().zw).x;
    }
};

/// `_erode`: every map a TEXCOORD lower; the erode map (16.xy) darkens the albedo toward
/// its edge and is the alpha; the emissive map (15.zw) alone glows.
public struct IgcSubsurfaceErode : IIgcSubsurfaceForm
{
    public static IgcSubsurfaceUvs uvs(D4Interpolants i)
    {
        IgcSubsurfaceUvs u;
        u.scalar = i.texcoord17().zw;
        u.dyeMask = i.texcoord15().xy;
        u.normal = i.texcoord13().xy;
        u.set1 = i.texcoord13().zw;
        u.set2 = i.texcoord14().xy;
        u.set3 = i.texcoord14().zw;
        u.albedo = i.texcoord11().zw;
        u.metal = i.texcoord11().xy;
        u.ao = i.texcoord12().xy;
        u.subsurface = i.texcoord12().zw;
        u.translucency = i.texcoord16().zw;
        u.translucencyColor = i.texcoord17().xy;
        return u;
    }
    public static float3 tint(float3 albedo) { return albedo; }
    public static void finish(inout D4ActorSurface s, float3 highlight, float flashGlow, D4Interpolants i)
    {
        float edge = igcErodeEdge(d4Sample(tex87, i.texcoord16().xy).xy);
        s.albedo = (edge * asfloat(0xC0FFFFFFu)) * s.albedo + s.albedo;
        s.emission = d4Sample(tex86, i.texcoord15().zw).x * mat(EmissiveMultiplier);
        s.alpha = edge;
    }
};

/// `_vat`: IgcSubsurface's TEXCOORDs but the scalar layers' (18.zw) and the
/// translucency's (17.zw, 18.xy); the albedo at half, the erode map (17.xy) the alpha,
/// the emissive map (16.zw) alone glows.
public struct IgcSubsurfaceVat : IIgcSubsurfaceForm
{
    public static IgcSubsurfaceUvs uvs(D4Interpolants i)
    {
        IgcSubsurfaceUvs u = igcSubsurfaceUvs(i);
        u.scalar = i.texcoord18().zw;
        u.translucency = i.texcoord17().zw;
        u.translucencyColor = i.texcoord18().xy;
        return u;
    }
    public static float3 tint(float3 albedo) { return albedo; }
    public static void finish(inout D4ActorSurface s, float3 highlight, float flashGlow, D4Interpolants i)
    {
        s.albedo = s.albedo * 0.5;
        s.emission = d4Sample(tex86, i.texcoord16().zw).x * mat(EmissiveMultiplier);
        s.alpha = igcErodeEdge(d4Sample(tex87, i.texcoord17().xy).xy);
    }
};

/// IgcTranslucency on a form's TEXCOORDs.
public struct IgcSubsurfaceTranslucencyOf<F : IIgcSubsurfaceForm> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        IgcSubsurfaceUvs uv = F.uvs(i);
        float t = saturate(max(d4Sample(tex104, uv.translucency).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv.translucencyColor).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, F.uvs(i).subsurface).x > 0.5; }
};

/// IgcSubsurface (graphs/actor_igc_subsurface.slang), its maps where form @p F reads them.
public struct IgcSubsurfaceOf<F : IIgcSubsurfaceForm> : ID4ActorSpecularGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i, out float specular)
    {
        IgcSubsurfaceUvs uv = F.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float2 uvS = uv.scalar;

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

        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uv.dyeMask).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        float2 n1 = d4Sample(tex212, uv.set1).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uv.set2).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uv.set3).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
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

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 color = lerp(F.tint(albedoMap.xyz), mat(IGCBloodColor1).xyz * bloodMix, cover);
        float metalness = d4Sample(metal, uv.metal).x;
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = color * wetDarken;

        float roughDetail = saturate((((d4Sample(tex218, uv.set1).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uv.set2).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uv.set3).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, i.texcoord8().xy).x);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4Bloodiness() * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughDetail, mat(FluidRoughness), cover) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, uv.ao).x;
        s.viewNormal = nv;
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        F.finish(s, highlight, proximity * flashBoosted, i);
        specular = min(max(mat(IGCSpecularIntensity) * cover, 0.5), mat(IGCSpecularIntensity));
        return s;
    }
};
