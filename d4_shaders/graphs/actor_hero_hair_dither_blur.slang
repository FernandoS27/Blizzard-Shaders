// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' checkered hair (`hero_hair_ditherBlur`): `hero_hair_high` without the
// emissive maps, its strands kept every other pixel in a checker in place of the dither.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The albedo and the gradient on the first UV, the flow and AO in TEXCOORD11, the noise
/// and the normal in 12.
public struct HeroHairDitherBlur<V : IClipVolume> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, i.texcoord12().zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float blood = d4ActorBlood(tex161, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float4 albedoMap = d4Sample(albedo, uv0);
        float3 color = albedoMap.xyz *
                       heroHairDye(8u, d4SmoothCurve(saturate(grad * 2.0)), d4SmoothCurve(saturate((grad - 0.5) * 2.0)));
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        float wet = d4ActorWetness();
        float ao = d4Sample(ao, i.texcoord11().zw).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        color = d4HairWetFrosted(color, wet, frost);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float rough = d4WetHairRoughness(d4BloodiedRoughness(hairRoughness(0.0), blood), wet);

        D4ActorHair h;
        h.surface.albedo = d4Highlighted(color, highlight);
        h.surface.roughness = d4FrostedRoughness(rough, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), hit.emission() + glow) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        float a = V.apply(albedoMap.w * i.color0().x, i);
        float edge = saturate(abs(dot(vd, g)) * 10.0);
        h.surface.alpha = ((edge * MountOpacityChecker.alpha(0.0, i)) * a) * mat(AlphaBrightnessGlobal);
        float2 w = hairStrandWeights(i.texcoord12().xy, i.texcoord11().xy);
        h.strand = w.x * t.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = d4HairShift();
        return h;
    }
};
