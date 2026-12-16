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

float2 rockNormal(float2 texel)
{
    return texel * 2.0 - 1.0;
}

public struct WorldBossRock : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = WorldBossLayoutRock.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), rock = i.texcoord18();
        float2 uvA = mat(LayeredTiling1) * i.texcoord15().xy, uvB = mat(LayeredTiling2) * i.texcoord15().zw;

        // The two rock layers, blended by rock.x.
        float2 na = rockNormal(d4Sample(tex49, uvA).xy), nb = rockNormal(d4Sample(tex50, uvB).xy);
        float3 n = lerp(float3(na, d4NormalZ(na)),
                        float3(nb, d4NormalZ(nb)), rock.x);
        float4 albedoMap = lerp(d4Sample(tex15, uvA), d4Sample(worldDye, uvB), rock.x);
        float roughMap = lerp(d4Sample(tex114, uvA).x, d4Sample(tex115, uvB).x, rock.x);
        float metalness = lerp(d4Sample(tex118, uvA).x, d4Sample(tex119, uvB).x, rock.x);
        float aoMap = lerp(d4Sample(tex122, uvA).x, d4Sample(tex123, uvB).x, rock.x);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Emission: the tint layer's mask, the fresnel-weighted map and the colour.
        float2 layer = bossTintLayer(v, nv, mat(ZSwitchUVsetsColor1) == 1.0 ? i.texcoord13().zw : i.texcoord12().zw,
                                     float4(i.texcoord11().zw, i.texcoord12().xy),
                                     mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord17().xy : i.texcoord16().zw);
        float mask = layer.y;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 hf = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // The rock's albedo, darkened by rock.y and tinted toward grey-blue by rock.z.
        float3 stone = (albedoMap.xyz * (1.25 - rock.y * 0.600000024)) *
                       (rock.z * float3(0.852002025, 0.842719018, 0.753199995) + float3(0.147998005, 0.157280996, 0.246800005));
        float3 color = lerp(lerp(stone, mat(ColorTint).xyz, layer.x), emColor, emLerp);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlight = exp2((hf.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(v, normalize(nv)))));
        float emission = hit.emission() + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp((highlight * 0.25) * d4HighlightColor() + color, over.xyz, over.w * glow);
        s.roughness = max(roughMap, layer.x) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = (aoMap * rock.w) * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (emission + (highlight * (1.0 - emission)) * d4LumaRec709(d4HighlightColor())) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = saturate(mat(AlphaScalar) * albedoMap.w);
        return s;
    }
};
