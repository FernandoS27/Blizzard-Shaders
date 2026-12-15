// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The brambles monster's layered dissolve (`brambles_monster_opaque_pbr_layeredDissolve`):
// the brambles' palettes, the growths' dark tones a shade of the primary colour, eaten
// through three bands of colour by a masked dissolve map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The dissolve, the mask in TEXCOORD12's zw and the map on the material's choice of UV.
float bramblesLayeredDissolve(D4Interpolants i)
{
    float4 obj = i.texcoord7();
    float method = mat(DissolveUVMethod);
    float2 uv = method == 0.0 ? i.texcoord14().zw
              : method == 2.0 ? i.texcoord11().zw
                              : float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
    return saturate((mat(AlphaDissolve) * 2.0 - 1.0) + d4Sample(tex94, uv).x * d4Sample(tex97, i.texcoord12().zw).x);
}

/// Metal in TEXCOORD11, albedo in 12, the normal and the emissive map in 13, the emissive
/// colour map in 14; the growth in TEXCOORD16, its amount in 15.y, the vertex AO in 15.z.
public struct BramblesMonsterLayered : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float4 v15 = i.texcoord15(), v16 = i.texcoord16();

        float2 nb = d4Sample(normal, i.texcoord13().xy).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        float4 a = d4Sample(albedo, i.texcoord12().xy);
        float spread = v16.x * 2.0;
        float growthMap = d4Sample(tex108, float2(v16.y * 8.0, v16.z * 8.0)).x;
        float growth = max(clamp(exp2(log2(v16.x * 1.5) * 1.5), 0.0, 1.0), growthMap);
        float twig = max(clamp(spread * spread, 0.0, 1.0) - v16.w * 1.5, 0.300000012);
        float lit = (v16.w * 1.75) * v15.y;
        float growthGlow = min(lit * lit, 0.5);

        float3 shade = mat(BrambleProcgenGrowthLightPrimaryColor).xyz * 0.75;
        float3 dark = shade - shade * a.y;
        float3 light = lerp(mat(BrambleProcgenGrowthLightPrimaryColor).xyz, mat(BrambleProcgenGrowthLightSecondaryColor).xyz, a.x);
        // The map darkens to the primary shade's red alone, on every channel (as the game does).
        float3 darkByMap = (growthMap * shade.x).xxx;
        float3 branch = mat(BramblesBranchTint).xyz * a.xyz;
        float3 mixed = lerp(lerp(darkByMap, branch, twig), lerp(light, dark, growth), v15.y);
        float3 base = mat(SkinEmissive) > 0.5 ? lerp(mixed, mat(Color).xyz, mat(ColorLerp)) : mixed;

        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord13().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord14().xy;
        float emLerp = mat(EmissiveColorLerp) * growthGlow + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float3 color = lerp(base, emColor, emLerp);

        // The dissolve's bands: the first two colours, the third, then the skin.
        float dissolve = bramblesLayeredDissolve(i);
        float first = saturate(ceil(dissolve + mat(DissolveLayer1Thickness)));
        float inner = dissolve + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness));
        float second = saturate(ceil(inner));
        float skin = saturate(ceil(inner + mat(DissolveLayer3Thickness)));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first), mat(DissolveLayer3Color).xyz,
                           second);
        color = lerp(band, color, skin);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, i.texcoord11().xy).x;
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();

        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.800000012 - metalMap * asfloat(0x3E75C290u)) * -0.649999976) * wet + 1.0;
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
        float3 vertexColor = mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0;
        color = (mat(UseVertexColor) > 0.5 ? color * vertexColor : color) * wetDarken;
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        color = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));

        float emission = (mat(EmissiveTextureMultiplier) * (emMap + growthGlow)) * mat(EmissiveMultiplier);
        emission = mat(SkinEmissive) > 0.5 ? mat(EmissiveMin) * (1.0 - emission) + emission : emission;
        emission = (mat(DissolveEmissiveIntensity) * (1.0 - second) + proximity * flashBoosted) + emission;

        float rough = d4Sample(roughness, i.texcoord8().xy).x;
        float twigRough = (twig * asfloat(0x3E4CCCCCu) + 0.800000012) * rough;

        D4ActorSurface s;
        s.albedo = lerp(color, over.xyz, over.w * glow);
        s.roughness = lerp(twigRough, lerp(a.z, rough, growth), v15.y) *
                      (wet * (metalMap * asfloat(0x3DAC0833u) + asfloat(0xBE8F5C2Au)) + 1.0);
        s.metal = saturate(metalMap * 1.20000005);
        s.ao = mat(AOMultiplier) * (mat(VertexAOIntensity) * (v15.z - 1.0) + 1.0);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), emission) / d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        float china = a.w - ((1.0 - mat(ChinaHarmAlpha)) * a.w) * floor(i.texcoord8().x);
        s.alpha = saturate(ceil(bramblesLayeredDissolve(i))) * china;
        return s;
    }
};
