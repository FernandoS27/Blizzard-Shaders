// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The bandaged monsters (`monster_opaque_bandages`): the plain monster surface with a
// stain wrapped around the bounds on an axis of the material's choice, the blood on a map
// of its own, the occlusion from the vertex colour, and a fuzzy sheen off a mask.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The stain: the blood map laid around the bounds about the chosen axis (x, y or z by
/// the axes' turn), mirrored when the material inverts it.
float monsterBandageStain(float4 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 o = obj.xyz, lo = d4BoundsMin().xyz, hi = d4BoundsMax().xyz;
    float3 p = dir == 1.0 ? o.zxy : (dir == 2.0 ? o.yzx : o);
    float3 a = dir == 1.0 ? lo.zxy : (dir == 2.0 ? lo.yzx : lo);
    float3 b = dir == 1.0 ? hi.zxy : (dir == 2.0 ? hi.yzx : hi);
    p = mat(InvertCylindricalUVs) > 0.5 ? -p : p;
    float3 f = (p - a) / (b - a);
    float angle = d4AngleTurns(f.y * 2.0 - 1.0, f.x * 2.0 - 1.0);
    float height = 1.0 - f.z;
    // The gradient follows the angle folded at 0.25 and 0.75, as the blood's does.
    float folded = d4SeamlessTurns(angle);
    float2 grad = float2(folded, height);
    return saturate(tex159.SampleGrad(d4Sampler0, float2(angle, height), d4DdxCoarse(grad), d4DdyCoarse(grad)).x);
}

/// Metal and the emissive map in TEXCOORD12, albedo and the normal in 13, the emissive
/// colour in 14's xy; the fuzz mask on the first UV set.
public struct MonsterBandages : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float ao = i.color0().x * asfloat(0x3EB33334u) + 0.649999976;

        float2 nbRaw = d4Sample(normal, i.texcoord13().zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nf = d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj);

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord12().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord14().xy, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex160, obj, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float metalness = metalMap - metalMap * blood;
        float wet = d4ActorWetness();

        float4 a = d4Sample(albedo, i.texcoord13().xy);
        float3 base = lerp(a.xyz, mat(BloodColor).xyz, monsterBandageStain(obj));
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = hit.over(color);
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float3 nvf = mul(nf, tbn);
        float3 n = normalize(nvf);
        float glow = d4ActorRimGlow(n, d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        color = lerp(d4DarkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);

        float roughWet = d4BloodiedRoughness(d4Sample(roughness, uv0.xy).x, blood) * d4WetRoughness(metalness, wet);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp(d4ClothFuzz(color, vd, n, mat(FuzzyShadingEffect), mat(FuzzyShadingPower)), color,
                        saturate(1.0 - d4Sample(tex108, uv0.xy).x));
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4BloodEmissionScale(blood) * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = a.w;
        return s;
    }
};
