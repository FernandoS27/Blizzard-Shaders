// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The malignant boss's tubes (`boss_malignantTube_vertanim_opaque` and its alpha test):
// the vampire's tint layer, the emissive map coloured through a gradient and broken by
// a noise; no rim glow or override colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 14's zw,
/// the emissive map and its noise in 15, the subsurface mask in 18's zw, AO in 19's xy.
public struct MalignantTubeLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.normal = i.texcoord12().zw;
        u.translucency = i.texcoord14().zw;
        u.emissive = i.texcoord15().xy;
        u.subsurface = i.texcoord18().zw;
        u.ao = i.texcoord19().xy;
        return u;
    }
};

public struct MalignantTube : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MalignantTubeLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Where the albedo takes the tint colour: the tint map, or the masked second layer.
        float2 uvTint = mat(ZSwitchUVsetsColor1) == 1.0 ? i.texcoord17().zw : i.texcoord16().zw;
        float2 uvLayer = mat(ZSwitchUVsetsEmissive1) == 1.0 ? i.texcoord16().xy : i.texcoord15().xy;
        float2 uvMask = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord20().xy : i.texcoord19().zw;
        float tintMap = saturate(d4SampleWith(tex11, dissolveSampler, uvTint).x * mat(ColorTintIntensity));
        float mask = d4SampleWith(tex86, dissolveSampler, uvMask).x;
        float tint = (max(tintMap, mask * d4SampleWith(tex201, dissolveSampler, uvLayer).x) * mask) * mat(EmissiveToAlbedoLerp);

        // The emissive map, its fresnel flipped where the material asks, through the gradient.
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x *
                      d4InvertBy(emFresnel, d4Switch(mat(FresnelInverseEmissive)));
        float3 gradient = d4Sample(tex92, float2(saturate(emMap), mat(ColorGradientV))).xyz;
        float noise = d4SampleWith(tex202, dissolveSampler, i.texcoord15().zw).x;
        float emLerp = saturate(mat(EmissiveGradientMultiplier) * emMap) * noise;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, mat(ColorTint).xyz, tint);
        color = lerp(color, gradient * mat(EmissiveColor).xyz, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float glow = d4SampleWith(tex86, dissolveSampler, i.texcoord19().zw).x + (noise * emMap) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(max(d4Sample(roughness, i.texcoord20().zw).x, tint), blood) *
                      d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4BloodEmissionScale(blood) * glow + hit.emission()) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
