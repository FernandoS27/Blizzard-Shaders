// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' hair under the VFX layer (`mount_hair_vertanim`): the mount hair's strands
// and frost, the heroes' VFX layer laid over their colour and emission, its noises'
// alpha over the coverage under its shape before the dither.

#include "prelude.slangh"

struct MountHairVfxUvs
{
    float vertexMask;
    float2 noise, normal, ao, emissiveMask, roughness;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        noise = i.texcoord12().xy;
        normal = i.texcoord13().xy;
        split(i.texcoord18(), ao, emissiveMask);
        roughness = i.texcoord20().xy;
    }
};

/// The normal on TEXCOORD13's xy, AO and the emissive mask in 18, the noise on 12's xy,
/// the roughness on 20's xy; strands along the first UV's screen-space bitangent.
public struct MountHairVfx : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        MountHairVfxUvs uv = MountHairVfxUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        HeroVfxLayerNode l = HeroVfxLayerNode.make(px.uv0, px.objectPos);
        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        // The strands' colour from the material alone, the layer's laid over it.
        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float3 color = lerp(albedoMap.xyz * hair, l.color, l.colorWeight);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        // Held off by row 59's x, as the NPCs' hair.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        // Emission: the mask toward the layer's noise-weighted map, with the glow.
        float emMask = sampleMap(emissiveMaskMap, uv.emissiveMask).x * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * l.emNoise) * l.emissiveMap();
        float rough = hairRoughness(sampleMap(roughness, uv.roughness).x);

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
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, (emMask + rim.glow) + (layerEm - emMask) * l.emWeight);
        h.surface.visible = true;
        h.surface.alpha = hairDither(saturate(abs(dot(px.viewDir, px.geomNormal)) * kHairEdgeSharpness) *
                                     ((layer - base) * l.mask + base), i.position().xy);
        float hn = hairNoise(uv.noise);
        h.strand = hairScreenStrand(hairStrandWeightsUnflowed(hn), normalize(h.surface.viewNormal), tangent, i);
        h.shading = hairShading(kHairReflectanceDefault);
        h.shift = actor::hairShift();
        return h;
    }
};
