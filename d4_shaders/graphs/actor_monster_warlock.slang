// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The warlock's summon (`monster_unique_warlock_summon`): the monster skin under a
// matcap by a fresnel, a scrolling noise overlay, an edge-coloured dissolve by an
// alpha texture and a direction, and a hostile player's tint.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The matcap's sampler (its register per slot, from the translator).
#ifndef D4_S_matcapSampler
#define D4_S_matcapSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_matcapSampler, 2)]]
#endif
SamplerState matcapSampler : register(D4_S_matcapSampler);

/// CBStatic 42..44: view space to world, by row [inferred: the directional dissolve
/// places the view position in a world sphere with them; writer not traced].
float warlockSphereAt(uint axis, float3 p, float4 sphere)
{
    float4 r = gStatic[42 + axis];
    return ((r.w + sphere.w) + mad(r.z, p.z, mad(r.y, p.y, r.x * p.x)) - sphere[axis]) / (sphere.w * 2.0);
}

/// The bounds' extent, its axes turned as heroCylinderUv turns them.
float3 warlockCylinderExtent()
{
    float3 e = d4BoundsMax().xyz - d4BoundsMin().xyz;
    float dir = mat(CylindricalUVProjectionDirection);
    return dir == 1.0 ? e.zxy : (dir == 2.0 ? e.yzx : e);
}

/// Metal and albedo in TEXCOORD13, the subsurface mask and AO in 14, the normal in
/// 15's zw, the translucency and the emissive map in 16.
public struct WarlockLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord13().xy;
        u.albedo = i.texcoord13().zw;
        u.subsurface = i.texcoord14().xy;
        u.ao = i.texcoord14().zw;
        u.normal = i.texcoord15().zw;
        u.translucency = i.texcoord16().xy;
        u.emissive = i.texcoord16().zw;
        return u;
    }
};

/// Where a summon reads its emissive colour (xy) and matcap mask (zw), and how its
/// matcap's UV is distorted.
public interface IWarlockVariant
{
    static float4 colorUvs(D4Interpolants i);
    static float2 matcapUv(float2 uv, D4Interpolants i);
}

/// The colours on TEXCOORD19; the matcap pushed by two distortion maps (17 and 18, the
/// set by each switch) over the UV clock.
public struct WarlockDistorted : IWarlockVariant
{
    public static float4 colorUvs(D4Interpolants i) { return i.texcoord19(); }
    public static float2 matcapUv(float2 uv, D4Interpolants i)
    {
        float s1 = mat(ZSwitchUVsetsUVDistortion1), s2 = mat(ZSwitchUVsetsUVDistortion2);
        float2 uv1 = s1 == 0.0 ? i.texcoord17().xy : (s1 == 1.0 ? i.texcoord17().zw : float2(0.0, 0.0));
        float2 uv2 = s2 == 0.0 ? i.texcoord18().xy : (s2 == 1.0 ? i.texcoord18().zw : float2(0.0, 0.0));
        float2 d1 = d4SampleWith(tex105, uvNoiseSampler, uv1).xy * 2.0 - 1.0;
        float2 d2 = d4SampleWith(tex106, uvNoiseSampler, uv2).xy * 2.0 - 1.0;
        float strength = mat(UVDistortionGlobalStrength) * d4ActorUvClock();
        float2 d = float2(mat(UVDistortion1UStrength) * d1.x + mat(UVDistortion2UStrength) * d2.x,
                          mat(UVDistortion1VStrength) * d1.y + mat(UVDistortion2VStrength) * d2.y);
        return uv + (strength * d) * mat(UVDistortionColorGradientStrength);
    }
};

/// No distortion maps: the colours on TEXCOORD17.
public struct WarlockPlain : IWarlockVariant
{
    public static float4 colorUvs(D4Interpolants i) { return i.texcoord17(); }
    public static float2 matcapUv(float2 uv, D4Interpolants i) { return uv; }
};

