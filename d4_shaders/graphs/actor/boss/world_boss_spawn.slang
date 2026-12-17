// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The abyss lord's spawn (`worldBoss_abysslord_boss_spawn`): the world boss's skin under
// a layer wrapped around its bounds, two normal maps scrolling up and down it. A
// dissolve map shows the layer: near black where the emissive mask is low, its
// normals bent in, its fresnel glowing, the skin's translucency and metal gone.

#include "prelude.slangh"

/// The spawn's turn about z (its cosine and sine), the scroll, the dissolve's power, the
/// dark it shows, the layer's start and the shown roughness.
static const float kSpawnTurnCos = asfloat(0x3F4D1857u);
static const float kSpawnTurnSin = asfloat(0x3F1934AEu);
static const float kSpawnScroll = 0.6;
static const float kSpawnDissolvePower = 8.0;
static const float3 kSpawnDark = float3(0.000638, 0.002932, 2.30000005e-05);
static const float kSpawnLayerStart = 0.6;
static const float kSpawnRoughness = 0.1;

/// The layer: its normal (tangent space) and how much it shows, the dissolve to the 8th.
struct AbyssLordLayer
{
    float3 normal;
    float shown;
};

AbyssLordLayer abyssLordLayer(Interpolants i)
{
    // The bounds' angle, the object turned by a fixed angle about z, and the height.
    actor::Pixel px = actor::Pixel(i);
    float4 turned = float4(px.objectPos.y * kSpawnTurnCos - px.objectPos.x * kSpawnTurnSin,
                           px.objectPos.y * -kSpawnTurnSin - px.objectPos.x * kSpawnTurnCos,
                           px.objectPos.z, px.objectPos.w);
    float u = actor::boundsAngle(turned) * mat(Layer1UScale);
    float v = mat(Layer1VScale) * (1.0 - actor::boundsAt(px.objectPos, 2));
    float scroll = scene::time() * kSpawnScroll;
    float angle = matOn(UseRandomRotation) ? 0.0 : mat(Rotation);
    float sinRot = sin(angle), cosRot = cos(angle);
    float uSigned = toSigned(u);
    float up = toSigned((scroll + v));
    float down = toSigned((v - scroll));
    float2 uvUp = float2((uSigned * cosRot - up * sinRot) * 0.5 + 0.5, (uSigned * sinRot + cosRot * up) * 0.5 + 0.5);
    float2 uvDown = float2((uSigned * cosRot - sinRot * down) * 0.5 + 0.5, (cosRot * down + uSigned * sinRot) * 0.5 +
                           0.5);

    float noise =
        saturate(powExp2(sampleMapWith(actor::dissolveSwipeMap, dissolveSampler, uvUp).x, mat(AlphaDissolvePowerMax)));
    float dissolve = saturate(toSigned(mat(AlphaDissolve)) + noise);

    float2 downXy = toSigned(sampleMap(actor::downNormalMap, uvDown).xy);
    float downZ = normalZ(downXy);
    float2 upXy = toSigned(sampleMap(actor::upNormalMap, uvUp).xy);
    float upZ = normalZ(upXy);

    AbyssLordLayer o;
    o.normal = normalize(float3(upXy.x * downZ + upZ * downXy.x, upXy.y * downZ + upZ * downXy.y, upZ * downZ));
    o.shown = powExp2(dissolve, kSpawnDissolvePower);
    return o;
}

/// Metal and albedo in TEXCOORD10, AO and the normal in 11, the layer's mask and the
/// translucency in 12, the emissive maps in 13.
public struct AbyssLordSpawnLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord10(), u.maps.metal, u.maps.albedo);
        split(i.texcoord11(), u.maps.ao, u.maps.normal);
        u.translucency = i.texcoord12().zw;
        split(i.texcoord13(), u.maps.emissive, u.maps.emissiveColor);
        return u;
    }
};

/// Translucent everywhere but where the layer shows.
public struct AbyssLordSpawnTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float3 translucent = MonsterTranslucency<AbyssLordSpawnLayout>.color(i);
        return translucent - translucent * abyssLordLayer(i).shown;
    }
};

struct AbyssLordSpawnUvs
{
    float2 emissiveMask;
    [ForceInline] __init(Interpolants i) { emissiveMask = i.texcoord12().xy; }
};

public struct AbyssLordSpawn : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        AbyssLordSpawnUvs uvs = AbyssLordSpawnUvs(i);
        MonsterUvs uv = AbyssLordSpawnLayout.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        AbyssLordLayer layer = abyssLordLayer(i);
        float shown = layer.shown;

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 layerN = layer.normal;
        float3 bent =
            normalize(float3(layerN.x * n.z + layerN.z * n.x, layerN.y * n.z + layerN.z * n.y, layerN.z * n.z));
        float3 viewNormal = mul((bent - n) * shown + n, px.tbn);

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        // The layer's own fresnel, its inverse switched on by the material's.
        float layerFresnel = actor::fresnel(dot(px.viewVec, normalize(mul(layerN, px.tbn))), mat(FresnelDoubleSided),
                                            mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float layerGlow = mat(Emissive) *
                          invertBy(layerFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float layerMask = sampleMap(emissiveMaskMap, uvs.emissiveMask).x;

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * shown;
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        // Under the layer the colour goes near black where its mask is low.
        float3 dark = kSpawnDark;
        float3 color = em.over(sampleMap(albedo, uv.maps.albedo).xyz);
        color = ((dark - color) + saturate(layerMask - kSpawnLayerStart) * (color - dark)) * shown + color;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) *
                               log2(1.0 - abs(dot(px.viewVec, normalize(viewNormal)))));
        float skinGlow = em.term();
        float emission = (((layerGlow - skinGlow) + layerMask * (skinGlow - layerGlow)) * shown + skinGlow) +
                         hit.emission();

        actor::Surface s;
        s.albedo = rim.over((highlight * kHighlightWeight) * actor::highlightColor() + color);
        s.roughness = lerp(sampleMap(roughness, px.uv0.xy).x, kSpawnRoughness, shown) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         viewExposure() +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
