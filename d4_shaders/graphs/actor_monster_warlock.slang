// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The warlock's summon (`monster_unique_warlock_summon`): the monster skin under a
// matcap by a fresnel, a scrolling noise overlay, an edge-coloured dissolve by an
// alpha texture and a direction, and a hostile player's tint.

implementing d4_shaders;
using namespace diablo4;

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
float warlockSphereAt(uint axis, float3 position, float4 sphere)
{
    float4 r = gStatic[42 + axis];
    return ((r.w + sphere.w) + mad(r.z, position.z, mad(r.y, position.y, r.x * position.x)) - sphere[axis]) / (sphere.w * 2.0);
}

/// The bounds' extent, its axes turned as heroCylinderUv turns them.
float3 warlockCylinderExtent()
{
    float3 e = actor::boundsMax().xyz - actor::boundsMin().xyz;
    float dir = mat(CylindricalUVProjectionDirection);
    return dir == 1.0 ? e.zxy
         : dir == 2.0 ? e.yzx
         : e;
}

/// Metal and albedo in TEXCOORD13, the subsurface mask and AO in 14, the normal in
/// 15's zw, the translucency and the emissive map in 16.
public struct WarlockLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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
    static float4 colorUvs(Interpolants i);
    static float2 matcapUv(float2 uv, Interpolants i);
}

/// The colours on TEXCOORD19; the matcap pushed by two distortion maps (17 and 18, the
/// set by each switch) over the UV clock.
public struct WarlockDistorted : IWarlockVariant
{
    public static float4 colorUvs(Interpolants i) { return i.texcoord19(); }
    public static float2 matcapUv(float2 uv, Interpolants i)
    {
        float s1 = mat(ZSwitchUVsetsUVDistortion1), s2 = mat(ZSwitchUVsetsUVDistortion2);
        float2 uv1 = s1 == 0.0 ? i.texcoord17().xy
                   : s1 == 1.0 ? i.texcoord17().zw
                   : float2(0.0, 0.0);
        float2 uv2 = s2 == 0.0 ? i.texcoord18().xy
                   : s2 == 1.0 ? i.texcoord18().zw
                   : float2(0.0, 0.0);
        float2 d1 = sampleMapWith(tex105, uvNoiseSampler, uv1).xy * 2.0 - 1.0;
        float2 d2 = sampleMapWith(tex106, uvNoiseSampler, uv2).xy * 2.0 - 1.0;
        float strength = mat(UVDistortionGlobalStrength) * actor::uvClock();
        float2 d = float2(mat(UVDistortion1UStrength) * d1.x + mat(UVDistortion2UStrength) * d2.x,
                          mat(UVDistortion1VStrength) * d1.y + mat(UVDistortion2VStrength) * d2.y);
        return uv + (strength * d) * mat(UVDistortionColorGradientStrength);
    }
};

/// No distortion maps: the colours on TEXCOORD17.
public struct WarlockPlain : IWarlockVariant
{
    public static float4 colorUvs(Interpolants i) { return i.texcoord17(); }
    public static float2 matcapUv(float2 uv, Interpolants i) { return uv; }
};

