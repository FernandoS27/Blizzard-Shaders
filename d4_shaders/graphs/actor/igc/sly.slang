// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_SLY_fxRnD_monster_opaque_subsurface_pbr`: the monsters' skin with each map able to
// flow along a flow map, an emissive mask bump-offset by a height, a soul stone's
// dissolving glow, and the albedo raised to a power; no rim glow, override colour or AO
// multiplier.

#include "prelude.slangh"
/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 13's zw,
/// the emissive map in 14's xy, the emissive colour in 15's xy, AO and the subsurface mask
/// in 16.
public struct IgcSlyLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        split(i.texcoord11(), u.maps.metal, u.maps.albedo);
        u.maps.normal = i.texcoord12().zw;
        u.maps.emissive = i.texcoord14().xy;
        u.maps.emissiveColor = i.texcoord15().xy;
        split(i.texcoord16(), u.maps.ao, u.subsurface);
        split(i.texcoord13(), u.dissolveNoise, u.translucency);
        u.dissolveSwipe = i.texcoord18().zw;
        return u;
    }
};

/// The interpolants this file's graphs read, by the map or value each feeds.
struct SlyUvs
{
    [ForceInline] static float2 flowStrength(Interpolants i) { return i.texcoord14().zw; }
    [ForceInline] static float2 flow(Interpolants i) { return i.texcoord17().zw; }
    [ForceInline] static float vertexMask(Interpolants i) { return i.texcoord10().z; }
    [ForceInline] static float2 bloat(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] static float2 stoneEmissive(Interpolants i) { return i.texcoord13().xy; }
    [ForceInline] static float2 dither(Interpolants i) { return i.texcoord15().zw; }
    [ForceInline] static float2 mask(Interpolants i) { return i.texcoord17().xy; }
    [ForceInline] static float2 rough(Interpolants i) { return i.texcoord18().xy; }
    [ForceInline] static float2 dissolveSwipe(Interpolants i) { return i.texcoord18().zw; }
};

/// The flow: two phases half a cycle apart, each offsetting the UV along the flow map,
/// blended by the distance from the cycle's middle.
struct IgcSlyFlow
{
    float2 offA, offB;
    float w;

    static IgcSlyFlow make(Interpolants i)
    {
        float2 flow = toSigned(sampleMap(flowMap, SlyUvs.flow(i)).xy);
        float strength = sampleMap(actor::flowStrengthMap, SlyUvs.flowStrength(i)).x;
        float phase = scene::time() * mat(FlowSpeed);
        float a = frac(phase), b = frac(phase + 0.5);
        float2 off = float2(-((flow.x * strength) * mat(UVDistortionGlobalStrength)),
                            (strength * flow.y) * mat(UVDistortionGlobalStrength));
        IgcSlyFlow f;
        f.offA = a * off;
        f.offB = b * off;
        f.w = abs(toSigned(a));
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
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float vertexMask = SlyUvs.vertexMask(i);
        IgcSlyFlow f = IgcSlyFlow.make(i);

        float3 n = matOn(FunctionIGCToggleFlowNormal)
                       ? lerp(igcSlyNormal(f.offA + uv.maps.normal), igcSlyNormal(f.offB + uv.maps.normal), f.w)
                       : igcSlyNormal(uv.maps.normal);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(n, tbn);

        float3 mp = -px.viewPos;
        float3 vd = normalize(mp);
        float3 viewVec = normalize(vd);
        float gDotV = dot(viewVec, normalize(px.geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, px.geomNormal, vd);

        // The emissive mask's UV: dithered, then offset along the view in tangent space.
        float3 tanView = tangentView(mp, px.geomNormal, tangent);
        float rv = rsqrt(dot(tanView, tanView));
        float height = (mat(FunctionIGCBumpHeight) - 0.5) * mat(FunctionIGCHeightRatio);
        float2 dither = toSigned(sampleMap(actor::ditherMap, SlyUvs.dither(i)).xy);
        float intensity = mat(FunctionIGCBumpOffsetNormalDitherIntensity);
        float2 bump = float2((intensity * dither.x + SlyUvs.dither(i).x) + (height * tanView.x) * rv,
                             (intensity * dither.y + SlyUvs.dither(i).y) - (height * tanView.y) * rv);
        float2 uvMask = SlyUvs.mask(i);
        float emMask = matOn(FunctionIGCToggleFlowEmissive)
                           ? lerp(sampleMap(emissiveMaskMap, (f.offA + uvMask) + bump).x, sampleMap(emissiveMaskMap, (f.offB + uvMask) + bump).x, f.w)
                           : sampleMap(emissiveMaskMap, bump + uvMask).x;

        // The soul stone: its map glowing as its dissolve runs.
        float stone = saturate(toSigned(mat(IGCEmissiveSoulStoneDissolveAnim)) +
                               saturate(powExp2(sampleMapWith(actor::dissolveSwipeMap, dissolveSampler, SlyUvs.dissolveSwipe(i)).x, mat(AlphaDissolvePowerMax))));
        float mask = mat(IGCEmissivePerShotMult) *
                     ((sampleMap(actor::stoneEmissiveMap, SlyUvs.stoneEmissive(i)).x * stone) * mat(IGCEmissiveSoulStoneAnimMult) + emMask);

        float emMap = actor::emissiveMap(uv.maps.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(px.objectPos, uv.maps.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = px.blood();
        actor::HitFlash hit = actor::HitFlash(flash, px.viewPos);
        float metalMap = matOn(FunctionIGCToggleFlowMetalness) ? sampleMap(metal, f.offA + uv.maps.metal).x
                                                                   : sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        actor::Frost frost =
            actor::Frost((actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) *
                          (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x)) * actor::surfaceState().y);

        float4 albedoMap = sampleMap(albedo, uv.maps.albedo);
        float4 albedoA = sampleMap(albedo, f.offA + uv.maps.albedo), albedoB = sampleMap(albedo, f.offB + uv.maps.albedo);
        float bloat = sampleMap(actor::bloatMap, SlyUvs.bloat(i)).x;
        float3 base = matOn(FunctionIGCToggleFlowColor)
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

        float2 uvRough = SlyUvs.rough(i);
        float rough = matOn(FunctionIGCToggleFlowRoughness)
                          ? lerp(sampleMap(roughness, f.offA + uvRough).x, sampleMap(roughness, f.offB + uvRough).x, f.w)
                          : sampleMap(roughness, uvRough).x;

        actor::Surface s;
        s.albedo = powExp2(actor::darkenAndHighlight(color, death, highlight), mat(Power)) * mat(ColorIntensity);
        s.roughness = blood.roughness(rough) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = matOn(FunctionIGCToggleFlowAO) ? lerp(sampleMap(ao, f.offA + uv.maps.ao).x, sampleMap(ao, f.offB + uv.maps.ao).x, f.w)
                                                  : sampleMap(ao, uv.maps.ao).x;
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight,
                                    ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                    blood.emissionScale() + hit.emission());
        s.visible = fadeKept(i);
        s.alpha = matOn(FunctionIGCToggleFlowAlpha) ? lerp(albedoA.w, albedoB.w, f.w) : albedoMap.w;
        return s;
    }
};
