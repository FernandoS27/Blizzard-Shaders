// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `worldboss_wanderingDeath_rockifyed`: the wandering death turned to stone. Two tiled
// rock layers (albedo, normal, roughness, metal and AO each) blend by TEXCOORD18.x,
// the albedo darkened and tinted by its y and z; the rest is the wandering death's
// tint layer, flash, glow and override colour (graphs/actor_world_boss.slang).

implementing d4_shaders;
using namespace diablo4;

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
    public static MonsterUvs uvs(Interpolants i)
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

public struct WorldBossRock : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = WorldBossLayoutRock.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), rock = i.texcoord18();
        float2 uvA = mat(LayeredTiling1) * i.texcoord15().xy, uvB = mat(LayeredTiling2) * i.texcoord15().zw;

        // The two rock layers, blended by rock.x.
        float2 na = rockNormal(sampleMap(tex49, uvA).xy), nb = rockNormal(sampleMap(tex50, uvB).xy);
        float3 n = lerp(float3(na, normalZ(na)),
                        float3(nb, normalZ(nb)), rock.x);
        float4 albedoMap = lerp(sampleMap(tex15, uvA), sampleMap(worldDye, uvB), rock.x);
        float roughMap = lerp(sampleMap(tex114, uvA).x, sampleMap(tex115, uvB).x, rock.x);
        float metalness = lerp(sampleMap(tex118, uvA).x, sampleMap(tex119, uvB).x, rock.x);
        float aoMap = lerp(sampleMap(tex122, uvA).x, sampleMap(tex123, uvB).x, rock.x);

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the tint layer's mask, the fresnel-weighted map and the colour.
        float2 layer = bossTintLayer(viewVec, viewNormal, mat(ZSwitchUVsetsColor1) == UvSet.Second ? i.texcoord13().zw : i.texcoord12().zw,
                                     float4(i.texcoord11().zw, i.texcoord12().xy),
                                     mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord17().xy : i.texcoord16().zw);
        float mask = layer.y;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        // The rock's albedo, darkened by rock.y and tinted toward grey-blue by rock.z.
        float3 stone = (albedoMap.xyz * (1.25 - rock.y * 0.600000024)) *
                       (rock.z * float3(0.852002025, 0.842719018, 0.753199995) + float3(0.147998005, 0.157280996, 0.246800005));
        float3 color = lerp(lerp(stone, mat(ColorTint).xyz, layer.x), emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(viewVec, normalize(viewNormal)))));
        float emission = hit.emission() + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = lerp((highlight * 0.25) * actor::highlightColor() + color, over.xyz, over.w * glow);
        s.roughness = max(roughMap, layer.x) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = (aoMap * rock.w) * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = saturate(mat(AlphaScalar) * albedoMap.w);
        return s;
    }
};
