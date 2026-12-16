// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spiritborn ruler pet (`pet_spiritborn_ruler_dissolve`): the monster skin with a
// hostile player's tint, a veil of two scrolling noises over it, and a transition from
// ethereal to physical along an axis that, with the alpha dissolve, dithers it away.

implementing d4_shaders;
using namespace diablo4;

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
    public static MonsterUvs uvs(Interpolants i)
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
    float3 lo = actor::boundsMin().xyz, hi = actor::boundsMax().xyz, q = obj;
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
    return axis == 0.0 ? bounds.x
         : axis == 1.0 ? bounds.y
         : axis == 2.0 ? bounds.z
         : 0.0;
}

public struct PetRuler : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = PetLayoutRuler.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float2 fade = i.texcoord18().xy;

        float3 extent;
        float3 frame = rulerCylinderFrame(objectPos.xyz, extent);
        float2 cyl = float2(angleTurns(frame.y * 2.0 - 1.0, frame.x * 2.0 - 1.0), 1.0 - frame.z);
        float veilSet = mat(RulerVeilUVSet);
        float2 veilUv = veilSet == 0.0 ? uv0.xy
                      : veilSet == 1.0 ? uv0.zw
                      : veilSet == 2.0 ? float2(cyl.x * ceil(max(extent.x, extent.y)), cyl.y * extent.z)
                      : float2(0.0, 0.0);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The veil: two noises pushed by a scrolling distortion, screened together, masked.
        float time = scene::time();
        float2 dist = sampleMapWith(tex204, dissolveSampler, float2(time * 0.100000001 + veilUv.x * 1.34000003,
                                                                   veilUv.y * 1.71000004 - time * 0.100000001)).xy;
        float noiseA = sampleMap(tex203, float2((veilUv.x * 1.71000004 - 0.100000001) + (time + dist.x) * 0.200000003,
                                               ((dist.y * 0.200000003 - 0.100000001) + veilUv.y * 1.64999998) +
                                                   time * 0.310000002)).x;
        float noiseB = sampleMap(tex203, float2(((dist.x * 0.200000003 - 0.100000001) + veilUv.x * 1.09000003) -
                                                   time * 0.200000003,
                                               (veilUv.y * 1.13 - 0.100000001) + (time + dist.y) * 0.200000003)).x;
        float veilTex = (1.0 - noiseB) * noiseA + noiseB;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float mask = sampleMap(tex86, uvEm).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float emissive = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        // The veil's fresnel, its noise sharpened by it, and its weight off the radial fade.
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float veilFresnel = saturate(powExp2((1.0 - gDotV) - (abs(gDotV) - gDotV) * doubleSided, mat(RulerVeilFresnelPower)));
        float veilNoise = powExp2(sampleMap(tex204, i.texcoord16().zw).x * powExp2(veilTex, mat(RulerVeilTexturePower)), (mat(RulerVeilNoiseFresnelInfluence) * (mat(RulerVeilFresnelScalar) * (1.0 - veilFresnel) - 1.0) + 1.0));
        float2 centred = frame.xy - 0.5;
        float radial = saturate(((1.0 - sqrt(centred.y * centred.y + centred.x * centred.x)) * fade.x - 0.5) * 2.0);
        float veil = saturate(((veilNoise * veilFresnel) * (1.0 - smoothCurve(radial))) * mat(RulerVeilAlpha));
        float3 veilColor = lerp(mat(RulerVeilPrimaryColor).xyz, mat(RulerVeilSecondaryColor).xyz,
                                powExp2(veilNoise, mat(RulerVeilSecondaryColorPower)));

        // A hostile player's tint: by the emission and a rim.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * actor::pvpTint();

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalness = sampleMap(metal, uv.metal).x;
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float subsurface = sampleMap(tex145, uv.subsurface).x;
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = actor::pvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);
        color = lerp(color, veilColor, veil);
        color = color * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        // The transition: along the axis (or against it), pushed by a noise around the
        // cylinder, softened; with the alpha dissolve it dithers the pet away.
        float axis = mat(RulerTransitionDissolveAxis);
        float lo = rulerBoundsAxis(actor::boundsMin(), axis);
        float along = (rulerBoundsAxis(objectPos, axis) - lo) / (rulerBoundsAxis(actor::boundsMax(), axis) - lo);
        along = mat(InvertRulerTransition) > 0.5 ? 1.0 - along : along;
        float pushed = saturate(along + mat(RulerTransitionNoiseContribution) *
                                            (sampleMap(tex99, matTexTransform(D4_MATTEX_RULER_NOISE, cyl)).x * 2.0 - 1.0));
        float physical = saturate((1.0 - mat(RulerEtherealToPhysical) * 2.0) + pushed);
        float soft = saturate((physical - (1.0 - mat(RulerTransitionMaskSoftness)) * 0.5) / mat(RulerTransitionMaskSoftness));
        float2 uvDissolve = (mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? uv0.zw : uv0.xy) +
                            float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        float dissolveMap = saturate(powExp2(sampleMapWith(tex94, dissolveSampler,
                                                            matTexTransform(D4_MATTEX_RULER_DISSOLVE, uvDissolve)).x, mat(AlphaDissolvePowerMax)));
        float dissolve = saturate(mat(AlphaDissolveHarshness) *
                                  (((mat(AlphaDissolve) * i.texcoord3().x) * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0) +
                                   dissolveMap));
        float kept = ((1.0 - smoothCurve(soft)) * fade.y) * dissolve;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = sampleMap(roughness, uv0.xy).x * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         mad(veil, mat(RulerVeilEmissiveIntensity) * veilNoise,
                             ((glow + emissive) + (actor::pvpTint() * rim2) * mat(PvPGlowIntensity)) + hit.emission())) /
                     readExposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = (kept >= ditherThreshold(i.position().xy) ? 1.0 : 0.0) * sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
