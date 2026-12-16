// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The bandaged monsters (`monster_opaque_bandages`): the plain monster surface with a
// stain wrapped around the bounds on an axis of the material's choice, the blood on a map
// of its own, the occlusion from the vertex colour, and a fuzzy sheen off a mask.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The stain: the blood map laid around the bounds about the chosen axis (x, y or z by
/// the axes' turn), mirrored when the material inverts it.
float monsterBandageStain(float4 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 o = obj.xyz, lo = actor::boundsMin().xyz, hi = actor::boundsMax().xyz;
    float3 p = dir == 1.0 ? o.zxy
             : dir == 2.0 ? o.yzx
             : o;
    float3 a = dir == 1.0 ? lo.zxy
             : dir == 2.0 ? lo.yzx
             : lo;
    float3 b = dir == 1.0 ? hi.zxy
             : dir == 2.0 ? hi.yzx
             : hi;
    p = mat(InvertCylindricalUVs) > 0.5 ? -p : p;
    float3 f = (p - a) / (b - a);
    float angle = angleTurns(f.y * 2.0 - 1.0, f.x * 2.0 - 1.0);
    float height = 1.0 - f.z;
    // The gradient follows the angle folded at 0.25 and 0.75, as the blood's does.
    float folded = seamlessTurns(angle);
    float2 grad = float2(folded, height);
    return saturate(tex159.SampleGrad(d4Sampler0, float2(angle, height), ddxCoarse(grad), ddyCoarse(grad)).x);
}

/// Metal and the emissive map in TEXCOORD12, albedo and the normal in 13, the emissive
/// colour in 14's xy; the fuzz mask on the first UV set.
public struct MonsterBandages : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float ao = i.color0().x * asfloat(0x3EB33334u) + 0.649999976;

        float2 baseRaw = sampleMap(normal, i.texcoord13().zw).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);

        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord12().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().xy, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex160, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = sampleMap(metal, i.texcoord12().xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);

        float4 a = sampleMap(albedo, i.texcoord13().xy);
        float3 base = lerp(a.xyz, mat(BloodColor).xyz, monsterBandageStain(objectPos));
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = blood.albedo(color);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 frostViewNormal = mul(frostNormal, tbn);
        float3 n = normalize(frostViewNormal);
        float glow = actor::rimGlow(n, actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();
        color = lerp(actor::darkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);

        float roughWet = blood.roughness(sampleMap(roughness, uv0.xy).x) * wet.smoothing(metalness);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = lerp(actor::clothFuzz(color, viewDir, n, mat(FuzzyShadingEffect), mat(FuzzyShadingPower)), color,
                        saturate(1.0 - sampleMap(tex108, uv0.xy).x));
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = frostViewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         blood.emissionScale() * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = a.w;
        return s;
    }
};
