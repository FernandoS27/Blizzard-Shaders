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
    float sn = sin(angle), cs = cos(angle);
    float u2 = u * 2.0 - 1.0;
    float up = (scroll + v) * 2.0 - 1.0;
    float down = (v - scroll) * 2.0 - 1.0;
    float2 uvUp = float2((u2 * cs - up * sn) * 0.5 + 0.5, (u2 * sn + cs * up) * 0.5 + 0.5);
    float2 uvDown = float2((u2 * cs - sn * down) * 0.5 + 0.5, (cs * down + u2 * sn) * 0.5 + 0.5);

    float noise = saturate(exp2(log2(d4SampleWith(tex94, dissolveSampler, uvUp).x) * mat(AlphaDissolvePowerMax)));
    float dissolve = saturate((mat(AlphaDissolve) * 2.0 - 1.0) + noise);

    float2 ab = d4Sample(tex52, uvDown).xy * 2.0 - 1.0;
    float az = sqrt(max(1.0 - ab.x * ab.x - ab.y * ab.y, 0.0));
    float2 bb = d4Sample(tex50, uvUp).xy * 2.0 - 1.0;
    float bz = sqrt(max(1.0 - bb.x * bb.x - bb.y * bb.y, 0.0));

    AbyssLordLayer l;
    l.normal = normalize(float3(bb.x * az + bz * ab.x, bb.y * az + bz * ab.y, bz * az));
    l.shown = exp2(log2(dissolve) * 8.0);
    return l;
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
        float3 c = MonsterTranslucency<AbyssLordSpawnLayout>.color(i);
        return c - c * abyssLordLayer(i).shown;
    }
    public static bool on(D4Interpolants i) { return true; }
};

public struct AbyssLordSpawn : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = AbyssLordSpawnLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        AbyssLordLayer layer = abyssLordLayer(i);
        float shown = layer.shown;

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 nl = layer.normal;
        float3 bent = normalize(float3(nl.x * n.z + nl.z * n.x, nl.y * n.z + nl.z * n.y, nl.z * n.z));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul((bent - n) * shown + n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        // The layer's own fresnel, its inverse switched on by the material's.
        float layerFresnel = d4ActorFresnel(dot(v, normalize(mul(nl, tbn))), mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                            mat(FresnelSlopeEmissive));
        float layerGlow = mat(Emissive) *
                          (saturate(ceil(mat(FresnelInverseEmissive))) * (layerFresnel * -2.0 + 1.0) + layerFresnel);
        float layerMask = d4Sample(tex86, i.texcoord12().xy).x;

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * shown;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // Under the layer the colour goes near black where its mask is low.
        float3 dark = float3(0.000638000027, 0.00293199997, 2.30000005e-05);
        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = ((dark - color) + saturate(layerMask - 0.600000024) * (color - dark)) * shown + color;
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float highlight = exp2((hf.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(v, normalize(nv)))));
        float skinGlow = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
        float emission = (((layerGlow - skinGlow) + layerMask * (skinGlow - layerGlow)) * shown + skinGlow) +
                         proximity * flashBoosted;

        D4ActorSurface s;
        s.albedo = lerp((highlight * 0.25) * d4HighlightColor() + color, over.xyz, over.w * glow);
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, shown) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (emission + (highlight * (1.0 - emission)) * d4LumaRec709(d4HighlightColor())) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
