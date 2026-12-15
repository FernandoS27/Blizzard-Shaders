// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// An NPC's hair eaten by a layered dissolve (`npc_hair_layeredDissolve`): `npc_hair`'s
// strands under three bands of colour, the dissolve's glow on the emission and its cut
// on the dithered coverage.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The dissolve, the mask in TEXCOORD11's zw and the map on the material's choice of UV.
float npcHairLayeredDissolve(D4Interpolants i)
{
    float4 obj = i.texcoord7();
    float method = mat(DissolveUVMethod);
    float2 uv = method == 0.0 ? i.texcoord14().zw
              : method == 2.0 ? i.texcoord11().xy
                              : float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
    return saturate((mat(AlphaDissolve) * 2.0 - 1.0) + d4Sample(tex94, uv).x * d4Sample(tex97, i.texcoord11().zw).x);
}

/// AO in TEXCOORD12's xy, the noise in 11's zw, the emissive mask and flow in 13, the
/// emissive colour in 14's xy; the edge mask's amount fixed as `_uv2Color`'s.
public struct NpcHairLayeredUvs : INpcHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float roughnessMap(D4Interpolants i) { return 0.0; }
    public static float coverage(float albedoAlpha, D4Interpolants i) { return albedoAlpha * i.color0().x; }
    public static float edge(float facing) { return saturate(facing * 10.0); }
    public static float3 strand(float2 w, float3 n, float4 t, float3 bitangent, D4Interpolants i)
    {
        return w.x * t.xyz + bitangent * w.y;
    }
    public static float2 strandWeights(D4Interpolants i) { return hairStrandWeights(noiseUv(i), flowUv(i)); }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
    public static float emissive(float emMask) { return npcHairEmissive(emMask); }
    public static float reflectance() { return hairReflectance(); }
};

/// NpcHair's surface, the tinted strands shown past the third band.
public struct NpcHairLayered : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, NpcHairLayeredUvs.normalUv(i)).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float ao = d4Sample(ao, NpcHairLayeredUvs.aoUv(i)).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float emMask = d4Sample(tex86, NpcHairLayeredUvs.emissiveMaskUv(i)).x;

        float dissolve = npcHairLayeredDissolve(i);
        float first = saturate(ceil(dissolve + mat(DissolveLayer1Thickness)));
        float inner = dissolve + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness));
        float second = saturate(ceil(inner));
        float third = saturate(ceil(inner + mat(DissolveLayer3Thickness)));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz, second);
        float3 color = lerp(band, NpcHairLayeredUvs.emissiveTint(albedoMap.xyz * hair, emMask, i), third);

        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        h.surface.roughness = lerp(hairRoughness(NpcHairLayeredUvs.roughnessMap(i)) * (1.0 - wet * 0.600000024), 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (NpcHairLayeredUvs.emissive(emMask) + glow) + mat(DissolveEmissiveIntensity) * (1.0 - second)) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(NpcHairLayeredUvs.coverage(albedoMap.w, i) * NpcHairLayeredUvs.edge(abs(dot(vd, g))), i.position().xy) *
                          saturate(ceil(npcHairLayeredDissolve(i)));
        h.strand = NpcHairLayeredUvs.strand(NpcHairLayeredUvs.strandWeights(i), normalize(h.surface.viewNormal), t, bitangent, i);
        h.shading = hairShading(NpcHairLayeredUvs.reflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
