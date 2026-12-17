// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sea hag's hair (`seahag_hair_pbr_vertexAnimation`): the monsters' hair, its
// colours the dye's bytes alone, its strands along a flow map; cut by the clip volume.

#include "prelude.slangh"

/// The strands' colour from root through middle to tip, blended in the dye's bytes.
float3 seahagHairColor(float grad)
{
    float3 rootMid = lerp(hairDyeBytes(8u, 0u), hairDyeBytes(8u, 2u), smoothCurve(saturate(grad * 2.0)));
    return ((hairDyeBytes(8u, 1u) - rootMid) * kByteStep) * smoothCurve(saturate((grad - 0.5) * 2.0)) +
           rootMid * kByteStep;
}

struct SeahagHairUvs
{
    float vertexMask;
    float2 ao, noise, normal, flow;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), ao, noise);
        normal = i.texcoord12().zw;
        flow = i.texcoord14().zw;
    }
};

/// As `monster_hair`, the normal in TEXCOORD12's zw, blood on texture 161; no death
/// darkening; the coverage clipped and brightened, the strands' flow in TEXCOORD14's zw.
public struct SeahagHair<V : IClipVolume> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        SeahagHairUvs uv = SeahagHairUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        actor::Blood blood = actor::Blood(actor::hairBloodMap, px.objectPos, mat(BloodinessBias), mat(BloodColor).w);
        // The rim glow's weight on the override colour.
        float height = actor::boundsHeight(px.objectPos);
        float overWeight = actor::rimOverrideWeight(actor::rimShape(normalize(viewNormal), height), height);

        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float3 color = blood.albedo(albedoMap.xyz * seahagHairColor(sampleMap(actor::hairGradientMap, px.uv0.xy).x));
        color = lerp(color, actor::overrideColor().xyz, overWeight);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(blood.roughness(hairRoughness(0.0))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = 0.0;
        h.surface.visible = true;
        float coverage = V.apply(albedoMap.w * i.color0().x, i) *
                         saturate(abs(dot(px.viewDir, px.geomNormal)) * kHairEdgeSharpness);
        h.surface.alpha = hairDither(coverage * mat(AlphaBrightnessGlobal), i.position().xy);
        h.strand = hairScreenStrand(hairStrandWeights(uv.noise, uv.flow),
                                    normalize(h.surface.viewNormal),
                                    tangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
