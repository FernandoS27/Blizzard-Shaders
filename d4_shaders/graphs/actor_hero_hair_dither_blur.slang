// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' checkered hair (`hero_hair_ditherBlur`): `hero_hair_high` without the
// emissive maps, its strands kept every other pixel in a checker in place of the dither.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The albedo and the gradient on the first UV, the flow and AO in TEXCOORD11, the noise
/// and the normal in 12.
public struct HeroHairDitherBlur<V : IClipVolume> : actor::IHairGraph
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

        actor::Blood blood = actor::Blood(tex161, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        float grad = sampleMap(tex96, uv0).x;
        float4 albedoMap = sampleMap(albedo, uv0);
        float3 color = albedoMap.xyz *
                       heroHairDye(8u, smoothCurve(saturate(grad * 2.0)), smoothCurve(saturate((grad - 0.5) * 2.0)));
        color = blood.albedo(color);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, i.texcoord11().zw).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float rough = wet.hairSmoothed(blood.roughness(hairRoughness(0.0)));

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(rough);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), hit.emission() + glow) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        float a = V.apply(albedoMap.w * i.color0().x, i);
        float edge = saturate(abs(dot(viewDir, geomNormal)) * 10.0);
        h.surface.alpha = ((edge * MountOpacityChecker.alpha(0.0, i)) * a) * mat(AlphaBrightnessGlobal);
        float2 w = hairStrandWeights(i.texcoord12().xy, i.texcoord11().xy);
        h.strand = w.x * tangent.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
