// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The bandaged monsters (`monster_opaque_bandages`): the plain monster surface with a
// stain wrapped around the bounds on an axis of the material's choice, the blood on a map
// of its own, the occlusion from the vertex colour, and a fuzzy sheen off a mask.

#include "prelude.slangh"

/// The AO from the vertex colour (0.35 as the graph folds it).
static const float kBandagesAoScale = asfloat(0x3EB33334u);
static const float kBandagesAoBase = 0.65;

/// The stain: the blood map laid around the bounds about the chosen axis (x, y or z by
/// the axes' turn), mirrored when the material inverts it.
float monsterBandageStain(float4 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 o = obj.xyz, lo = actor::boundsMin().xyz, hi = actor::boundsMax().xyz;
    float3 p = dir == CylinderAxis.Y ? o.zxy
             : dir == CylinderAxis.X ? o.yzx
             : o;
    float3 a = dir == CylinderAxis.Y ? lo.zxy
             : dir == CylinderAxis.X ? lo.yzx
             : lo;
    float3 b = dir == CylinderAxis.Y ? hi.zxy
             : dir == CylinderAxis.X ? hi.yzx
             : hi;
    p = matOn(InvertCylindricalUVs) ? -p : p;
    float3 f = (p - a) / (b - a);
    float angle = angleTurns(toSigned(f.y), toSigned(f.x));
    float height = 1.0 - f.z;
    // The gradient follows the angle folded at 0.25 and 0.75, as the blood's does.
    float folded = seamlessTurns(angle);
    float2 grad = float2(folded, height);
    return saturate(actor::stainMap.SampleGrad(d4Sampler0, float2(angle, height), ddxCoarse(grad), ddyCoarse(grad)).x);
}

struct MonsterBandagesUvs
{
    float vertexMask;
    float2 metal, emissive, albedo, normal, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, emissive);
        split(i.texcoord13(), albedo, normal);
        emissiveColor = i.texcoord14().xy;
    }
};

/// Metal and the emissive map in TEXCOORD12, albedo and the normal in 13, the emissive
/// colour in 14's xy; the fuzz mask on the first UV set.
public struct MonsterBandages : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterBandagesUvs uv = MonsterBandagesUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;
        float ao = i.color0().x * kBandagesAoScale + kBandagesAoBase;

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        actor::Blood blood = actor::Blood(actor::bloodMap2, px.objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);

        float4 a = sampleMap(albedo, uv.albedo);
        float3 base = lerp(a.xyz, mat(BloodColor).xyz, monsterBandageStain(px.objectPos));
        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = em.over(base);
        color = blood.albedo(color);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 frostViewNormal = mul(frostNormal, px.tbn);
        float3 n = normalize(frostViewNormal);
        actor::Rim rim = actor::Rim(actor::rimGlow(n, actor::boundsHeight(px.objectPos)));
        color = rim.over(actor::darkenAndHighlight(color, death, highlight));

        float roughWet = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        float emTerm = em.term();

        actor::Surface s;
        s.albedo = lerp(actor::clothFuzz(color, px.viewDir, n, mat(FuzzyShadingEffect), mat(FuzzyShadingPower)), color,
                        saturate(1.0 - sampleMap(actor::clothMaskMap, px.uv0.xy).x));
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = frostViewNormal;
        s.emission = actor::emitted(highlight, blood.emissionScale() *
                                    (skin ? mat(EmissiveMin) * (1.0 - emTerm) + emTerm : emTerm) + hit.emission()) +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = a.w;
        return s;
    }
};
