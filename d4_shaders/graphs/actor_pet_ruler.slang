// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spiritborn ruler pet (`pet_spiritborn_ruler_dissolve`): the monster skin with a
// hostile player's tint, a veil of two scrolling noises over it, and a transition from
// ethereal to physical along an axis that, with the alpha dissolve, dithers it away.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The veil's mask and distortion (204).
#ifdef D4_VK_BINDINGS
#define D4_PET_RULER_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_PET_RULER_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex204
#define D4_T_tex204 t0
#endif
D4_PET_RULER_ROLE(204)

// The CBMatTex rows of the emissive colour map's, the transition noise's (99) and the
// alpha dissolve's (94) transforms.
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
#ifndef D4_MATTEX_RULER_NOISE
#define D4_MATTEX_RULER_NOISE 0
#endif
#ifndef D4_MATTEX_RULER_DISSOLVE
#define D4_MATTEX_RULER_DISSOLVE 0
#endif

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal in 14's
/// zw, the translucency and the emissive map in 15, the emissive colour and the veil's
/// mask in 16.
public struct PetLayoutRuler : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.subsurface = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord14().zw;
        u.translucency = i.texcoord15().xy;
        u.emissive = i.texcoord15().zw;
        u.emissiveColor = i.texcoord16().xy;
        return u;
    }
};

/// The position in the bounds, turned to the cylinder's axis as heroCylinderUv turns it,
/// 0..1 per axis; @p extent, the bounds' extent on those axes.
float3 rulerCylinderFrame(float3 obj, out float3 extent)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 lo = d4BoundsMin().xyz, hi = d4BoundsMax().xyz, q = obj;
    if (dir == 1.0)
    {
        q = obj.zxy;
        lo = lo.zxy;
        hi = hi.zxy;
    }
    else if (dir == 2.0)
    {
        q = obj.yzx;
        lo = lo.yzx;
        hi = hi.yzx;
    }
    q = mat(InvertCylindricalUVs) > 0.5 ? -q : q;
    extent = hi - lo;
    return (q - lo) / extent;
}

float rulerBoundsAxis(float4 bounds, float axis)
{
    return axis == 0.0 ? bounds.x : (axis == 1.0 ? bounds.y : (axis == 2.0 ? bounds.z : 0.0));
}

public struct PetRuler : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = PetLayoutRuler.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float2 fade = i.texcoord18().xy;

        float3 extent;
        float3 frame = rulerCylinderFrame(obj.xyz, extent);
        float2 cyl = float2(d4AngleTurns(frame.y * 2.0 - 1.0, frame.x * 2.0 - 1.0), 1.0 - frame.z);
        float veilSet = mat(RulerVeilUVSet);
        float2 veilUv = veilSet == 0.0 ? uv0.xy
                      : veilSet == 1.0 ? uv0.zw
                      : veilSet == 2.0 ? float2(cyl.x * ceil(max(extent.x, extent.y)), cyl.y * extent.z)
                                       : float2(0.0, 0.0);

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The veil: two noises pushed by a scrolling distortion, screened together, masked.
        float time = d4Time();
        float2 dist = d4SampleWith(tex204, dissolveSampler, float2(time * 0.100000001 + veilUv.x * 1.34000003,
                                                                   veilUv.y * 1.71000004 - time * 0.100000001)).xy;
        float noiseA = d4Sample(tex203, float2((veilUv.x * 1.71000004 - 0.100000001) + (time + dist.x) * 0.200000003,
                                               ((dist.y * 0.200000003 - 0.100000001) + veilUv.y * 1.64999998) +
                                                   time * 0.310000002)).x;
        float noiseB = d4Sample(tex203, float2(((dist.x * 0.200000003 - 0.100000001) + veilUv.x * 1.09000003) -
                                                   time * 0.200000003,
                                               (veilUv.y * 1.13 - 0.100000001) + (time + dist.y) * 0.200000003)).x;
        float veilTex = (1.0 - noiseB) * noiseA + noiseB;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float emissive = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        // The veil's fresnel, its noise sharpened by it, and its weight off the radial fade.
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float veilFresnel = saturate(d4Pow((1.0 - gDotV) - (abs(gDotV) - gDotV) * doubleSided, mat(RulerVeilFresnelPower)));
        float veilNoise = d4Pow(d4Sample(tex204, i.texcoord16().zw).x * d4Pow(veilTex, mat(RulerVeilTexturePower)), (mat(RulerVeilNoiseFresnelInfluence) * (mat(RulerVeilFresnelScalar) * (1.0 - veilFresnel) - 1.0) + 1.0));
        float2 centred = frame.xy - 0.5;
        float radial = saturate(((1.0 - sqrt(centred.y * centred.y + centred.x * centred.x)) * fade.x - 0.5) * 2.0);
        float veil = saturate(((veilNoise * veilFresnel) * (1.0 - d4SmoothCurve(radial))) * mat(RulerVeilAlpha));
        float3 veilColor = lerp(mat(RulerVeilPrimaryColor).xyz, mat(RulerVeilSecondaryColor).xyz,
                                d4Pow(veilNoise, mat(RulerVeilSecondaryColorPower)));

        // A hostile player's tint: by the emission and a rim.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * d4PvpTint();

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalness = d4Sample(metal, uv.metal).x;
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = (d4FrostCoverFlat(vertexMask, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = d4PvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = hit.over(color);
        color = lerp(color, veilColor, veil);
        color = color * d4WetDarkenMonster(metalness, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        // The transition: along the axis (or against it), pushed by a noise around the
        // cylinder, softened; with the alpha dissolve it dithers the pet away.
        float axis = mat(RulerTransitionDissolveAxis);
        float lo = rulerBoundsAxis(d4BoundsMin(), axis);
        float along = (rulerBoundsAxis(obj, axis) - lo) / (rulerBoundsAxis(d4BoundsMax(), axis) - lo);
        along = mat(InvertRulerTransition) > 0.5 ? 1.0 - along : along;
        float pushed = saturate(along + mat(RulerTransitionNoiseContribution) *
                                            (d4Sample(tex99, d4MatTexTransform(D4_MATTEX_RULER_NOISE, cyl)).x * 2.0 - 1.0));
        float physical = saturate((1.0 - mat(RulerEtherealToPhysical) * 2.0) + pushed);
        float soft = saturate((physical - (1.0 - mat(RulerTransitionMaskSoftness)) * 0.5) / mat(RulerTransitionMaskSoftness));
        float2 uvDissolve = (mat(ZSwitchUVsetsUVDissolve) == 1.0 ? uv0.zw : uv0.xy) +
                            float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        float dissolveMap = saturate(d4Pow(d4SampleWith(tex94, dissolveSampler,
                                                            d4MatTexTransform(D4_MATTEX_RULER_DISSOLVE, uvDissolve)).x, mat(AlphaDissolvePowerMax)));
        float dissolve = saturate(mat(AlphaDissolveHarshness) *
                                  (((mat(AlphaDissolve) * i.texcoord3().x) * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0) +
                                   dissolveMap));
        float kept = ((1.0 - d4SmoothCurve(soft)) * fade.y) * dissolve;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4Sample(roughness, uv0.xy).x * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         mad(veil, mat(RulerVeilEmissiveIntensity) * veilNoise,
                             ((glow + emissive) + (d4PvpTint() * rim2) * mat(PvPGlowIntensity)) + hit.emission())) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = (kept >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0) * d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
