// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The abyss lord's spawn (`worldBoss_abysslord_boss_spawn`): the world boss's skin under
// a layer wrapped around its bounds, two normal maps scrolling up and down it. A
// dissolve map shows the layer: near black where the emissive mask is low, its
// normals bent in, its fresnel glowing, the skin's translucency and metal gone.

implementing d4_shaders;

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

AbyssLordLayer abyssLordLayer(D4Interpolants i)
{
    // The bounds' angle, the object turned by a fixed angle about z, and the height.
    float4 obj = i.texcoord7();
    float4 turned = float4(obj.y * asfloat(0x3F4D1857u) - obj.x * asfloat(0x3F1934AEu),
                           obj.y * asfloat(0xBF1934AEu) - obj.x * asfloat(0x3F4D1857u), obj.z, obj.w);
    float u = d4BoundsAngle(turned) * mat(Layer1UScale);
    float v = mat(Layer1VScale) * (1.0 - d4BoundsAt(obj, 2));
    float scroll = d4Time() * 0.600000024;
    float angle = mat(UseRandomRotation) > 0.5 ? 0.0 : mat(Rotation);
    float sinRot = sin(angle), cosRot = cos(angle);
    float uSigned = u * 2.0 - 1.0;
    float up = (scroll + v) * 2.0 - 1.0;
    float down = (v - scroll) * 2.0 - 1.0;
    float2 uvUp = float2((uSigned * cosRot - up * sinRot) * 0.5 + 0.5, (uSigned * sinRot + cosRot * up) * 0.5 + 0.5);
    float2 uvDown = float2((uSigned * cosRot - sinRot * down) * 0.5 + 0.5, (cosRot * down + uSigned * sinRot) * 0.5 + 0.5);

    float noise = saturate(d4Pow(d4SampleWith(tex94, dissolveSampler, uvUp).x, mat(AlphaDissolvePowerMax)));
    float dissolve = saturate((mat(AlphaDissolve) * 2.0 - 1.0) + noise);

    float2 downXy = d4Sample(tex52, uvDown).xy * 2.0 - 1.0;
    float downZ = d4NormalZ(downXy);
    float2 upXy = d4Sample(tex50, uvUp).xy * 2.0 - 1.0;
    float upZ = d4NormalZ(upXy);

    AbyssLordLayer o;
    o.normal = normalize(float3(upXy.x * downZ + upZ * downXy.x, upXy.y * downZ + upZ * downXy.y, upZ * downZ));
    o.shown = d4Pow(dissolve, 8.0);
    return o;
}

/// Metal and albedo in TEXCOORD10, AO and the normal in 11, the layer's mask and the
/// translucency in 12, the emissive maps in 13.
public struct AbyssLordSpawnLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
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
    public static float3 color(D4Interpolants i)
    {
        float3 translucent = MonsterTranslucency<AbyssLordSpawnLayout>.color(i);
        return translucent - translucent * abyssLordLayer(i).shown;
    }
};

public struct AbyssLordSpawn : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = AbyssLordSpawnLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        AbyssLordLayer layer = abyssLordLayer(i);
        float shown = layer.shown;

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3 layerN = layer.normal;
        float3 bent = normalize(float3(layerN.x * n.z + layerN.z * n.x, layerN.y * n.z + layerN.z * n.y, layerN.z * n.z));
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul((bent - n) * shown + n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        // The layer's own fresnel, its inverse switched on by the material's.
        float layerFresnel = d4ActorFresnel(dot(v, normalize(mul(layerN, tbn))), mat(FresnelDoubleSided),
                                            mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float layerGlow = mat(Emissive) *
                          d4InvertBy(layerFresnel, d4Switch(mat(FresnelInverseEmissive)));
        float layerMask = d4Sample(tex86, i.texcoord12().xy).x;

        float4 hitFlash = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * shown;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // Under the layer the colour goes near black where its mask is low.
        float3 dark = float3(0.000638000027, 0.00293199997, 2.30000005e-05);
        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = ((dark - color) + saturate(layerMask - 0.600000024) * (color - dark)) * shown + color;
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(v, normalize(nv)))));
        float skinGlow = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
        float emission = (((layerGlow - skinGlow) + layerMask * (skinGlow - layerGlow)) * shown + skinGlow) + hit.emission();

        D4ActorSurface s;
        s.albedo = lerp((highlight * 0.25) * d4HighlightColor() + color, over.xyz, over.w * glow);
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, shown) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (emission + (highlight * (1.0 - emission)) * d4LumaRec709(d4HighlightColor())) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
