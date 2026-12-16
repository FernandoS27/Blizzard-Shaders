// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The abyss lord's spawn (`worldBoss_abysslord_boss_spawn`): the world boss's skin under
// a layer wrapped around its bounds, two normal maps scrolling up and down it. A
// dissolve map shows the layer: near black where the emissive mask is low, its
// normals bent in, its fresnel glowing, the skin's translucency and metal gone.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The layer: its normal (tangent space) and how much it shows, the dissolve to the 8th.
struct AbyssLordLayer
{
    float3 normal;
    float shown;
};

AbyssLordLayer abyssLordLayer(Interpolants i)
{
    // The bounds' angle, the object turned by a fixed angle about z, and the height.
    float4 objectPos = i.texcoord7();
    float4 turned = float4(objectPos.y * asfloat(0x3F4D1857u) - objectPos.x * asfloat(0x3F1934AEu),
                           objectPos.y * asfloat(0xBF1934AEu) - objectPos.x * asfloat(0x3F4D1857u), objectPos.z, objectPos.w);
    float u = actor::boundsAngle(turned) * mat(Layer1UScale);
    float v = mat(Layer1VScale) * (1.0 - actor::boundsAt(objectPos, 2));
    float scroll = scene::time() * 0.600000024;
    float angle = mat(UseRandomRotation) > 0.5 ? 0.0 : mat(Rotation);
    float sinRot = sin(angle), cosRot = cos(angle);
    float uSigned = u * 2.0 - 1.0;
    float up = (scroll + v) * 2.0 - 1.0;
    float down = (v - scroll) * 2.0 - 1.0;
    float2 uvUp = float2((uSigned * cosRot - up * sinRot) * 0.5 + 0.5, (uSigned * sinRot + cosRot * up) * 0.5 + 0.5);
    float2 uvDown = float2((uSigned * cosRot - sinRot * down) * 0.5 + 0.5, (cosRot * down + uSigned * sinRot) * 0.5 + 0.5);

    float noise = saturate(powExp2(sampleMapWith(tex94, dissolveSampler, uvUp).x, mat(AlphaDissolvePowerMax)));
    float dissolve = saturate((mat(AlphaDissolve) * 2.0 - 1.0) + noise);

    float2 downXy = sampleMap(tex52, uvDown).xy * 2.0 - 1.0;
    float downZ = normalZ(downXy);
    float2 upXy = sampleMap(tex50, uvUp).xy * 2.0 - 1.0;
    float upZ = normalZ(upXy);

    AbyssLordLayer o;
    o.normal = normalize(float3(upXy.x * downZ + upZ * downXy.x, upXy.y * downZ + upZ * downXy.y, upZ * downZ));
    o.shown = powExp2(dissolve, 8.0);
    return o;
}

/// Metal and albedo in TEXCOORD10, AO and the normal in 11, the layer's mask and the
/// translucency in 12, the emissive maps in 13.
public struct AbyssLordSpawnLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord10().xy;
        u.albedo = i.texcoord10().zw;
        u.ao = i.texcoord11().xy;
        u.normal = i.texcoord11().zw;
        u.translucency = i.texcoord12().zw;
        u.emissive = i.texcoord13().xy;
        u.emissiveColor = i.texcoord13().zw;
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

public struct AbyssLordSpawn : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = AbyssLordSpawnLayout.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        AbyssLordLayer layer = abyssLordLayer(i);
        float shown = layer.shown;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 layerN = layer.normal;
        float3 bent = normalize(float3(layerN.x * n.z + layerN.z * n.x, layerN.y * n.z + layerN.z * n.y, layerN.z * n.z));
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul((bent - n) * shown + n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        // The layer's own fresnel, its inverse switched on by the material's.
        float layerFresnel = actor::fresnel(dot(viewVec, normalize(mul(layerN, tbn))), mat(FresnelDoubleSided),
                                            mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float layerGlow = mat(Emissive) *
                          invertBy(layerFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float layerMask = sampleMap(tex86, i.texcoord12().xy).x;

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * shown;
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        // Under the layer the colour goes near black where its mask is low.
        float3 dark = float3(0.000638000027, 0.00293199997, 2.30000005e-05);
        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = ((dark - color) + saturate(layerMask - 0.600000024) * (color - dark)) * shown + color;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(viewVec, normalize(viewNormal)))));
        float skinGlow = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
        float emission = (((layerGlow - skinGlow) + layerMask * (skinGlow - layerGlow)) * shown + skinGlow) + hit.emission();

        actor::Surface s;
        s.albedo = lerp((highlight * 0.25) * actor::highlightColor() + color, over.xyz, over.w * glow);
        s.roughness = lerp(sampleMap(roughness, uv0.xy).x, 0.100000001, shown) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