/// The monster skin (unfrosted normal, override before the flash, darker once dead)
/// with the summon's layers over the emissive-lerped albedo.
public struct WarlockSummon<V : IWarlockVariant> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = WarlockLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), sphere = i.texcoord8();
        float4 uv0 = float4(i.texcoord9().xy, i.texcoord10().xy);
        float4 colorUvs = V.colorUvs(i);
        float vertexMask = i.texcoord12().z;
        float3 boundsPos = float3(d4BoundsAt(obj, 0), d4BoundsAt(obj, 1), d4BoundsAt(obj, 2));

        // The dissolve: the alpha texture's, times (when on) one along a direction in the
        // bounds or a world sphere; its edge where it nears the dissolve's value.
        float space = mat(DirectionalDissolveSpace);
        float3 dirPos = float3(0.0, 0.0, 0.0);
        if (space == 0.0)
            dirPos = boundsPos;
        else if (space == 1.0)
            dirPos = float3(warlockSphereAt(0, p, sphere), warlockSphereAt(1, p, sphere), warlockSphereAt(2, p, sphere));
        float along = saturate(abs(dot(dirPos, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));
        float directional = ((mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along) - 1.0) * mat(DirectionalDissolveContribution) + 1.0;
        float textured = (d4Sample(tex19, i.texcoord15().xy).x - 1.0) * mat(AlphaTextureDissolveContribution) + 1.0;
        float dissolve = mat(EnvUseDirectionalDissolve) > 0.5 ? directional * textured : textured;
        float edge = saturate(mat(DissolveEdgeHarshness) * (mat(AlphaDissolve) - dissolve));

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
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

        // Emission: the mask and the fresnel-weighted map (the multiplier twice), the
        // matcap's fresnel and the dissolve's edge.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float gradFresnel = saturate(exp2(log2(1.0 - abs(nv.z)) * mat(FresnelPowerColorGradient))) *
                            mat(FresnelColorGradientIntensity);
        float emissive = mat(FresnelEmissiveMultiplier) * gradFresnel +
                         (mat(EmissiveMultiplier) * mat(EmissiveMultiplier)) * (mat(EmissiveTextureMultiplier) * (mask + emMap));
        emissive = mat(UseDissolveEdge) > 0.5 ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + emissive : emissive;
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        emissive = (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * emissive;

        // A hostile player's tint: by the emission and a rim.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * d4PvpTint();

        // Albedo: tinted, toward the emissive colour, the matcap where its mask and the
        // fresnel are, the noise overlay along the gradient's axis, the dissolve's edge.
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : colorUvs.xy;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float3 color = d4Sample(albedo, uv.albedo).xyz * mat(Color).xyz;
        color = lerp(color, emColor, mat(EmissiveColorLerp) * mask + emMap);
        float2 uvMatcap = V.matcapUv(float2(saturate(nv.x * 0.5 + 0.5), saturate(0.5 - nv.y * 0.5)), i);
        float3 matcap = d4SampleWith(tex13, matcapSampler, uvMatcap).xyz;
        color = lerp(color, matcap, d4Sample(tex108, colorUvs.zw).x * gradFresnel);

        float2 cyl = heroCylinderUv(obj.xyz);
        float3 extent = warlockCylinderExtent();
        float2 uvNoise = float2((cyl.x * ceil(max(extent.x, extent.y))) * mat(NoiseUVScale).x + d4Time() * mat(NoiseScrollingSpeed).x,
                                (cyl.y * extent.z) * mat(NoiseUVScale).y + d4Time() * mat(NoiseScrollingSpeed).y);
        float axis = mat(GradientMaskingDirection);
        float along2 = axis == 0.0 ? boundsPos.x : (axis == 1.0 ? boundsPos.y : boundsPos.z);
        float ramp = saturate((along2 - mat(NoiseOverlayEnd)) / (mat(NoiseOverlayBegin) - mat(NoiseOverlayEnd)));
        // The noise's gradient follows the angle folded at 0.25 and 0.75, as the blood's does.
        float folded = frac(cyl.x);
        folded = (folded < 0.75 ? 0.0 : 1.0) * (folded * -2.0 + 1.5) + folded;
        folded = (folded > 0.25 ? 0.0 : 1.0) * (folded * -2.0 + 0.5) + folded;
        float2 grad = float2(folded, cyl.y);
        float noise = tex97.SampleGrad(d4Sampler0, uvNoise, d4DdxCoarse(grad), d4DdyCoarse(grad)).x;
        float overlay = ((ramp * ramp) * (noise * mat(ColorNoiseOverlayAmount))) * (3.0 - ramp * 2.0);
        color = lerp(color, mat(OverlayNoiseColor).xyz, overlay);
        float3 edgeColor = mat(DissolveEdgeColorMode) == 1.0
                               ? d4SampleWith(tex89, rampSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz
                               : mat(AlphaDissolveEdgeColor).xyz;
        color = mat(UseDissolveEdge) > 0.5 ? lerp(edgeColor, color, edge) : color;

        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, float3(0.5, 0.00999999978, 0.00999999978), pvp);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;

        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = ((saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                 saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)))) *
                       (1.0 - subsurface)) *
                      d4ActorSurfaceState().y;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        // Dead: darker over the darkening's duration, unless held off.
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, blood) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((glow + emissive) + (d4PvpTint() * rim2) * mat(PvPGlowIntensity)) + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w * (dissolve < mat(AlphaDissolve) ? 1.0 : 0.0);
        return s;
    }
};
