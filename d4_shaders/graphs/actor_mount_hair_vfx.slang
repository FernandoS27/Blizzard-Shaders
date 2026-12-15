// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' hair under the VFX layer (`mount_hair_vertanim`): the mount hair's strands
// and frost, the heroes' VFX layer laid over their colour and emission, its noises'
// alpha over the coverage under its shape before the dither.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The normal on TEXCOORD13's xy, AO and the emissive mask in 18, the noise on 12's xy,
/// the roughness on 20's xy; strands along the first UV's screen-space bitangent.
public struct MountHairVfx : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        HeroVfxLayerNode l = HeroVfxLayerNode.make(uv0, obj);
        float2 nbRaw = d4Sample(normal, i.texcoord13().xy).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float ao = d4Sample(ao, i.texcoord18().xy).x;
        float frost = hairFrost(obj, uv0.xy, ao, i.texcoord11().z);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        // The strands' colour from the material alone, the layer's laid over it.
        float grad = d4Sample(tex96, uv0.xy).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0.xy);
        float3 color = lerp(albedoMap.xyz * hair, l.color, l.colorWeight);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        // Held off by row 59's x, as the NPCs' hair.
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        // Emission: the mask toward the layer's noise-weighted map, with the glow.
        float emMask = d4Sample(tex86, i.texcoord18().zw).x * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * l.emNoise) * l.emissiveMap();
        float rough = hairRoughness(d4Sample(roughness, i.texcoord20().xy).x);

        // Coverage: the albedo's alpha by the vertex colour's, toward the layer's noises
        // under its shape, then the edge mask.
        float coverage = albedoMap.w * i.color0().x;
        float a1 = mat(Noise1AlphaMultiply) * l.noise1, a2 = mat(Noise2AlphaMultiply) * l.noise2;
        float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - a1) + a1, mat(Noise2AlphaLerpToWhite) * (1.0 - a2) + a2);
        float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
        float layer = (l.emNoise - noise) * mat(FresnelAlphaInfluence) + noise;
        float base = mat(ChrVfxLayerAlphaLerp) * (coverage - 1.0) + 1.0;

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        h.surface.roughness = lerp(rough * (1.0 - wet * 0.600000024), 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emMask + glow) + (layerEm - emMask) * l.emWeight) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(saturate(abs(dot(vd, g)) * 10.0) * ((layer - base) * l.mask + base), i.position().xy);
        float hn = hairNoise(i.texcoord12().xy);
        h.strand = NpcHairUv2.strand(float2(hn + 0.219520003, hn + 1.0), normalize(h.surface.viewNormal), t, bitangent, i);
        h.shading = hairShading(0.0627451017);
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
