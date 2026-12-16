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
    IgcSubsurfaceUvs uv;
    uv.scalar = i.texcoord18().xy;
    uv.dyeMask = i.texcoord16().xy;
    uv.normal = i.texcoord14().xy;
    uv.set1 = i.texcoord14().zw;
    uv.set2 = i.texcoord15().xy;
    uv.set3 = i.texcoord15().zw;
    uv.albedo = i.texcoord12().zw;
    uv.metal = i.texcoord12().xy;
    uv.ao = i.texcoord13().xy;
    uv.subsurface = i.texcoord13().zw;
    uv.translucency = i.texcoord16().zw;
    uv.translucencyColor = i.texcoord17().xy;
    return uv;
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
        IgcSubsurfaceUvs uv;
        uv.scalar = i.texcoord17().zw;
        uv.dyeMask = i.texcoord15().xy;
        uv.normal = i.texcoord13().xy;
        uv.set1 = i.texcoord13().zw;
        uv.set2 = i.texcoord14().xy;
        uv.set3 = i.texcoord14().zw;
        uv.albedo = i.texcoord11().zw;
        uv.metal = i.texcoord11().xy;
        uv.ao = i.texcoord12().xy;
        uv.subsurface = i.texcoord12().zw;
        uv.translucency = i.texcoord16().zw;
        uv.translucencyColor = i.texcoord17().xy;
        return uv;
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
        IgcSubsurfaceUvs uv = igcSubsurfaceUvs(i);
        uv.scalar = i.texcoord18().zw;
        uv.translucency = i.texcoord17().zw;
        uv.translucencyColor = i.texcoord18().xy;
        return uv;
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
        float strength = saturate(max(d4Sample(tex104, uv.translucency).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv.translucencyColor).xyz * strength;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, F.uvs(i).subsurface).x > 0.5; }
};

/// IgcSubsurface (graphs/actor_igc_subsurface.slang), its maps where form @p F reads them.
public struct IgcSubsurfaceOf<F : IIgcSubsurfaceForm> : ID4ActorSpecularGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i, out float specular)
    {
        IgcSubsurfaceUvs uv = F.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float2 uvScalar = uv.scalar;

        float2 uv1 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX), mat(IGCUVPositionY)),
                                 float2(mat(IGCUVScaleX), mat(IGCUVScaleY)), mat(IGCUVRotate));
        float2 uv2 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX2), mat(IGCUVPositionY2)),
                                 float2(mat(IGCUVScaleX2), mat(IGCUVScaleY2)), mat(IGCUVRotate2));
        float2 uv3 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX3), mat(IGCUVPositionY3)),
                                 float2(mat(IGCUVScaleX3), mat(IGCUVScaleY3)), mat(IGCUVRotate3));
        float scalar1 = d4SampleWith(tex45, uvNoiseSampler, uv1).x;
        float scalar2 = d4SampleWith(tex216, uvNoiseSampler, uv2).x;
        float scalar3 = d4SampleWith(tex217, uvNoiseSampler, uv3).x;
        float step1 = mat(IGCScalarFrame) < scalar1 ? 1.0 : 0.0;
        float step2 = mat(IGCScalarFrame2) < scalar2 ? 1.0 : 0.0;
        float step3 = mat(IGCScalarFrame3) < scalar3 ? 1.0 : 0.0;
        float remap1 = saturate((scalar1 - mat(IGCScalarRemapMin)) / (mat(IGCScalarRemapMax) - mat(IGCScalarRemapMin)));
        float remap2 = saturate((scalar2 - mat(IGCScalarRemapMin2)) / (mat(IGCScalarRemapMax2) - mat(IGCScalarRemapMin2)));
        float remap3 = saturate((scalar3 - mat(IGCScalarRemapMin3)) / (mat(IGCScalarRemapMax3) - mat(IGCScalarRemapMin3)));
        float cover1 = mat(IGCScalarUseMap) > 0.5 ? remap1 * step1 : step1;
        float bloodMix = max(max(remap1, remap2 * step2), remap3 * step3);
        float cover = max(max(cover1, step2), step3);

        D4DetailSets sets = D4DetailSets(uv.dyeMask, uv.set1, uv.set2, uv.set3);

        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uv.normal).xy));

        float3 layer1 = igcUnpack(d4SampleWith(tex52, uvNoiseSampler, uv1));
        float3 layer2 = igcUnpack(d4SampleWith(tex49, uvNoiseSampler, uv2));
        float3 layer3 = igcUnpack(d4SampleWith(tex214, uvNoiseSampler, uv3));
        float weight1 = cover1 * mat(IGCNormalIntensity), weight2 = mat(IGCNormalIntensity2) * step2,
              weight3 = mat(IGCNormalIntensity3) * step3;
        float3 over12 = float3((weight1 * layer2.z) * layer1.x + (layer2.x * weight2) * layer1.z,
                               (weight1 * layer2.z) * layer1.y + (layer2.y * weight2) * layer1.z, layer1.z * layer2.z);
        float invLen12 = rsqrt(dot(over12, over12));
        float overZ12 = invLen12 * over12.z;
        float3 over123 = float3((layer3.z * over12.x) * invLen12 + (layer3.x * weight3) * overZ12,
                                (layer3.z * over12.y) * invLen12 + (layer3.y * weight3) * overZ12, overZ12 * layer3.z);
        float invLen123 = rsqrt(dot(over123, over123));
        float overZ123 = invLen123 * over123.z;
        float3 layered = float3(n.x * overZ123 + (n.z * over123.x) * invLen123,
                                n.y * overZ123 + (n.z * over123.y) * invLen123, overZ123 * n.z);
        float3 nFinal = layered * rsqrt(dot(layered, layered));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(nFinal, tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 color = lerp(F.tint(albedoMap.xyz), mat(IGCBloodColor1).xyz * bloodMix, cover);
        float metalness = d4Sample(metal, uv.metal).x;
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarkenMonster(metalness, wet);

        float roughDetail = sets.roughness(d4Sample(roughness, i.texcoord8().xy).x);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(roughDetail, mat(FluidRoughness), cover) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv.ao).x;
        s.viewNormal = nv;
        s.visible = d4FadeKept(i);
        F.finish(s, highlight, hit.emission(), i);
        specular = min(max(mat(IGCSpecularIntensity) * cover, 0.5), mat(IGCSpecularIntensity));
        return s;
    }
};
