// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' hair under the VFX layer (`mount_hair_vertanim`): the mount hair's strands
// and frost, the heroes' VFX layer laid over their colour and emission, its noises'
// alpha over the coverage under its shape before the dither.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The normal on TEXCOORD13's xy, AO and the emissive mask in 18, the noise on 12's xy,
/// the roughness on 20's xy; strands along the first UV's screen-space bitangent.
public struct MountHairVfx : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        HeroVfxLayerNode l = HeroVfxLayerNode.make(uv0, objectPos);
        float2 baseRaw = sampleMap(normal, i.texcoord13().xy).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float ao = sampleMap(ao, i.texcoord18().xy).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0.xy, ao, i.texcoord11().z));
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        // The strands' colour from the material alone, the layer's laid over it.
        float grad = sampleMap(tex96, uv0.xy).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, uv0.xy);
        float3 color = lerp(albedoMap.xyz * hair, l.color, l.colorWeight);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        // Held off by row 59's x, as the NPCs' hair.
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));

        // Emission: the mask toward the layer's noise-weighted map, with the glow.
        float emMask = sampleMap(tex86, i.texcoord18().zw).x * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * l.emNoise) * l.emissiveMap();
        float rough = hairRoughness(sampleMap(roughness, i.texcoord20().xy).x);

        // Coverage: the albedo's alpha by the vertex colour's, toward the layer's noises
        // under its shape, then the edge mask.
        float coverage = albedoMap.w * i.color0().x;
        float a1 = mat(Noise1AlphaMultiply) * l.noise1, a2 = mat(Noise2AlphaMultiply) * l.noise2;
        float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - a1) + a1, mat(Noise2AlphaLerpToWhite) * (1.0 - a2) + a2);
        float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
        float layer = (l.emNoise - noise) * mat(FresnelAlphaInfluence) + noise;
        float base = mat(ChrVfxLayerAlphaLerp) * (coverage - 1.0) + 1.0;

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(rough));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emMask + glow) + (layerEm - emMask) * l.emWeight) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(saturate(abs(dot(viewDir, geomNormal)) * 10.0) * ((layer - base) * l.mask + base), i.position().xy);
        float hn = hairNoise(i.texcoord12().xy);
        h.strand = NpcHairUv2.strand(float2(hn + 0.219520003, hn + 1.0), normalize(h.surface.viewNormal), tangent, bitangent, i);
        h.shading = hairShading(0.0627451017);
        h.shift = actor::hairShift();
        return h;
    }
};
