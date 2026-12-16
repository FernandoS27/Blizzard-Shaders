// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' VFX layer (`mount_opaque_vfxLayer_ditherBlur`): the mount's surface, its
// emission and emissive colour replaced by the heroes' VFX layer (graphs/actor_hero_vfx.slang),
// the layer's emission weighed by the vertex fresnel.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, detail sets 1 and 2 in 14, set 3
/// and the dye mask in 16; the vertex fresnel in 19's x.
public struct MountVfxLayer<O : IMountOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord13().zw);
        float4 uvC = i.texcoord14(), uvD = i.texcoord16();
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidStepwise(d4UnpackNormal(d4Sample(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, obj);

        // The dye: as the hero's.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;

        // Emission: the emissive mask's, toward the layer's noise through its map, the noise
        // leant to the vertex fresnel (lifted toward white) by its influence.
        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x *
                       mat(ChrVfxLayerEmissiveTextureMultiplier);
        float fresnel = mat(FresnelLerpToWhite) * (1.0 - i.texcoord19().x) + i.texcoord19().x;
        float noise = mat(FresnelEmissiveInfluence) * (layer.emNoise * fresnel - layer.emNoise) + layer.emNoise;
        float layerEm = (layer.emissiveMap() * mat(ChrVfxLayerEmissiveMultiplier)) * noise;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, layer.color, layer.colorWeight);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughDetail * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (emMask + glow) + (layerEm - emMask) * layer.emWeight) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(0.0, i);
        return s;
    }
};
