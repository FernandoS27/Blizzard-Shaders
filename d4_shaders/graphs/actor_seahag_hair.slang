// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sea hag's hair (`seahag_hair_pbr_vertexAnimation`): the monsters' hair, its
// colours the dye's bytes alone, its strands along a flow map; cut by the clip volume.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The strands' colour from root through middle to tip, blended in the dye's bytes.
float3 seahagHairColor(float grad)
{
    float3 rootMid = lerp(hairDyeBytes(8u, 0u), hairDyeBytes(8u, 2u), smoothCurve(saturate(grad * 2.0)));
    return ((hairDyeBytes(8u, 1u) - rootMid) * 0.00392156886) * smoothCurve(saturate((grad - 0.5) * 2.0)) +
           rootMid * 0.00392156886;
}

/// As `monster_hair`, the normal in TEXCOORD12's zw, blood on texture 161; no death
/// darkening; the coverage clipped and brightened, the strands' flow in TEXCOORD14's zw.
public struct SeahagHair<V : IClipVolume> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 baseRaw = sampleMap(normal, i.texcoord12().zw).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        float ao = sampleMap(ao, i.texcoord11().xy).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        actor::Blood blood = actor::Blood(tex161, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        // The rim glow's weight on the override colour.
        float height = actor::boundsHeight(objectPos);
        float overWeight = actor::rimOverrideWeight(actor::rimShape(normalize(viewNormal), height), height);

        float4 albedoMap = sampleMap(albedo, uv0);
        float3 color = blood.albedo(albedoMap.xyz * seahagHairColor(sampleMap(tex96, uv0).x));
        color = lerp(color, actor::overrideColor().xyz, overWeight);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(blood.roughness(hairRoughness(0.0))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = 0.0;
        h.surface.visible = true;
        float coverage = V.apply(albedoMap.w * i.color0().x, i) * saturate(abs(dot(viewDir, geomNormal)) * 10.0);
        h.surface.alpha = hairDither(coverage * mat(AlphaBrightnessGlobal), i.position().xy);
        h.strand = NpcHairUv2.strand(hairStrandWeights(i.texcoord11().zw, i.texcoord14().zw), normalize(h.surface.viewNormal), tangent,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