/// The monster skin (unfrosted normal, override before the flash, darker once dead)
/// with the summon's layers over the emissive-lerped albedo.
public struct WarlockSummon<V : IWarlockVariant> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = WarlockLayout.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), sphere = i.texcoord8();
        float4 uv0 = float4(i.texcoord9().xy, i.texcoord10().xy);
        float4 colorUvs = V.colorUvs(i);
        float vertexMask = i.texcoord12().z;
        float3 boundsPos = float3(actor::boundsAt(objectPos, 0), actor::boundsAt(objectPos, 1), actor::boundsAt(objectPos, 2));

        // The dissolve: the alpha texture's, times (when on) one along a direction in the
        // bounds or a world sphere; its edge where it nears the dissolve's value.
        float space = mat(DirectionalDissolveSpace);
        float3 dirPos = float3(0.0, 0.0, 0.0);
        if (space == DissolveSpace.Bounds)
            dirPos = boundsPos;
        else if (space == DissolveSpace.Sphere)
            dirPos = float3(warlockSphereAt(0, viewPos, sphere), warlockSphereAt(1, viewPos, sphere), warlockSphereAt(2, viewPos, sphere));
        float along = saturate(abs(dot(dirPos, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));
        float directional = ((mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along) - 1.0) * mat(DirectionalDissolveContribution) + 1.0;
        float textured = (sampleMap(tex19, i.texcoord15().xy).x - 1.0) * mat(AlphaTextureDissolveContribution) + 1.0;
        float dissolve = mat(EnvUseDirectionalDissolve) > 0.5 ? directional * textured : textured;
        float edge = saturate(mat(DissolveEdgeHarshness) * (mat(AlphaDissolve) - dissolve));

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask and the fresnel-weighted map (the multiplier twice), the
        // matcap's fresnel and the dissolve's edge.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float mask = sampleMap(tex86, uvEm).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float gradFresnel = saturate(powExp2(1.0 - abs(viewNormal.z), mat(FresnelPowerColorGradient))) *
                            mat(FresnelColorGradientIntensity);
        float emissive = mat(FresnelEmissiveMultiplier) * gradFresnel +
                         (mat(EmissiveMultiplier) * mat(EmissiveMultiplier)) * (mat(EmissiveTextureMultiplier) * (mask + emMap));
        emissive = mat(UseDissolveEdge) > 0.5 ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + emissive : emissive;
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        emissive = blood.emissionScale() * emissive;

        // A hostile player's tint: by the emission and a rim.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * actor::pvpTint();

        // Albedo: tinted, toward the emissive colour, the matcap where its mask and the
        // fresnel are, the noise overlay along the gradient's axis, the dissolve's edge.
        float3 emColor = actor::emissiveColor(objectPos, colorUvs.xy, D4_MATTEX_EMISSIVE);
        float3 color = sampleMap(albedo, uv.albedo).xyz * mat(Color).xyz;
        color = lerp(color, emColor, mat(EmissiveColorLerp) * mask + emMap);
        float2 uvMatcap = V.matcapUv(float2(saturate(viewNormal.x * 0.5 + 0.5), saturate(0.5 - viewNormal.y * 0.5)), i);
        float3 matcap = sampleMapWith(tex13, matcapSampler, uvMatcap).xyz;
        color = lerp(color, matcap, sampleMap(tex108, colorUvs.zw).x * gradFresnel);

        float2 cyl = heroCylinderUv(objectPos.xyz);
        float3 extent = warlockCylinderExtent();
        float2 uvNoise = float2((cyl.x * ceil(max(extent.x, extent.y))) * mat(NoiseUVScale).x + scene::time() * mat(NoiseScrollingSpeed).x,
                                (cyl.y * extent.z) * mat(NoiseUVScale).y + scene::time() * mat(NoiseScrollingSpeed).y);
        float axis = mat(GradientMaskingDirection);
        float along2 = axis == 0.0 ? boundsPos.x
                     : axis == 1.0 ? boundsPos.y
                     : boundsPos.z;
        float ramp = saturate((along2 - mat(NoiseOverlayEnd)) / (mat(NoiseOverlayBegin) - mat(NoiseOverlayEnd)));
        // The noise's gradient follows the angle folded at 0.25 and 0.75, as the blood's does.
        float folded = seamlessTurns(cyl.x);
        float2 grad = float2(folded, cyl.y);
        float noise = tex97.SampleGrad(d4Sampler0, uvNoise, ddxCoarse(grad), ddyCoarse(grad)).x;
        float overlay = smoothScaled(ramp, noise * mat(ColorNoiseOverlayAmount));
        color = lerp(color, mat(OverlayNoiseColor).xyz, overlay);
        float3 edgeColor = mat(DissolveEdgeColorMode) == EdgeColor.Gradient
                               ? sampleMapWith(tex89, rampSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz
                               : mat(AlphaDissolveEdgeColor).xyz;
        color = mat(UseDissolveEdge) > 0.5 ? lerp(edgeColor, color, edge) : color;

        color = blood.albedo(color);
        color = actor::pvpTinted(color, pvp);
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        color = hit.over(color);

        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float subsurface = sampleMap(tex145, uv.subsurface).x;
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, uv0.xy).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((glow + emissive) + (actor::pvpTint() * rim2) * mat(PvPGlowIntensity)) + hit.emission()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w * (dissolve < mat(AlphaDissolve) ? 1.0 : 0.0);
        return s;
    }
};
