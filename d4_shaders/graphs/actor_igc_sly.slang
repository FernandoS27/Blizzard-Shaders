// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_SLY_fxRnD_monster_opaque_subsurface_pbr`: the monsters' skin with each map able to
// flow along a flow map, an emissive mask bump-offset by a height, a soul stone's
// dissolving glow, and the albedo raised to a power; no rim glow, override colour or AO
// multiplier.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 13's zw,
/// the emissive map in 14's xy, the emissive colour in 15's xy, AO and the subsurface mask
/// in 16.
public struct IgcSlyLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.normal = i.texcoord12().zw;
        u.translucency = i.texcoord13().zw;
        u.emissive = i.texcoord14().xy;
        u.emissiveColor = i.texcoord15().xy;
        u.ao = i.texcoord16().xy;
        u.subsurface = i.texcoord16().zw;
        u.dissolveNoise = i.texcoord13().xy;
        u.dissolveSwipe = i.texcoord18().zw;
        return u;
    }
};

/// The flow: two phases half a cycle apart, each offsetting the UV along the flow map,
/// blended by the distance from the cycle's middle.
struct IgcSlyFlow
{
    float2 offA, offB;
    float w;

    static IgcSlyFlow make(Interpolants i)
    {
        float2 flow = sampleMap(tex88, i.texcoord17().zw).xy * 2.0 - 1.0;
        float strength = sampleMap(tex107, i.texcoord14().zw).x;
        float phase = scene::time() * mat(FlowSpeed);
        float a = frac(phase), b = frac(phase + 0.5);
        float2 off = float2(-((flow.x * strength) * mat(UVDistortionGlobalStrength)),
                            (strength * flow.y) * mat(UVDistortionGlobalStrength));
        IgcSlyFlow f;
        f.offA = a * off;
        f.offB = b * off;
        f.w = abs(a * 2.0 - 1.0);
        return f;
    }
};

float3 igcSlyNormal(float2 uv)
{
    return unpackNormal(sampleMap(normal, uv).xy);
}

public struct IgcSlySkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = IgcSlyLayout.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;
        IgcSlyFlow f = IgcSlyFlow.make(i);

        float3 n = mat(FunctionIGCToggleFlowNormal) > 0.5
                       ? lerp(igcSlyNormal(f.offA + uv.normal), igcSlyNormal(f.offB + uv.normal), f.w)
                       : igcSlyNormal(uv.normal);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(n, tbn);

        float3 mp = -viewPos;
        float3 vd = normalize(mp);
        float3 viewVec = normalize(vd);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, vd);

        // The emissive mask's UV: dithered, then offset along the view in tangent space.
        float3 tanView = tangentView(mp, geomNormal, tangent);
        float rv = rsqrt(dot(tanView, tanView));
        float height = (mat(FunctionIGCBumpHeight) - 0.5) * mat(FunctionIGCHeightRatio);
        float2 dither = sampleMap(tex48, i.texcoord15().zw).xy * 2.0 - 1.0;
        float intensity = mat(FunctionIGCBumpOffsetNormalDitherIntensity);
        float2 bump = float2((intensity * dither.x + i.texcoord15().z) + (height * tanView.x) * rv,
                             (intensity * dither.y + i.texcoord15().w) - (height * tanView.y) * rv);
        float2 uvMask = i.texcoord17().xy;
        float emMask = mat(FunctionIGCToggleFlowEmissive) > 0.5
                           ? lerp(sampleMap(tex86, (f.offA + uvMask) + bump).x, sampleMap(tex86, (f.offB + uvMask) + bump).x, f.w)
                           : sampleMap(tex86, bump + uvMask).x;

        // The soul stone: its map glowing as its dissolve runs.
        float stone = saturate((mat(IGCEmissiveSoulStoneDissolveAnim) * 2.0 - 1.0) +
                               saturate(powExp2(sampleMapWith(tex94, dissolveSampler, i.texcoord18().zw).x, mat(AlphaDissolvePowerMax))));
        float mask = mat(IGCEmissivePerShotMult) *
                     ((sampleMap(tex99, i.texcoord13().xy).x * stone) * mat(IGCEmissiveSoulStoneAnimMult) + emMask);

        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(FunctionIGCToggleFlowMetalness) > 0.5 ? sampleMap(metal, f.offA + uv.metal).x
                                                                   : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0) *
                       (1.0 - sampleMap(tex145, uv.subsurface).x)) *
                      actor::surfaceState().y);

        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float4 albedoA = sampleMap(albedo, f.offA + uv.albedo), albedoB = sampleMap(albedo, f.offB + uv.albedo);
        float bloat = sampleMap(tex98, i.texcoord12().xy).x;
        float3 base = mat(FunctionIGCToggleFlowColor) > 0.5
                          ? lerp(albedoA.xyz, albedoB.xyz, f.w)
                          : albedoMap.xyz * ((1.0 - bloat) * mat(FunctionIGCNoiseEmissiveBloat1) + bloat);
        float3 color = lerp(base, emColor, emLerp);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        // Dead: darker over the darkening's duration, unless held off.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        float2 uvRough = i.texcoord18().xy;
        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5
                          ? lerp(sampleMap(roughness, f.offA + uvRough).x, sampleMap(roughness, f.offB + uvRough).x, f.w)
                          : sampleMap(roughness, uvRough).x;

        actor::Surface s;
        s.albedo = powExp2(actor::darkenAndHighlight(color, death, highlight), mat(Power)) * mat(ColorIntensity);
        s.roughness = blood.roughness(rough) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = mat(FunctionIGCToggleFlowAO) > 0.5 ? lerp(sampleMap(ao, f.offA + uv.ao).x, sampleMap(ao, f.offB + uv.ao).x, f.w)
                                                  : sampleMap(ao, uv.ao).x;
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                 blood.emissionScale() +
                             hit.emission()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = mat(FunctionIGCToggleFlowAlpha) > 0.5 ? lerp(albedoA.w, albedoB.w, f.w) : albedoMap.w;
        return s;
    }
};
