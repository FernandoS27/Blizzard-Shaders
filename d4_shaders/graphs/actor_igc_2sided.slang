// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_opaque_subsurface_pbr_doubleSided`: the IGC program's procedural blood and detail
// normals over the undyed albedo, with the subsurface's wetness, lit through by a
// translucency map where its mask is set.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo (the blood's flow) in TEXCOORD12, the normal in 13, the distortion in
/// 14, the normal mask in 15.zw, AO in 16.zw, the masked normal and the first detail set
/// in 17, the second set and the dye mask in 18, the third in 19.
public struct IgcPbrSetsSubsurface : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(Interpolants i)
    {
        float4 tc12 = i.texcoord12(), tc17 = i.texcoord17(), tc18 = i.texcoord18();
        return igcPbrUvs(float4(tc12.xy, tc17.xy), float4(tc12.zw, i.texcoord16().zw),
                         float4(i.texcoord13().xy, tc17.zw), float4(tc18.xy, i.texcoord19().xy),
                         float4(tc18.zw, i.texcoord14().xy), float4(i.texcoord15().zw, 0.0, 0.0));
    }
};

/// The translucency map (TEXCOORD13.zw), kept above a floor, tints the colour map (14.zw)
/// where the subsurface mask (16.xy) is set.
public struct IgcTranslucencyTwoSided : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float t = saturate(max(sampleMap(tex104, i.texcoord13().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, i.texcoord14().zw).xyz * t;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord16().xy).x > 0.5; }
};

/// IgcPbr without the dye and the character fresnel; the alpha is its own map (15.xy).
public struct IgcSubsurfaceTwoSided : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcPbrUvs uv = IgcPbrSetsSubsurface.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        IgcPbrNormals nn = igcPbrNormals(uv, i);
        float3 v = normalize(nn.viewDir);

        // The blood's dark red over the albedo.
        float3 color = sampleMap(albedo, uv.b.xy).xyz;
        color = float3(color.x + (actor::kBloodRed - color.x) * nn.cover, color.y - color.y * nn.cover,
                       color.z - color.z * nn.cover);

        actor::HitFlash hit = actor::HitFlash(nn.flash, viewPos);
        float metalness = sampleMap(metal, uv.a.xy).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        float roughDetail = nn.sets.roughness(sampleMap(roughness, uv0.xy).x);
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(v, normalize(geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(roughDetail, 0.100000001, nn.cover) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.b.zw).x;
        s.viewNormal = mul(nn.bloodNormal, nn.tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         sampleMap(tex86, uvEm).x + hit.emission()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(tex108, i.texcoord15().xy).x;
        return s;
    }
};
