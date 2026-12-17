// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' checkered hair (`hero_hair_ditherBlur`): `hero_hair_high` without the
// emissive maps, its strands kept every other pixel in a checker in place of the dither.

#include "prelude.slangh"
__include "graphs/actor/hair/strands";

struct HeroHairDitherBlurUvs
{
    float vertexMask;
    float2 flow, ao, noise, normal;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), flow, ao);
        split(i.texcoord12(), noise, normal);
    }
};

/// The albedo and the gradient on the first UV, the flow and AO in TEXCOORD11, the noise
/// and the normal in 12.
public struct HeroHairDitherBlur<V : IClipVolume> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        HeroHairDitherBlurUvs uv = HeroHairDitherBlurUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        actor::Blood blood = actor::Blood(actor::hairBloodMap, px.objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float3 color = albedoMap.xyz *
                       heroHairDye(8u, smoothCurve(saturate(grad * 2.0)), smoothCurve(saturate((grad - 0.5) * 2.0)));
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float rough = wet.hairSmoothed(blood.roughness(hairRoughness(0.0)));

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(rough);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, hit.emission() + rim.glow);
        h.surface.visible = true;
        float a = V.apply(albedoMap.w * i.color0().x, i);
        float edge = saturate(abs(dot(px.viewDir, px.geomNormal)) * kHairEdgeSharpness);
        h.surface.alpha = ((edge * MountOpacityChecker.alpha(0.0, i)) * a) * mat(AlphaBrightnessGlobal);
        float2 w = hairStrandWeights(uv.noise, uv.flow);
        h.strand = w.x * tangent.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
