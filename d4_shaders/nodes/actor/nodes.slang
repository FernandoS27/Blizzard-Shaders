// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Nodes the character graphs share. Only nodes whose float order is the same in
// every program that uses them live here; where the game's compiler reassociated
// a node differently from graph to graph, the graph spells it.

#include "prelude.slangh"

/// What a held death's flag (any above 0) floors to 1.
public static const float kHoldStep = 10000.0;
/// The highlight's weight over a colour.
public static const float kHighlightWeight = 0.25;
/// The iridescence's power at its inverse.
public static const float kIridescentInverse = 0.33;
/// The eye twitch: the jitter's band (breathing by 0.075 about 0.15 and -0.3), the jitter's
/// pace along v, the shake's pace and size, the pull's swing and reach, the swing's start
/// and fall.
public static const float kTwitchBandBreath = 0.075;
public static const float kTwitchBandHigh = 0.15;
public static const float kTwitchBandLow = 0.3;
public static const float kTwitchPaceV = 4.0;
public static const float kTwitchShakePace = 150.0;
public static const float kTwitchShake = 0.00015;
public static const float kTwitchPull = 0.06;
public static const float kTwitchPullReach = 0.08;
public static const float kTwitchSwing = 0.04;
public static const float kTwitchSwingFall = asfloat(0x3BF5C28Eu);
/// A dye mask's byte.
public static const float kDyeMaskBytes = 255.0;
/// The cloth fuzz's peak power and lift.
public static const float kFuzzPeakPower = 1.5;
public static const float kFuzzLift = 0.1;

namespace diablo4::actor
{
/// The colour a PvP-flagged actor's albedo turns toward.
public static const float3 kPvpTint = float3(0.5, 0.01, 0.01);

/// Where the rim glow faces: up and toward the camera, (0, 2, -1) normalised.
public static const float3 kRimGlowDirection = float3(0.0, 0.8944272, -0.4472136);

/// One unit of HairHighlightShift in radians (6 degrees).
public static const float kHairShiftRadians = 0.10472;

/// The rim glow: the facing toward kRimGlowDirection to this power, scaled, and the
/// shape to its own power; then its gain over the rim and the height's square, and the
/// bias on its strength.
public static const float kRimFacingPower = 0.6;
public static const float kRimFacingScale = 0.4;
public static const float kRimShapePower = 1.5;
public static const float kRimGlowGain = 5.0;
public static const float kRimGlowHeightGain = 0.1;
public static const float kRimGlowBias = 0.15;

/// The smallest extent a bounds' height is divided by.
public static const float kMinBoundsExtent = 0.001;

/// A dye mask byte's channel is its top three bits.
public static const uint kDyeChannelShift = 5u;

/// The material fresnel: (1 - n·v), less |n·v| - n·v when two-sided, to a power
/// and a slope.
public float fresnel(float nDotV, float twoSided, float power, float slope)
{
    return saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * (twoSided < 0.5 ? 0.0 : 1.0), power) * slope);
}

/// The object position's place along one axis of the appearance's bounds.
public float boundsAt(float4 objectPos, int axis)
{
    return (objectPos[axis] - boundsMin()[axis]) / (boundsMax()[axis] - boundsMin()[axis]);
}

/// The angle around the bounds' vertical axis, 0..1.
public float boundsAngle(float4 objectPos)
{
    return angleTurns(toSigned(boundsAt(objectPos, 1)), toSigned(boundsAt(objectPos, 0)));
}

/// The UV wrapped around the bounds: the angle, and the depth down from their top.
/// Inlined by slangc, so a `?:` choosing it keeps the game's select (the Butcher's).
[ForceInline] public float2 boundsCylinderUv(float4 objectPos) { return float2(boundsAngle(objectPos), 1.0 -
                                                                               boundsAt(objectPos, 2)); }

/// The height in the bounds, its span kept above a millimetre.
public float boundsHeight(float4 objectPos)
{
    return (objectPos.z - boundsMin().z) / max(boundsMax().z - boundsMin().z, kMinBoundsExtent);
}

/// The rim on the bounds' upper part: where the unit @p viewNormal faces
/// kRimGlowDirection, toward the silhouette, by the @p height in the bounds.
public float rimShape(float3 viewNormal, float height)
{
    float facing = powExp2(saturate(dot(viewNormal, kRimGlowDirection)), kRimFacingPower);
    float silhouette = exp2(log2(1.0 - abs(viewNormal.z)));
    return powExp2(max(facing * kRimFacingScale * height * silhouette, kFloatEpsilon), kRimShapePower);
}

