// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' effect overlay (`monster_opaque_effectOverlay` and its alpha test): a
// second surface (normal, colour, emissive and roughness) laid over the monster where
// a distorted noise and a mask say; no blood and no frost.

#include "prelude.slangh"
struct MonsterEffectOverlayUvs
{
    float2 metal, ao, albedo, normal, emissive, overlay, emissiveColor, overlayMask, noise, noiseSecond;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        emissive = i.texcoord14().zw;
        split(i.texcoord15(), overlay, emissiveColor);
        split(i.texcoord16(), overlayMask, noise);
        noiseSecond = i.texcoord17().xy;
    }
};

/// The overlay's maps on TEXCOORD15's xy and on a noise UV of the material's choice,
/// its colour (tex43, tex45), normal (tex52), emissive (tex99) and roughness (tex115)
/// averaged or summed over the two; its mask the noise (tex97, distorted by tex105)
/// times tex93.
public struct MonsterEffectOverlay : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterEffectOverlayUvs uv = MonsterEffectOverlayUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvO = uv.overlay;

        // The overlay's UVs: the distortion map's and the noise's, by the noise UV type.
        float type = mat(ChrNoiseUVType);
        float2 uvD = type == LayerUv.First ? px.uv0.xy : type == LayerUv.Second ? px.uv0.zw :
                     type == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(px.objectPos) : px.uv0.xy;
        float2 d =
            toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler,
                                   matTexTransform(D4_MATTEX_OVERLAY_DISTORTION, uvD)).xy);
        float2 lean = float2((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength));
        float2 uvN = type == LayerUv.First ? uv.noise : type == LayerUv.Second ? uv.noiseSecond :
                     type == LayerUv.BoundsCylinder ? heroCylinderUv(px.objectPos.xyz) : float2(0.0, 0.0);
        float overlay =
            ((sampleMapWith(actor::noiseMap, uvNoiseSampler, uvN + lean).x * mat(NoiseMultiplyContrastFactor)) *
                         sampleMapWith(actor::noiseMap, uvNoiseSampler, lean + uvO).x) *
                        sampleMap(actor::overlayMaskMap, uv.overlayMask).x;

        // Normal: the overlay's two reads combined, over the base map by the mask.
        float2 n1 = toSigned(sampleMap(actor::overlayNormalMap, uvO).xy);
        float z1 = normalZ(n1);
        float2 n2 = toSigned(sampleMap(actor::overlayNormalMap, uvN).xy);
        float z2 = normalZ(n2);
        float3 o = normalize(float3(n2.x * z1 + z2 * n1.x, n2.y * z1 + z2 * n1.y, z2 * z1));
        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 c = float3(baseXy.x * o.z + o.x * baseZ, baseXy.y * o.z + o.y * baseZ, baseZ * o.z);
        float3 n = lerp(float3(baseXy, baseZ), normalize(c), overlay);
        float3 viewNormal = mul(n, px.tbn);

        actor::Rim rim = actor::Rim(px.glow(viewNormal));
        actor::HitFlash hit = px.hit(viewNormal);

        // Emission: the mask, the overlay's two reads over it, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float mask = lerp(sampleMap(emissiveMaskMap, uvEm).x, sampleMap(actor::layerEmissiveMap, uvO).x +
                          sampleMap(actor::layerEmissiveMap, uvN).x, overlay);
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        float3 overlayColor = (sampleMap(actor::noiseColorMap, uvO).xyz * mat(ColorNoiseMultiplier)) *
                              sampleMap(actor::noiseColor2Map, uvN).xyz;
        float3 color = em.over(lerp(sampleMap(albedo, uv.albedo).xyz, overlayColor, overlay));
        color = rim.over(color);
        float metalness = lerp(sampleMap(metal, uv.metal).x, mat(Metalness), overlay);
        float wet = actor::wetness();
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = color * ((saturate(1.0 - metalness * kWetPlainSpared) * -actor::kWetDarkening) * wet + 1.0);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float3 highlight = actor::highlight(px.gDotV);
        float rough = lerp(sampleMap(roughness, px.uv0.xy).x,
                           (sampleMap(actor::layerRoughnessMap, uvO).x + sampleMap(actor::layerRoughnessMap, uvN).x) *
                           0.5, overlay);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        // 0.036 as the graph folds it (0.3 * 0.12), not the nearest float.
        s.roughness = rough * (wet * (metalness * kWetPlainSmoothMetal - kWetPlainSmoothBase) + 1.0);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * sampleMap(ao, uv.ao).x;
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + em.term());
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
