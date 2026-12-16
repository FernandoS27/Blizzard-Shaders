// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Actor programs cut by a dissolve: `actor_opaque_pbr_alphatest_dissolve`,
// `actor_opaque_pbr_erode`, `igc_character_gbuff_lit_pbr_erode_mask`, and
// `actor_2sided_alphatest_pbr_dissolve_Andariel`, whose dissolve maps wrap the bounds
// as a cylinder.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The angle around the bounds' z axis and the height up it, of the object position @p obj.
float2 actorBoundsCylinder(float3 obj)
{
    float3 inBounds = (obj - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
    return float2(angleTurns(inBounds.y * 2.0 - 1.0, inBounds.x * 2.0 - 1.0), 1.0 - inBounds.z);
}

/// EnvActorAndariel with the character dissolve in place of its own, and no vertex fade.
public struct EnvActorAndarielDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9(), uv45 = i.texcoord10();
        float3 viewNormal = i.viewNormal();
        float3 rim = viewNormal - mat(HitFlashNormalMapInfluence) * viewNormal;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 base = sampleMap(albedo, uv01.zw);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);

        float fade = saturate(((1.0 - uv01.w) + hash(floor(uv01.z * 600.0) * 0.00166666671) +
                               ditherNoise(i.position().xy)) * 0.600000024);
        float2 cylinderUv = actorBoundsCylinder(i.texcoord7().xyz);
        float eaten = saturate((mat(CharacterDissolve) * 2.0 - 1.0) +
                               saturate(sampleMapWith(tex46, dissolveNoiseSampler, cylinderUv).x));
        float swipe = saturate(sampleMapWith(tex94, dissolveSampler, cylinderUv).x + mat(CharacterDissolveSwipe));

        float4 texel = sampleMap(normal, uv23.xy);
        float3 unpacked = unpackNormal(texel.xy);

        Surface s;
        s.albedo = lerp(mat(Color).xyz * base.rgb * hit.tint, flashColor, saturate(hit.strength));
        s.roughness = sampleMap(roughness, uv45.xy).x;
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = 1.0;
        s.normal = float3((texel.x * 10.0 - 5.0) * unpacked.x, (texel.y * 10.0 - 5.0) * unpacked.y,
                          unpacked.z * unpacked.z * 5.0);
        s.emission = powExp2(sampleMap(tex86, uv23.zw).x, 4.0) / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x;
        s.coverage = 1.0;
        s.alpha = saturate(((swipe * eaten) * fade) * base.a);
        return s;
    }
};

/// `actor_opaque_pbr_alphatest_dissolve`: EnvActorPbrTwoSided's hit flash, its colour
/// unclamped, the flash's luminance added to the emissive map; the alpha a dissolve map
/// raised to a power the dissolve lowers, over a mask.
public struct EnvActorPbrDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float rim = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float3 flash = actor::hitFlashColor() * (1.0 - saturate(pow(rim, mat(HitflashAddPower))));
        float3 tint = saturate(actor::hitFlashTint() + saturate(pow(rim, mat(HitflashMultPower))));
        float power = mat(AlphaDissolvePowerMax) - mat(AlphaDissolvePowerMax) * mat(AlphaDissolve);
        float dissolve = clamp(pow(sampleMapWith(tex94, dissolveSampler, uv45.zw).x, power), 0.0, 1.0);
        float4 base = sampleMap(albedo, uv01.zw);

        Surface s;
        s.albedo = mat(ColorIntensity) * (tint * base.rgb + flash);
        s.roughness = sampleMap(roughness, uv67.zw).x;
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = sampleMap(ao, uv23.xy).x;
        s.normal = unpackNormal(sampleMap(normal, uv23.zw).xy);
        s.emission = mat(EmissiveMultiplier) *
                     (dot(flash, kRec709Luma) + sampleMap(tex86, uv67.xy).x);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = dissolve * sampleMapWith(tex108, dissolveNoiseSampler, uv45.xy).x;
        return s;
    }
};

/// `actor_opaque_pbr_erode`: env::actorPbr's surface one UV pair up, a frame map (cut by
/// IGCScalarFrame) in the first; what it erodes darkens and is what the alpha test keeps.
public struct EnvActorPbrErode : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9(), uv45 = i.texcoord10();
        float3 viewNormal = i.viewNormal();
        float3 rim = viewNormal - mat(HitFlashNormalMapInfluence) * viewNormal;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 frame = sampleMap(tex87, i.texcoord7().xy);
        float eroded = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0) *
                       (1.0 - frame.y);
        float4 base = sampleMap(albedo, uv01.xy);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 color = clamp(mat(ColorIntensity), 1.0, 100.0) * lerp(hit.tint * base.rgb, flashColor, saturate(hit.strength));

        Surface s;
        // Not the nearest float to -8: the game's, one ulp nearer 0.
        s.albedo = (eroded * asfloat(0xC0FFFFFFu)) * color + color;
        s.roughness = sampleMap(roughness, uv45.xy).x;
        s.metal = sampleMap(metal, i.texcoord7().zw).x;
        s.ao = sampleMap(ao, uv01.zw).x;
        s.normal = unpackNormal(sampleMap(normal, uv23.xy).xy);
        s.emission = (sampleMap(tex86, uv23.zw).x * mat(EmissiveMultiplier) + hit.strength) /
                     tex151.Sample(exposureSampler, float2(0.0, 0.0)).x;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = eroded;
        return s;
    }
};

/// `igc_character_gbuff_lit_pbr_erode_mask`: EnvIgcCharacterErode (its second detail blend
/// scaled by invLen1 first) with a mask map worn by the same frame scalar; what both wear
/// darkens (by 0.4, twentyfold) and is what the alpha test keeps.
public struct EnvIgcCharacterErodeMask : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12();
        IgcDetail detail = igcDetailRs1First(i, uv11.zw, uv10.zw, uv11.xy, uv12.xy, uv10.xy);
        float4 frame = sampleMap(tex87, uv12.zw);
        float scalar = clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002);
        float alpha = clamp(1.0 - frame.x / scalar, 0.0, 1.0) * (1.0 - frame.y);
        float mask = clamp(1.0 - sampleMap(tex93, i.texcoord14().xy).x / scalar, 0.0, 1.0);
        float3 tinted = mat(IGCColorTint).xyz * sampleMap(albedo, uv8.zw).rgb;

        actor::Surface s;
        // Not the nearest float to -0.4: the game's.
        s.albedo = (tinted * asfloat(0xBECCCCCCu)) * ((alpha * 20.0) * mask) + tinted;
        s.roughness = env::igcContrast(detail.rough);
        s.viewNormal = tangentToView(env::igcTilt(detail.normal, mat(IGCOverallNormalIntensity)), i);
        s.metal = sampleMap(metal, uv8.xy).x;
        s.ao = sampleMap(ao, uv9.zw).x;
        s.emission = 0.0;
        s.visible = true;
        s.alpha = mask * alpha;
        return s;
    }
};
