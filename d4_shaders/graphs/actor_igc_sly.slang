// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_SLY_fxRnD_monster_opaque_subsurface_pbr`: the monsters' skin with each map able to
// flow along a flow map, an emissive mask bump-offset by a height, a soul stone's
// dissolving glow, and the albedo raised to a power; no rim glow, override colour or AO
// multiplier.

implementing d4_shaders;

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
    public static MonsterUvs uvs(D4Interpolants i)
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

    static IgcSlyFlow make(D4Interpolants i)
    {
        float2 flow = d4Sample(tex88, i.texcoord17().zw).xy * 2.0 - 1.0;
        float strength = d4Sample(tex107, i.texcoord14().zw).x;
        float phase = d4Time() * mat(FlowSpeed);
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
    return d4UnpackNormal(d4Sample(normal, uv).xy);
}

public struct IgcSlySkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = IgcSlyLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;
        IgcSlyFlow f = IgcSlyFlow.make(i);

        float3 n = mat(FunctionIGCToggleFlowNormal) > 0.5
                       ? lerp(igcSlyNormal(f.offA + uv.normal), igcSlyNormal(f.offB + uv.normal), f.w)
                       : igcSlyNormal(uv.normal);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 mp = -p;
        float3 vd = normalize(mp);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The emissive mask's UV: dithered, then offset along the view in tangent space.
        float3 vt = d4TangentView(mp, g, t);
        float rv = rsqrt(dot(vt, vt));
        float height = (mat(FunctionIGCBumpHeight) - 0.5) * mat(FunctionIGCHeightRatio);
        float2 dither = d4Sample(tex48, i.texcoord15().zw).xy * 2.0 - 1.0;
        float intensity = mat(FunctionIGCBumpOffsetNormalDitherIntensity);
        float2 bump = float2((intensity * dither.x + i.texcoord15().z) + (height * vt.x) * rv,
                             (intensity * dither.y + i.texcoord15().w) - (height * vt.y) * rv);
        float2 uvMask = i.texcoord17().xy;
        float emMask = mat(FunctionIGCToggleFlowEmissive) > 0.5
                           ? lerp(d4Sample(tex86, (f.offA + uvMask) + bump).x, d4Sample(tex86, (f.offB + uvMask) + bump).x, f.w)
                           : d4Sample(tex86, bump + uvMask).x;

        // The soul stone: its map glowing as its dissolve runs.
        float stone = saturate((mat(IGCEmissiveSoulStoneDissolveAnim) * 2.0 - 1.0) +
                               saturate(d4Pow(d4SampleWith(tex94, dissolveSampler, i.texcoord18().zw).x, mat(AlphaDissolvePowerMax))));
        float mask = mat(IGCEmissivePerShotMult) *
                     ((d4Sample(tex99, i.texcoord13().xy).x * stone) * mat(IGCEmissiveSoulStoneAnimMult) + emMask);

        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(FunctionIGCToggleFlowMetalness) > 0.5 ? d4Sample(metal, f.offA + uv.metal).x
                                                                   : d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        float frost = (d4FrostCoverFlat(vertexMask, obj, uv0) *
                       (1.0 - d4Sample(tex145, uv.subsurface).x)) *
                      d4ActorSurfaceState().y;

        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float4 albedoA = d4Sample(albedo, f.offA + uv.albedo), albedoB = d4Sample(albedo, f.offB + uv.albedo);
        float bloat = d4Sample(tex98, i.texcoord12().xy).x;
        float3 base = mat(FunctionIGCToggleFlowColor) > 0.5
                          ? lerp(albedoA.xyz, albedoB.xyz, f.w)
                          : albedoMap.xyz * ((1.0 - bloat) * mat(FunctionIGCNoiseEmissiveBloat1) + bloat);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        color = d4Frosted(color, frost);
        float3 highlight = d4HighlightColor() * highlightFresnel;

        // Dead: darker over the darkening's duration, unless held off.
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        float2 uvRough = i.texcoord18().xy;
        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5
                          ? lerp(d4Sample(roughness, f.offA + uvRough).x, d4Sample(roughness, f.offB + uvRough).x, f.w)
                          : d4Sample(roughness, uvRough).x;

        D4ActorSurface s;
        s.albedo = d4Pow(d4DarkenAndHighlight(color, death, highlight), mat(Power)) * mat(ColorIntensity);
        s.roughness = d4BloodiedRoughness(rough, blood) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(FunctionIGCToggleFlowAO) > 0.5 ? lerp(d4Sample(ao, f.offA + uv.ao).x, d4Sample(ao, f.offB + uv.ao).x, f.w)
                                                  : d4Sample(ao, uv.ao).x;
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(blood) +
                             hit.emission()) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = mat(FunctionIGCToggleFlowAlpha) > 0.5 ? lerp(albedoA.w, albedoB.w, f.w) : albedoMap.w;
        return s;
    }
};
