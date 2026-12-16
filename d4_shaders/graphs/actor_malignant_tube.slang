// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The malignant tubes (`malignant_tube_vertex_offset_opaque_pbr`): a glow from the
// emissive map, brighter at the rim and masked twice, picks its colour off a gradient
// and fades the tinted albedo into it; the emission scaled between night and day.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Every map on TEXCOORD16's xy, the glow's strength in its z; the emissive map in 14,
/// its masks (texture 86, on their own sampler) in 13's zw.
public struct MalignantTubeOffset : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv = i.texcoord16().xy;
        float2 maskUv = i.texcoord13().zw;

        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The glow: the fresnel-weighted map, toward the rim's own by the fresnel strength,
        // through the two masks.
        float emTex = sampleMap(tex201, i.texcoord14().xy).x;
        float emFresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = emTex * invertBy(emFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float rim = actor::fresnel(gDotV, mat(FresnelDoubleSided), 5.0, 2.0);
        float lit = lerp(emMap, max((rim * 0.5) * emTex, emMap), saturate(mat(FresnelStrength)));
        float masks = sampleMapWith(tex86, emissiveMaskSampler, maskUv).x * sampleMapWith(tex86, emissiveMaskSampler, maskUv * 2.0).x;
        float glow = mad(masks, lit, emMap) * i.texcoord16().z;

        float3 gradient = sampleMap(tex92, float2(saturate(glow), mat(ColorGradientV))).xyz;
        float3 color = lerp(sampleMap(albedo, uv).xyz * mat(ColorTintIntensity), gradient * mat(EmissiveColor).xyz,
                            saturate(mat(EmissiveGradientMultiplier) * glow));

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        color = blood.albedo(color);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv).x;
        float metalness = metalMap - metalMap * blood.cover;

        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        // Row 54's x, which leans the hit flash, here leans night to day.
        float dayNight = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, uv).x) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                          (mat(EmissiveMultiplier) * glow) * blood.emissionScale() +
                              hit.emission()) /
                      readExposure(tex151, exposureSampler)) *
                     dayNight;
        s.visible = fadeKept(i);
        s.alpha = mat(AlphaMul) * sampleMap(albedo, uv).w;
        return s;
    }
};