/// The rim glow's amount over the @p rim, and its strength (CBActor 61.w).
public float rimGlowAmount(float rim, float height) { return rim * kRimGlowGain + height * height *
    kRimGlowHeightGain; }
public float rimGlowStrength() { return max(surfaceState().w + kRimGlowBias, 0.0); }

/// The rim glow on the bounds' upper part, by its strength.
public float rimGlow(float3 viewNormal, float height)
{
    return rimGlowStrength() * rimGlowAmount(rimShape(viewNormal, height), height);
}

/// The override colour's weight on the @p rim: the rim glow by the colour's alpha
/// byte (1/255 first, as the programs multiply it), then by its strength.
public float rimOverrideWeight(float rim, float height)
{
    return ((rimGlowAmount(rim, height) * kByteStep) * float(asuint(surfaceState().z) >> 24)) *
           rimGlowStrength();
}

/// A dead actor's darkening, 0..1 over the duration, unless @p held is set (row 59's y
/// where the program reads blood, its x where it does not).
public float deathDarken(float duration, float held)
{
    float dying = saturate(appearance::age() / duration);
    return saturate(smoothCurve(dying)) * (1.0 - floor(saturate(held * kHoldStep)));
}

/// The hit flash's proximity mask: 1 within the distance of the hit, off when unused.
public float hitProximity(float3 viewPosition, float use, float distance)
{
    float3 d = viewPosition - hitPosition();
    return use > 0.5 ? saturate(distance - sqrt(d.x * d.x + d.y * d.y + d.z * d.z)) : 1.0;
}

/// How a hit flash rides the fresnel (CBActor 0.z, the tint's 2.y): any mode past
/// Fresnel is Inverse.
public enum HitFlashFresnel
{
    Flat = 0,
    Fresnel = 1,
    Inverse = 2,
}

/// A hit flash fresnel by its HitFlashFresnel @p mode.
public float hitFlashByMode(float mode, float fresnel)
{
    return mode > HitFlashFresnel.Fresnel ? 1.0 - fresnel
         : mode == HitFlashFresnel.Fresnel ? fresnel
         : 1.0;
}

/// How wet the actor is: its wetness (CBActor 61.x) and the material's bias.
public float wetness() { return saturate(surfaceState().x + mat(WetnessBias)); }

/// The selection highlight's fresnel at @p nDotV, and its colour by that fresnel.
public float highlightFresnel(float nDotV) { return powExp2(1.0 - nDotV, mat(ChrHighlightFresnelPower)); }
public float3 highlight(float nDotV) { return highlightColor() * highlightFresnel(nDotV); }

/// @p color darkened by death (toward DeathDarkenMultiplier), a quarter of the highlight over it.
public float3 darkenAndHighlight(float3 color, float death, float3 highlight)
{
    return highlighted(lerp(color, mat(DeathDarkenMultiplier) * color, death), highlight);
}

