// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sea hag's hair (`seahag_hair_pbr_vertexAnimation`): the monsters' hair, its
// colours the dye's bytes alone, its strands along a flow map; cut by the clip volume.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The strands' colour from root through middle to tip, blended in the dye's bytes.
float3 seahagHairColor(float grad)
{
    float3 rootMid = lerp(hairDyeBytes(8u, 0u), hairDyeBytes(8u, 2u), d4SmoothCurve(saturate(grad * 2.0)));
    return ((hairDyeBytes(8u, 1u) - rootMid) * 0.00392156886) * d4SmoothCurve(saturate((grad - 0.5) * 2.0)) +
           rootMid * 0.00392156886;
}

/// As `monster_hair`, the normal in TEXCOORD12's zw, blood on texture 161; no death
/// darkening; the coverage clipped and brightened, the strands' flow in TEXCOORD14's zw.
public struct SeahagHair<V : IClipVolume> : ID4ActorHairGraph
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

        float ao = d4Sample(ao, i.texcoord11().xy).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float blood = d4ActorBlood(tex161, obj, mat(BloodinessBias), mat(BloodColor).w);
        // The rim glow's weight on the override colour.
        float height = d4BoundsHeight(obj);
        float overWeight = d4RimOverrideWeight(d4RimShape(normalize(nv), height), height);

        float4 albedoMap = d4Sample(albedo, uv0);
        float3 color = lerp(albedoMap.xyz * seahagHairColor(d4Sample(tex96, uv0).x), mat(BloodColor).xyz, blood);
        color = lerp(color, d4ActorOverrideColor().xyz, overWeight);
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4HairWetFrosted(color, wet, frost);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));

        D4ActorHair h;
        h.surface.albedo = d4Highlighted(color, highlight);
        h.surface.roughness = d4FrostedRoughness(d4WetHairRoughness(d4BloodiedRoughness(hairRoughness(0.0), blood), wet), frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        h.surface.emission = 0.0;
        h.surface.visible = true;
        float coverage = V.apply(albedoMap.w * i.color0().x, i) * saturate(abs(dot(vd, g)) * 10.0);
        h.surface.alpha = hairDither(coverage * mat(AlphaBrightnessGlobal), i.position().xy);
        h.strand = NpcHairUv2.strand(hairStrandWeights(i.texcoord11().zw, i.texcoord14().zw), normalize(h.surface.viewNormal), t,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = d4HairShift();
        return h;
    }
};
