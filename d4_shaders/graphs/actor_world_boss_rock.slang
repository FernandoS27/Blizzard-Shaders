// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `worldboss_wanderingDeath_rockifyed`: the wandering death turned to stone. Two tiled
// rock layers (albedo, normal, roughness, metal and AO each) blend by TEXCOORD18.x,
// the albedo darkened and tinted by its y and z; the rest is the wandering death's
// tint layer, flash, glow and override colour (graphs/actor_world_boss.slang).

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The rock layers' metal (118, 119) and AO (122, 123) maps; their albedo, normal and
// roughness are 15, 49 and 114 for the first layer, 17, 50 and 115 for the second.
#ifdef D4_VK_BINDINGS
#define D4_ROCK_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_ROCK_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex118
#define D4_T_tex118 t0
#endif
#ifndef D4_T_tex119
#define D4_T_tex119 t0
#endif
#ifndef D4_T_tex122
#define D4_T_tex122 t0
#endif
#ifndef D4_T_tex123
#define D4_T_tex123 t0
#endif
D4_ROCK_ROLE(118)
D4_ROCK_ROLE(119)
D4_ROCK_ROLE(122)
D4_ROCK_ROLE(123)

/// The translucency in TEXCOORD11's xy, the emissive maps in its zw and 12's zw, the
/// subsurface mask in 16's xy.
public struct WorldBossLayoutRock : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.translucency = i.texcoord11().xy;
        u.emissive = i.texcoord11().zw;
        u.emissiveColor = i.texcoord12().zw;
        u.subsurface = i.texcoord16().xy;
        return u;
    }
};

float2 rockNormal(float2 m)
{
    return m * 2.0 - 1.0;
}

public struct WorldBossRock : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = WorldBossLayoutRock.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), rock = i.texcoord18();
        float2 uvA = mat(LayeredTiling1) * i.texcoord15().xy, uvB = mat(LayeredTiling2) * i.texcoord15().zw;

        // The two rock layers, blended by rock.x.
        float2 na = rockNormal(d4Sample(tex49, uvA).xy), nb = rockNormal(d4Sample(tex50, uvB).xy);
        float3 n = lerp(float3(na, sqrt(max(1.0 - na.x * na.x - na.y * na.y, 0.0))),
                        float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0))), rock.x);
        float4 albedoMap = lerp(d4Sample(tex15, uvA), d4Sample(worldDye, uvB), rock.x);
        float roughMap = lerp(d4Sample(tex114, uvA).x, d4Sample(tex115, uvB).x, rock.x);
        float metalness = lerp(d4Sample(tex118, uvA).x, d4Sample(tex119, uvB).x, rock.x);
        float aoMap = lerp(d4Sample(tex122, uvA).x, d4Sample(tex123, uvB).x, rock.x);

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Emission: the tint layer's mask, the fresnel-weighted map and the colour.
        float2 layer = bossTintLayer(v, nv, mat(ZSwitchUVsetsColor1) == 1.0 ? i.texcoord13().zw : i.texcoord12().zw,
                                     float4(i.texcoord11().zw, i.texcoord12().xy),
                                     mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord17().xy : i.texcoord16().zw);
        float mask = layer.y;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // The rock's albedo, darkened by rock.y and tinted toward grey-blue by rock.z.
        float3 stone = (albedoMap.xyz * (1.25 - rock.y * 0.600000024)) *
                       (rock.z * float3(0.852002025, 0.842719018, 0.753199995) + float3(0.147998005, 0.157280996, 0.246800005));
        float3 color = lerp(lerp(stone, mat(ColorTint).xyz, layer.x), emColor, emLerp);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float highlight = exp2((hf.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(v, normalize(nv)))));
        float emission = proximity * flashBoosted +
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp((highlight * 0.25) * d4HighlightColor() + color, over.xyz, over.w * glow);
        s.roughness = max(roughMap, layer.x) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = (aoMap * rock.w) * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (emission + (highlight * (1.0 - emission)) * d4LumaRec709(d4HighlightColor())) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = saturate(mat(AlphaScalar) * albedoMap.w);
        return s;
    }
};