/// The hit flash's fresnel: the mapped @p viewNormal laid on the geometric
/// @p geomNormal, which leans toward it by the material's influence, against @p viewDir.
public float hitFlashFresnel(float3 viewNormal, float3 geomNormal, float3 viewDir)
{
    float3 laid = float3(viewNormal.z * geomNormal.x + viewNormal.x * geomNormal.z,
                         viewNormal.z * geomNormal.y + viewNormal.y * geomNormal.z, viewNormal.z * geomNormal.z);
    float3 leaned = (normalize(laid) - geomNormal) * mat(HitFlashNormalMapInfluence) + geomNormal;
    return saturate(powExp2(abs(dot(viewDir, leaned)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
}

/// The hit flash (CBActor 1..5) at a fresnel: its strength, boosted while wet; the
/// tint's weight; its colour, if the material takes it; the mask around the hit.
public struct HitFlash
{
    public float boosted, tintWeight, proximity;
    public float3 color;

    public __init(float fresnel, float3 viewPosition)
    {
        float4 flash = hitFlash();
        float amount = (flash.w * powExp2(saturate(hitFlashByMode(flash.z, fresnel)), flash.y)) * flash.x;
        boosted = scene::daylight() * (amount * (hitFlashTintShape().z + 1.0) - amount) + amount;
        tintWeight = powExp2(saturate(hitFlashByMode(hitFlashTintShape().y, fresnel)), flash.y);
        color = matOn(ColorHitflashEnabled) ? hitFlashColor() : float3(0.0, 0.0, 0.0);
        proximity = hitProximity(viewPosition, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
    }

    /// @p albedo tinted, then toward the flash's colour, within the proximity.
    public float3 over(float3 albedo)
    {
        float3 tinted = saturate((hitFlashTint() - 1.0) * tintWeight + 1.0) * albedo;
        return proximity * ((tinted - albedo) + (color - tinted) * saturate(boosted)) + albedo;
    }

    /// What the flash emits.
    public float emission() { return proximity * boosted; }
};

/// @p color toward kPvpTint as the actor is PvP-flagged (@p pvp).
public float3 pvpTinted(float3 color, float pvp) { return lerp(color, kPvpTint, pvp); }

/// @p color with a quarter of the selection @p highlight over it.
public float3 highlighted(float3 color, float3 highlight) { return mad(kHighlightWeight, highlight, color); }

/// The hair highlight's shift along the strand, in radians.
public float hairShift() { return mat(HairHighlightShift) * kHairShiftRadians; }

/// The iridescence's fresnel @p power, toward 0.33 / power as @p inverse goes 0..1.
public float iridescentPower(float power, float inverse) { return (kIridescentInverse / power - power) * inverse +
    power; }

/// The emissive map (at @p uv), weighted by the emissive fresnel at @p gDotV, inverted
/// when the material says so.
public float emissiveMap(float2 uv, float gDotV)
{
    float fresnel = fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
    return sampleMap(actor::emissiveTextureMap, uv).x * invertBy(fresnel, mat(FresnelInverseEmissive));
}

/// The emissive colour: the colour map's, through CBMatTex row @p matTexRow, at
/// @p uv or around the bounds as the material says; else the material's colour.
public float3 emissiveColor(float4 objectPos, float2 uv, uint matTexRow)
{
    float2 at = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? boundsCylinderUv(objectPos) : uv;
    return mat(EmissiveColorSource) == ColorSource.Texture ?
        sampleMap(actor::emissiveColorMap, matTexTransform(matTexRow, at)).xyz
                                           : mat(EmissiveColor).xyz;
}

/// The eye's twitch (`EyeballTwitch*`): how far a UV is pulled back along the mask's
/// direction, and its shake. Kept apart from the UV it moves, so the vertex graph can take
/// its UV after the twitch, as the game's program does.
public struct EyeTwitch
{
    public float2 pull, shake;
    public float2 moved(float2 uv) { return (uv - pull) + shake; }
};

/// The twitch the mask (@p mask) seeds at @p twitchTime (the time at EyeballTwitchSpeed):
/// the mask hashes the jitter's pace and offsets its phase; the jitter swings within a band
/// that breathes with the phase, pulls along @p dir (the mask's direction, about 0) and
/// shakes fast and small.
public EyeTwitch eyeTwitch(float mask, float2 dir, float twitchTime)
{
    float hash = hash(mask);
    float phase = mask + twitchTime * 2.0;
    float hi = (min(max(sin(phase), -1.0), 1.0) + 1.0) * kTwitchBandBreath + kTwitchBandHigh;
    float lo = (min(max(cos(phase), -1.0), 1.0) + 1.0) * kTwitchBandBreath + -kTwitchBandLow;
    float jitterU = min(max(sin((min(max(mask * 2.0, 0.0), 1.0) + 2.0) * twitchTime), lo), hi);
    float jitterV = min(max(cos((twitchTime * kTwitchPaceV) * hash), lo), hi);
    float shakeCos = cos(twitchTime * kTwitchShakePace), shakeSin = sin(twitchTime * kTwitchShakePace);
    float pull = (min(max(cos(mask * twitchTime), -1.0), 1.0) + 1.0) * kTwitchPull + -kTwitchPull;
    float swing = kTwitchSwing - min(max(phase, 0.0), 2.0) * kTwitchSwingFall;
    float pullWeight = abs(jitterU) / hi;
    EyeTwitch twitch;
    twitch.pull = float2(((dir.x * kTwitchPullReach) * pull) * pullWeight, ((dir.y * -kTwitchPullReach) * pull) *
                         pullWeight);
    twitch.shake = float2((swing * jitterU + shakeCos * kTwitchShake) * mat(EyeballTwitchScale),
                          (swing * jitterV + (shakeCos + shakeSin) * kTwitchShake) * mat(EyeballTwitchScale));
    return twitch;
}

/// The override colour CBActor 61.z holds as RGBA8.
public float4 overrideColor() { return unpackRgba8(asuint(surfaceState().z)); }

/// The dye mask's channel at uv: 1..8 by the top three bits, 0 where the mask is empty.
public uint dyeChannel(float mask)
{
    return !(mask <= 0.0) ? (uint(mask * kDyeMaskBytes) >> kDyeChannelShift) + 1u : 0u;
}

/// Which of the three detail sets the dye mask's channel takes (CBAppearance
/// 14..15): 1 in that set's component.
public float3 detailSetWeights(float dyeMask)
{
    uint set = uint(detailSetOfChannel(dyeChannel(dyeMask)));
    return float3(set == 1u ? 1.0 : 0.0, set == 2u ? 1.0 : 0.0, set == 3u ? 1.0 : 0.0);
}

/// The three detail sets: the dye mask (dyeMaskMap) at this texel, which set its channel
/// takes, and each set's normal map (detailNormalMap1..3) and roughness map (detailRoughnessMap1..3)
/// at that set's UV.
public struct DetailSets
{
    public float mask;
    public float3 weight;
    float2 uv1, uv2, uv3;

    public __init(float2 maskUv, float2 set1, float2 set2, float2 set3)
    {
        mask = sampleMap(dyeMaskMap, maskUv).x;
        weight = detailSetWeights(mask);
        uv1 = set1;
        uv2 = set2;
        uv3 = set3;
    }

    /// Each set's normal map, as a layer.
    public DetailLayer normal1() { return DetailLayer(toSigned(sampleMap(detailNormalMap1, uv1).xy), weight.x,
                                                      mat(NormalIntensityDetailMap1)); }
    public DetailLayer normal2() { return DetailLayer(toSigned(sampleMap(detailNormalMap2, uv2).xy), weight.y,
                                                      mat(NormalIntensityDetailMap2)); }
    public DetailLayer normal3() { return DetailLayer(toSigned(sampleMap(detailNormalMap3, uv3).xy), weight.z,
                                                      mat(NormalIntensityDetailMap3)); }

    /// The unit normal @p base with the three sets laid over it in turn, by
    /// DetailNormal.over or, as other graphs lay them, overStepwise (the heroes
    /// lay only the third so, the items only the second).
    public float3 laid(float3 base) { return DetailNormal(base, normal1()).over(normal2()).over(normal3()).unit(); }
    public float3 laidStepwise(float3 base)
    {
        return DetailNormal(base, normal1()).overStepwise(normal2()).overStepwise(normal3()).unit();
    }
    public float3 laidLastStepwise(float3 base)
    {
        return DetailNormal(base, normal1()).over(normal2()).overStepwise(normal3()).unit();
    }
    public float3 laidSecondStepwise(float3 base)
    {
        return DetailNormal(base, normal1()).overStepwise(normal2()).over(normal3()).unit();
    }

    /// Each set's roughness offset: its map from -1..1, by its weight and intensity.
    public float rough1() { return (toSigned(sampleMap(detailRoughnessMap1, uv1).x) * weight.x) *
        mat(RoughnessIntensityDetailMap1); }
    public float rough2() { return (toSigned(sampleMap(detailRoughnessMap2, uv2).x) * weight.y) *
        mat(RoughnessIntensityDetailMap2); }
    public float rough3() { return (toSigned(sampleMap(detailRoughnessMap3, uv3).x) * weight.z) *
        mat(RoughnessIntensityDetailMap3); }

    /// The three offsets summed, and @p base offset by them, saturated: the
    /// heroes add the sum to the base; the mounts add set 2 to it first.
    public float roughnessOffset() { return (rough1() + rough2()) + rough3(); }
    public float roughness(float base) { return saturate(roughnessOffset() + base); }
    public float roughnessMount(float base) { return saturate(((rough2() + base) + rough1()) + rough3()); }
};

/// The dye texture's value as a place on a dye's ramp, by the material's levels:
/// min..mid onto 0..0.5 and mid..max onto 0.5..1, blended by the value.
public float dyeRampCoord(float value)
{
    float lo = (value - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
    float hi = (value - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
    return lerp(lo, hi, value);
}

/// The dye over @p color and @p roughness. The dye mask's channel picks the dye
/// (none where the mask is empty or dyes are off); @p ramp reads its ramp of
/// three colours, and its roughness offset is added.
public void applyDye(float mask, float ramp, inout float3 color, inout float roughness)
{
    uint channel = (mask <= 0.0 || !dyesOn()) ? 0u : (uint(mask * kDyeMaskBytes) >> kDyeChannelShift) + 1u;
    if (channel != 0u)
    {
        uint dye = channel - 1u;
        uint row = dye * 3u;
        float rampT = ramp * 2.0;
        if (ramp > 0.5)
            color = lerp(dyeRamp(row + 1u).xyz, dyeRamp(row + 2u).xyz, rampT - 1.0);
        else
            color = lerp(dyeRamp(row).xyz, dyeRamp(row + 1u).xyz, rampT);
        roughness = saturate(dyeRoughness(dye) + roughness);
    }
}

/// An albedo and a roughness under the dye the mask picks (applyDye), its ramp's
/// place from the dye texture (dyeRampMap): x the ramp's value, y the dye's opacity and,
/// where the material packs it, z the metal.
public struct Dye
{
    public float4 tex;
    public float3 color;
    public float roughness;

    public __init(float2 uv, float mask, float3 albedo, float rough)
    {
        tex = sampleMap(dyeRampMap, uv);
        color = albedo;
        roughness = rough;
        applyDye(mask, dyeRampCoord(tex.x), color, roughness);
    }

    /// @p albedo toward the dyed colour, by the dye's opacity where the material packs it.
    public float3 over(float3 albedo) { return lerp(albedo, color, matOn(UsesDyeOpacityPackedTexture) ? tex.y : 1.0); }
};

/// @p color tinted by the vertex colour, as much as VertexColorInfluence says,
/// where the material uses it.
public float3 vertexColorTinted(float3 color, Interpolants i)
{
    if (matOn(UseVertexColor))
        color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
    return color;
}

/// The emissive mask sharpened about EmissiveSharpenMiddleValue, where the
/// material sharpens it.
public float emissiveSharpen(float mask)
{
    float width = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
    return matOn(UseSharpen) ? saturate(((width - mat(EmissiveSharpenMiddleValue)) + mask) / (width * 2.0)) : mask;
}

/// Cloth's fuzzy sheen: darker face on, lifted toward the silhouette, the more the
/// brighter the albedo.
public float3 clothFuzz(float3 albedo, float3 viewDir, float3 normal, float effect, float power)
{
    float fuzz = powExp2(1.0 - abs(dot(viewDir, normal)), power);
    float peak = albedo.y < albedo.z ? albedo.z : albedo.y;
    peak = powExp2(albedo.x < peak ? peak : albedo.x, kFuzzPeakPower);
    float3 dark = (fuzz * (effect - 1.0) + 1.0) * albedo;
    return lerp(dark, (effect * kFuzzLift) * fuzz + albedo, peak);
}

/// An item's emission over the exposure: its emissive maps (@p emissive), dimmed
/// under blood, then the rim glow, the hit flash's and the highlight's.
public float itemEmission(float emissive, Blood blood, float glow, HitFlash hit, float highlightFresnel)
{
    return ((((mat(EmissiveTextureMultiplier) * emissive) * mat(EmissiveMultiplier)) * blood.emissionScale() + glow) +
            hit.emission() + lumaRec709(highlightColor()) * highlightFresnel) /
           viewExposure();
}

} // namespace diablo4::actor

namespace diablo4
{
/// A material @p map read as sampleMap does, through @p mapSampler.
public float4 sampleMapWith(Texture2D<float4> map, SamplerState mapSampler, float2 uv)
{
    float2 gradScale = scene::gradientScale();
    return map.SampleGrad(mapSampler, uv, ddxCoarse(uv) * gradScale.x, ddyCoarse(uv) * gradScale.y);
}
} // namespace diablo4

/// The position's angle around one of the bounds' axes and its height along it, the
/// position mirrored through the origin when asked (the bounds are not).
float2 heroCylinderUv(float3 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 lo = actor::boundsMin().xyz, hi = actor::boundsMax().xyz, objTurned = obj;
    if (dir == CylinderAxis.Y)
    {
        objTurned = obj.zxy;
        lo = lo.zxy;
        hi = hi.zxy;
    }
    else if (dir == CylinderAxis.X)
    {
        objTurned = obj.yzx;
        lo = lo.yzx;
        hi = hi.yzx;
    }
    objTurned = matOn(InvertCylindricalUVs) ? -objTurned : objTurned;
    float x = (objTurned.x - lo.x) / (hi.x - lo.x) * 2.0 - 1.0;
    float y = (objTurned.y - lo.y) / (hi.y - lo.y) * 2.0 - 1.0;
    return float2(angleTurns(y, x), 1.0 - (objTurned.z - lo.z) / (hi.z - lo.z));
}
