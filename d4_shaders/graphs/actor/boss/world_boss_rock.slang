// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `worldboss_wanderingDeath_rockifyed`: the wandering death turned to stone. Two tiled
// rock layers (albedo, normal, roughness, metal and AO each) blend by TEXCOORD18.x,
// the albedo darkened and tinted by its y and z; the rest is the wandering death's
// tint layer, flash, glow and override colour (graphs/actor/boss/world_boss.slang).

#include "prelude.slangh"
__include "graphs/actor/boss/vampire";

/// The stone's shade by the rock's y, and its colour by the rock's z.
static const float kRockShade = 1.25;
static const float kRockShadeByY = 0.6;
static const float3 kRockStone = float3(0.852002, 0.842719, 0.7532);
static const float3 kRockStoneBase = float3(0.147998, 0.157281, 0.2468);

/// The translucency in TEXCOORD11's xy, the emissive maps in its zw and 12's zw, the
/// subsurface mask in 16's xy.
public struct WorldBossLayoutRock : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord11(), u.translucency, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord12().zw;
        u.subsurface = i.texcoord16().xy;
        return u;
    }
};

float2 rockNormal(float2 texel)
{
    return toSigned(texel);
}

struct WorldBossRockUvs
{
    float2 layer1, layer2, tint, tintSecond, layered1, layered2, mask, maskSecond;
    float4 rock;
    [ForceInline] __init(Interpolants i)
    {
        layer1 = i.texcoord11().zw;
        split(i.texcoord12(), layer2, tint);
        tintSecond = i.texcoord13().zw;
        split(i.texcoord15(), layered1, layered2);
        mask = i.texcoord16().zw;
        maskSecond = i.texcoord17().xy;
        rock = i.texcoord18();
    }
};

public struct WorldBossRock : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        WorldBossRockUvs uvs = WorldBossRockUvs(i);
        MonsterUvs uv = WorldBossLayoutRock.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 objectPos = px.objectPos, rock = uvs.rock;
        float2 uvA = mat(LayeredTiling1) * uvs.layered1, uvB = mat(LayeredTiling2) * uvs.layered2;

        // The two rock layers, blended by rock.x.
        float2 na = rockNormal(sampleMap(actor::rockNormalMap, uvA).xy),
                    nb = rockNormal(sampleMap(actor::rockNormal2Map, uvB).xy);
        float3 n = lerp(float3(na, normalZ(na)),
                        float3(nb, normalZ(nb)), rock.x);
        float4 albedoMap = lerp(sampleMap(actor::rockAlbedoMap, uvA), sampleMap(worldDye, uvB), rock.x);
        float roughMap = lerp(sampleMap(actor::rockRoughnessMap, uvA).x, sampleMap(actor::rockRoughness2Map, uvB).x,
                              rock.x);
        float metalness = lerp(sampleMap(actor::rockMetalMap, uvA).x, sampleMap(actor::rockMetal2Map, uvB).x, rock.x);
        float aoMap = lerp(sampleMap(actor::rockAoMap, uvA).x, sampleMap(actor::rockAo2Map, uvB).x, rock.x);

        float3 viewNormal = mul(n, px.tbn);

        // Emission: the tint layer's mask, the fresnel-weighted map and the colour.
        float2 layer = bossTintLayer(px.viewVec, viewNormal, mat(ZSwitchUVsetsColor1) == UvSet.Second ?
                                     uvs.tintSecond : uvs.tint,
                                     float4(uvs.layer1, uvs.layer2),
                                     mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uvs.maskSecond :
                                     uvs.mask);
        float mask = layer.y;
        float emMap = actor::emissiveMap(uv.maps.emissive, px.gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.maps.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos)));

        // The rock's albedo, darkened by rock.y and tinted toward grey-blue by rock.z.
        float3 stone = (albedoMap.xyz * (kRockShade - rock.y * kRockShadeByY)) *
                       (rock.z * kRockStone + kRockStoneBase);
        float3 color = lerp(lerp(stone, mat(ColorTint).xyz, layer.x), emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) *
                               log2(1.0 - abs(dot(px.viewVec, normalize(viewNormal)))));
        float emission = hit.emission() + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = rim.over((highlight * kHighlightWeight) * actor::highlightColor() + color);
        s.roughness = max(roughMap, layer.x) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = (aoMap * rock.w) * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         viewExposure() +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = saturate(mat(AlphaScalar) * albedoMap.w);
        return s;
    }
};
