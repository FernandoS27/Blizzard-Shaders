// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Nodes the character graphs share. Only nodes whose float order is the same in
// every program that uses them live here; where the game's compiler reassociated
// a node differently from graph to graph, the graph spells it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The roughness frost and blood lay over a surface, as much as they cover it.
public static const float kD4FrostRoughness = 0.800000012;
public static const float kD4BloodRoughness = 0.100000001;

/// How much of a surface's emission blood hides where it covers it.
public static const float kD4BloodEmissionHidden = 0.920000017;

/// The colour a PvP-flagged actor's albedo turns toward.
public static const float3 kD4PvpTint = float3(0.5, 0.00999999978, 0.00999999978);

/// Where the rim glow faces: up and toward the camera, (0, 2, -1) normalised.
public static const float3 kD4RimGlowDirection = float3(0.0, 0.89442718, -0.44721359);

/// One unit of HairHighlightShift in radians (6 degrees).
public static const float kD4HairShiftRadians = 0.104719996;

/// How much wetness darkens an albedo at most (before metalness spares it).
public static const float kD4WetDarkening = 0.649999976;
/// How much of a hair's roughness full wetness takes away.
public static const float kD4HairWetSmoothing = 0.600000024;

/// The material fresnel: (1 - n·v), less |n·v| - n·v when two-sided, to a power
/// and a slope.
public float d4ActorFresnel(float nDotV, float twoSided, float power, float slope)
{
    return saturate(d4Pow((1.0 - nDotV) - (abs(nDotV) - nDotV) * (twoSided < 0.5 ? 0.0 : 1.0), power) * slope);
}

/// The object position's place along one axis of the appearance's bounds.
public float d4BoundsAt(float4 objectPos, int axis)
{
    return (objectPos[axis] - d4BoundsMin()[axis]) / (d4BoundsMax()[axis] - d4BoundsMin()[axis]);
}

/// The angle around the bounds' vertical axis, 0..1.
public float d4BoundsAngle(float4 objectPos)
{
    return d4AngleTurns(d4BoundsAt(objectPos, 1) * 2.0 - 1.0, d4BoundsAt(objectPos, 0) * 2.0 - 1.0);
}

/// The height in the bounds, its span kept above a millimetre.
public float d4BoundsHeight(float4 objectPos)
{
    return (objectPos.z - d4BoundsMin().z) / max(d4BoundsMax().z - d4BoundsMin().z, 0.00100000005);
}

/// Blood: the blood map laid around the bounds (angle, height), fading toward the
/// bounds' sides, scaled by the actor's bloodiness and the material's bias, times
/// the blood colour's alpha.
public float d4ActorBlood(Texture2D<float4> bloodMap, float4 objectPos, float bias, float colorAlpha)
{
    float bu = d4BoundsAt(objectPos, 0), bv = d4BoundsAt(objectPos, 1);
    float edge = saturate((sin(bu * 3.1400001) * sin(bv * 3.1400001) - 0.899999976) * 9.99999809);
    float angle = d4BoundsAngle(objectPos);
    float height = 1.0 - d4BoundsAt(objectPos, 2);
    float2 grad = float2(d4SeamlessTurns(angle), height);
    float blood = bloodMap.SampleGrad(d4Sampler0, float2(angle * 2.0, height * 2.0), d4DdxCoarse(grad), d4DdyCoarse(grad)).x;
    return colorAlpha * saturate((1.0 - edge * edge * (3.0 - edge * 2.0)) * (d4Bloodiness() + bias) * blood);
}

/// The rim on the bounds' upper part: where the unit @p viewNormal faces
/// kD4RimGlowDirection, toward the silhouette, by the @p height in the bounds.
public float d4RimShape(float3 viewNormal, float height)
{
    float facing = d4Pow(saturate(dot(viewNormal, kD4RimGlowDirection)), 0.600000024);
    return d4Pow(max(facing * 0.400000006 * height * exp2(log2(1.0 - abs(viewNormal.z))), kD4FloatEpsilon), 1.5);
}

/// The rim glow's amount over the @p rim, and its strength (CBActor 61.w).
public float d4RimGlowAmount(float rim, float height) { return rim * 5.0 + height * height * 0.100000001; }
public float d4RimGlowStrength() { return max(d4ActorSurfaceState().w + 0.150000006, 0.0); }

/// The rim glow on the bounds' upper part, by its strength.
public float d4ActorRimGlow(float3 viewNormal, float height)
{
    return d4RimGlowStrength() * d4RimGlowAmount(d4RimShape(viewNormal, height), height);
}

/// The override colour's weight on the @p rim: the rim glow by the colour's alpha
/// byte (1/255 first, as the programs multiply it), then by its strength.
public float d4RimOverrideWeight(float rim, float height)
{
    return ((d4RimGlowAmount(rim, height) * kD4ByteStep) * float(asuint(d4ActorSurfaceState().z) >> 24)) *
           d4RimGlowStrength();
}

/// A dead actor's darkening, 0..1 over the duration, unless @p held is set (row 59's y
/// where the program reads blood, its x where it does not).
public float d4DeathDarken(float duration, float held)
{
    float dying = saturate(d4AppearanceAge() / duration);
    return saturate(d4SmoothCurve(dying)) * (1.0 - floor(saturate(held * 10000.0)));
}

/// The hit flash's proximity mask: 1 within the distance of the hit, off when unused.
public float d4HitProximity(float3 viewPosition, float use, float distance)
{
    float3 d = viewPosition - d4HitPosition();
    return use > 0.5 ? saturate(distance - sqrt(d.x * d.x + d.y * d.y + d.z * d.z)) : 1.0;
}

/// A hit flash fresnel by mode: 1 the fresnel, above 1 its inverse, else flat.
public float d4HitFlashByMode(float mode, float fresnel)
{
    return mode > 1.0 ? 1.0 - fresnel : (mode == 1.0 ? fresnel : 1.0);
}

/// How wet the actor is: its wetness (CBActor 61.x) and the material's bias.
public float d4ActorWetness() { return saturate(d4ActorSurfaceState().x + mat(WetnessBias)); }

/// The selection highlight's fresnel at @p nDotV, and its colour by that fresnel.
public float d4ActorHighlightFresnel(float nDotV) { return d4Pow(1.0 - nDotV, mat(ChrHighlightFresnelPower)); }
public float3 d4ActorHighlight(float nDotV) { return d4HighlightColor() * d4ActorHighlightFresnel(nDotV); }

/// @p color darkened by death (toward DeathDarkenMultiplier), a quarter of the highlight over it.
public float3 d4DarkenAndHighlight(float3 color, float death, float3 highlight)
{
    return d4Highlighted(lerp(color, mat(DeathDarkenMultiplier) * color, death), highlight);
}

/// The hit flash's fresnel: the mapped @p viewNormal laid on the geometric
/// @p geomNormal, which leans toward it by the material's influence, against @p viewDir.
public float d4HitFlashFresnel(float3 viewNormal, float3 geomNormal, float3 viewDir)
{
    float3 laid = float3(viewNormal.z * geomNormal.x + viewNormal.x * geomNormal.z,
                         viewNormal.z * geomNormal.y + viewNormal.y * geomNormal.z, viewNormal.z * geomNormal.z);
    float3 leaned = (normalize(laid) - geomNormal) * mat(HitFlashNormalMapInfluence) + geomNormal;
    return saturate(d4Pow(abs(dot(viewDir, leaned)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
}

/// The hit flash (CBActor 1..5) at a fresnel: its strength, boosted while wet; the
/// tint's weight; its colour, if the material takes it; the mask around the hit.
public struct D4ActorHitFlash
{
    public float boosted, tintWeight, proximity;
    public float3 color;

    public __init(float fresnel, float3 viewPosition)
    {
        float4 flash = d4HitFlash();
        float amount = (flash.w * d4Pow(saturate(d4HitFlashByMode(flash.z, fresnel)), flash.y)) * flash.x;
        boosted = d4Wetness().x * (amount * (d4HitFlashTintShape().z + 1.0) - amount) + amount;
        tintWeight = d4Pow(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, fresnel)), flash.y);
        color = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        proximity = d4HitProximity(viewPosition, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
    }

    /// @p albedo tinted, then toward the flash's colour, within the proximity.
    public float3 over(float3 albedo)
    {
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * albedo;
        return proximity * ((tinted - albedo) + (color - tinted) * saturate(boosted)) + albedo;
    }

    /// What the flash emits.
    public float emission() { return proximity * boosted; }
};

/// The metal written under frost: boosted (d4BoostedMetal), then bared by @p frost.
public float d4FrostedMetal(float metalness, float frost)
{
    float metal = d4BoostedMetal(metalness);
    return metal - metal * frost;
}

/// The roughness written under frost: toward kD4FrostRoughness by @p frost.
public float d4FrostedRoughness(float roughness, float frost) { return lerp(roughness, kD4FrostRoughness, frost); }

/// The roughness written under blood: toward kD4BloodRoughness by @p blood.
public float d4BloodiedRoughness(float roughness, float blood) { return lerp(roughness, kD4BloodRoughness, blood); }

/// The share of the emission blood leaves where it covers a surface.
public float d4BloodEmissionScale(float blood) { return 1.0 - clamp(blood, 0.0, 1.0) * kD4BloodEmissionHidden; }

/// @p color toward kD4PvpTint as the actor is PvP-flagged (@p pvp).
public float3 d4PvpTinted(float3 color, float pvp) { return lerp(color, kD4PvpTint, pvp); }

/// The frost's colour, and @p color toward it by @p frost.
public float3 d4FrostTint() { return float3(0.267358005, 0.363604009, 0.388909996); }
public float3 d4Frosted(float3 color, float frost) { return lerp(color, d4FrostTint(), frost); }

/// @p color with a quarter of the selection @p highlight over it.
public float3 d4Highlighted(float3 color, float3 highlight) { return mad(0.25, highlight, color); }

/// A hair's colour darkened by @p wet (the whole kD4WetDarkening), then frosted.
public float3 d4HairWetFrosted(float3 color, float wet, float frost)
{
    return d4Frosted((1.0 - wet * kD4WetDarkening) * color, frost);
}

/// A hair's @p roughness smoothed by @p wet: up to kD4HairWetSmoothing of it goes.
public float d4WetHairRoughness(float roughness, float wet) { return roughness * (1.0 - wet * kD4HairWetSmoothing); }

/// The hair highlight's shift along the strand, in radians.
public float d4HairShift() { return mat(HairHighlightShift) * kD4HairShiftRadians; }

/// The iridescence's fresnel @p power, toward 0.33 / power as @p inverse goes 0..1.
public float d4IridescentPower(float power, float inverse) { return (0.330000013 / power - power) * inverse + power; }

/// The ice map's xy (tex49) over the object's xy, the frost normals' source.
public float2 d4IceTexel(float4 objectPos) { return d4Sample(tex49, objectPos.xy * 3.0).xy; }

/// How much frost covers a point, before the frozen state (CBActor 61.y) scales it:
/// three reads of the frost map (a scrolling one, a fine one where the vertex mask
/// passes a tenth, a coarse one by @p coarseWeight), rising up the bounds.
float d4FrostCoverBy(float vertexMask, float coarseWeight, float4 objectPos, float2 uv0)
{
    float low = saturate((vertexMask - 0.100000001) * 2.0);
    float fine = low * d4Sample(tex46, objectPos.xy * 1.25).x;
    float coarse = d4Sample(tex46, objectPos.xy * 2.5).x * coarseWeight;
    float scrolled = d4Sample(tex46, mad(uv0, 2.0, d4FrostScroll())).x;
    return saturate(scrolled * (coarse + low * 0.699999988 * (fine * fine)) *
                    saturate(d4Pow(d4BoundsAt(objectPos, 2) * 1.25, 10.0)));
}

/// The coarse frost where the vertex mask passes 0.35, more where @p ao is open.
public float d4FrostCover(float vertexMask, float ao, float4 objectPos, float2 uv0)
{
    float high = d4Pow(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0);
    return d4FrostCoverBy(vertexMask, saturate(saturate(1.0 - d4Pow(ao, 15.0)) * high + high), objectPos, uv0);
}

/// d4FrostCover with the occlusion left out.
public float d4FrostCoverFlat(float vertexMask, float4 objectPos, float2 uv0)
{
    return d4FrostCoverBy(vertexMask, saturate(d4Pow(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0)),
                          objectPos, uv0);
}

/// The tangent-space @p normal frosted: toward the ice map's normal by @p frost.
public float3 d4FrostNormal(float3 normal, float frost, float4 objectPos)
{
    float2 ice = d4IceTexel(objectPos);
    float2 iceXy = ice * 2.0 - 1.0;
    return float3(frost * ((-0.200000003 - normal.x) + ice.x * 0.400000006) + normal.x,
                  frost * ((-0.200000003 - normal.y) + ice.y * 0.400000006) + normal.y,
                  frost * ((1.0 - normal.z) + (d4NormalZ(iceXy) - 1.0) * 0.200000003) + normal.z);
}

/// d4FrostNormal for the graphs that keep the normal map's texel doubled, @p raw
/// (= @p normalXy + 1), and the normal's z apart: the same blend, as the game's
/// compiler left it for them.
public float3 d4FrostNormalFromRaw(float2 raw, float2 normalXy, float normalZ, float frost, float4 objectPos)
{
    float2 ice = d4IceTexel(objectPos);
    float2 iceXy = ice * 2.0 - 1.0;
    return float3(frost * ((0.800000012 - raw.x) + ice.x * 0.400000006) + normalXy.x,
                  frost * ((0.800000012 - raw.y) + ice.y * 0.400000006) + normalXy.y,
                  frost * ((1.0 - normalZ) + (d4NormalZ(iceXy) - 1.0) * 0.200000003) + normalZ);
}

/// The emissive map (at @p uv), weighted by the emissive fresnel at @p gDotV, inverted
/// when the material says so.
public float d4ActorEmissiveMap(float2 uv, float gDotV)
{
    float fresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
    return d4Sample(tex201, uv).x * d4InvertBy(fresnel, mat(FresnelInverseEmissive));
}

/// The emissive colour: the colour map's, through CBMatTex row @p matTexRow, at
/// @p uv or around the bounds as the material says; else the material's colour.
public float3 d4ActorEmissiveColor(float4 objectPos, float2 uv, uint matTexRow)
{
    float2 at = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(objectPos), 1.0 - d4BoundsAt(objectPos, 2)) : uv;
    return mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(matTexRow, at)).xyz
                                           : mat(EmissiveColor).xyz;
}

/// The override colour CBActor 61.z holds as RGBA8.
public float4 d4ActorOverrideColor() { return d4UnpackRgba8(asuint(d4ActorSurfaceState().z)); }

/// The dye mask's channel at uv: 1..8 by the top three bits, 0 where the mask is empty.
public uint d4DyeChannel(float mask)
{
    return !(mask <= 0.0) ? (uint(mask * 255.0) >> 5) + 1u : 0u;
}

/// Which of the three detail sets the dye mask's channel takes (CBAppearance
/// 14..15): 1 in that set's component.
public float3 d4DetailSetWeights(float dyeMask)
{
    uint set = uint(d4DetailSetOfChannel(d4DyeChannel(dyeMask)));
    return float3(set == 1u ? 1.0 : 0.0, set == 2u ? 1.0 : 0.0, set == 3u ? 1.0 : 0.0);
}

/// The three detail sets: the dye mask (tex54) at this texel, which set its channel
/// takes, and each set's normal map (tex212..214) and roughness map (tex218..220)
/// at that set's UV.
public struct D4DetailSets
{
    public float mask;
    public float3 weight;
    float2 uv1, uv2, uv3;

    public __init(float2 maskUv, float2 set1, float2 set2, float2 set3)
    {
        mask = d4Sample(tex54, maskUv).x;
        weight = d4DetailSetWeights(mask);
        uv1 = set1;
        uv2 = set2;
        uv3 = set3;
    }

    /// Each set's normal map, as a layer.
    public D4DetailLayer normal1() { return D4DetailLayer(d4Sample(tex212, uv1).xy * 2.0 - 1.0, weight.x, mat(NormalIntensityDetailMap1)); }
    public D4DetailLayer normal2() { return D4DetailLayer(d4Sample(tex213, uv2).xy * 2.0 - 1.0, weight.y, mat(NormalIntensityDetailMap2)); }
    public D4DetailLayer normal3() { return D4DetailLayer(d4Sample(tex214, uv3).xy * 2.0 - 1.0, weight.z, mat(NormalIntensityDetailMap3)); }

    /// The unit normal @p base with the three sets laid over it in turn, by
    /// D4DetailNormal.over or, as other graphs lay them, overStepwise (the heroes
    /// lay only the third so, the items only the second).
    public float3 laid(float3 base) { return D4DetailNormal(base, normal1()).over(normal2()).over(normal3()).unit(); }
    public float3 laidStepwise(float3 base)
    {
        return D4DetailNormal(base, normal1()).overStepwise(normal2()).overStepwise(normal3()).unit();
    }
    public float3 laidLastStepwise(float3 base)
    {
        return D4DetailNormal(base, normal1()).over(normal2()).overStepwise(normal3()).unit();
    }
    public float3 laidSecondStepwise(float3 base)
    {
        return D4DetailNormal(base, normal1()).overStepwise(normal2()).over(normal3()).unit();
    }

    /// Each set's roughness offset: its map from -1..1, by its weight and intensity.
    public float rough1() { return ((d4Sample(tex218, uv1).x * 2.0 - 1.0) * weight.x) * mat(RoughnessIntensityDetailMap1); }
    public float rough2() { return ((d4Sample(tex219, uv2).x * 2.0 - 1.0) * weight.y) * mat(RoughnessIntensityDetailMap2); }
    public float rough3() { return ((d4Sample(tex220, uv3).x * 2.0 - 1.0) * weight.z) * mat(RoughnessIntensityDetailMap3); }

    /// The three offsets summed, and @p base offset by them, saturated: the
    /// heroes add the sum to the base; the mounts add set 2 to it first.
    public float roughnessOffset() { return (rough1() + rough2()) + rough3(); }
    public float roughness(float base) { return saturate(roughnessOffset() + base); }
    public float roughnessMount(float base) { return saturate(((rough2() + base) + rough1()) + rough3()); }
};

/// The dye texture's value as a place on a dye's ramp, by the material's levels:
/// min..mid onto 0..0.5 and mid..max onto 0.5..1, blended by the value.
public float d4DyeRampCoord(float value)
{
    float lo = (value - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
    float hi = (value - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
    return lerp(lo, hi, value);
}

/// The dye over @p color and @p roughness. The dye mask's channel picks the dye
/// (none where the mask is empty or dyes are off); @p ramp reads its ramp of
/// three colours, and its roughness offset is added.
public void d4ApplyDye(float mask, float ramp, inout float3 color, inout float roughness)
{
    uint channel = (mask <= 0.0 || !d4DyesOn()) ? 0u : (uint(mask * 255.0) >> 5) + 1u;
    if (channel != 0u)
    {
        uint dye = channel - 1u;
        uint row = dye * 3u;
        float rampT = ramp * 2.0;
        if (ramp > 0.5)
            color = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, rampT - 1.0);
        else
            color = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, rampT);
        roughness = saturate(d4DyeRoughness(dye) + roughness);
    }
}

/// An albedo and a roughness under the dye the mask picks (d4ApplyDye), its ramp's
/// place from the dye texture (tex56): x the ramp's value, y the dye's opacity and,
/// where the material packs it, z the metal.
public struct D4Dye
{
    public float4 tex;
    public float3 color;
    public float roughness;

    public __init(float2 uv, float mask, float3 albedo, float rough)
    {
        tex = d4Sample(tex56, uv);
        color = albedo;
        roughness = rough;
        d4ApplyDye(mask, d4DyeRampCoord(tex.x), color, roughness);
    }

    /// @p albedo toward the dyed colour, by the dye's opacity where the material packs it.
    public float3 over(float3 albedo) { return lerp(albedo, color, mat(UsesDyeOpacityPackedTexture) > 0.5 ? tex.y : 1.0); }
};

/// The albedo's factor under wetness: darker the wetter, less so the more metal.
public float d4WetDarken(float metalness, float wet)
{
    return (saturate(0.800000012 - metalness * 0.24000001) * -kD4WetDarkening) * wet + 1.0;
}

/// d4WetDarken for the monster and skin templates, which wetness darkens less.
public float d4WetDarkenMonster(float metalness, float wet)
{
    return (saturate(0.600000024 - metalness * 0.180000007) * -kD4WetDarkening) * wet + 1.0;
}

/// The roughness's factor under wetness: smoother the wetter, less so the more metal.
public float d4WetRoughness(float metalness, float wet) { return wet * (metalness * 0.0840000138 - 0.280000031) + 1.0; }

/// d4WetRoughness for the monster and skin templates.
public float d4WetRoughnessMonster(float metalness, float wet) { return wet * (metalness * 0.108000003 - 0.360000014) + 1.0; }

/// d4WetRoughness for items, which wetness smooths the most.
public float d4WetRoughnessItem(float metalness, float wet) { return wet * (metalness * 0.180000007 - 0.600000024) + 1.0; }

/// @p color tinted by the vertex colour, as much as VertexColorInfluence says,
/// where the material uses it.
public float3 d4VertexColorTinted(float3 color, D4Interpolants i)
{
    if (mat(UseVertexColor) > 0.5)
        color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
    return color;
}

/// The emissive mask sharpened about EmissiveSharpenMiddleValue, where the
/// material sharpens it.
public float d4EmissiveSharpen(float mask)
{
    float width = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
    return mat(UseSharpen) > 0.5 ? saturate(((width - mat(EmissiveSharpenMiddleValue)) + mask) / (width * 2.0)) : mask;
}

/// Cloth's fuzzy sheen: darker face on, lifted toward the silhouette, the more the
/// brighter the albedo.
public float3 d4ClothFuzz(float3 albedo, float3 viewDir, float3 normal, float effect, float power)
{
    float fuzz = d4Pow(1.0 - abs(dot(viewDir, normal)), power);
    float peak = albedo.y < albedo.z ? albedo.z : albedo.y;
    peak = d4Pow(albedo.x < peak ? peak : albedo.x, 1.5);
    float3 dark = (fuzz * (effect - 1.0) + 1.0) * albedo;
    return lerp(dark, (effect * 0.100000001) * fuzz + albedo, peak);
}

/// The engine's exposure, a 1x1 texture.
public float d4Exposure(Texture2D<float4> exposureMap, SamplerState mapSampler)
{
    return exposureMap.Sample(mapSampler, float2(0.0, 0.0)).x;
}

/// An item's emission over the exposure: its emissive maps (@p emissive), dimmed
/// under blood, then the rim glow, the hit flash's and the highlight's.
public float d4ItemEmission(float emissive, float blood, float glow, D4ActorHitFlash hit, float highlightFresnel)
{
    return ((((mat(EmissiveTextureMultiplier) * emissive) * mat(EmissiveMultiplier)) * d4BloodEmissionScale(blood) + glow) +
            hit.emission() + d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
           d4Exposure(tex151, exposureSampler);
}

// The dissolve map's sampler (its register per slot, from the translator). The
// exposure's sampler is env_prop_basic's `exposureSampler`.
#ifndef D4_S_dissolveSampler
#define D4_S_dissolveSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_dissolveSampler, 2)]]
#endif
SamplerState dissolveSampler : register(D4_S_dissolveSampler);
// A second dissolve map's (the monsters' noise).
#ifndef D4_S_dissolveNoiseSampler
#define D4_S_dissolveNoiseSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_dissolveNoiseSampler, 2)]]
#endif
SamplerState dissolveNoiseSampler : register(D4_S_dissolveNoiseSampler);

/// A material @p map read as d4Sample does, through @p mapSampler.
public float4 d4SampleWith(Texture2D<float4> map, SamplerState mapSampler, float2 uv)
{
    float2 gradScale = d4GradientScale();
    return map.SampleGrad(mapSampler, uv, d4DdxCoarse(uv) * gradScale.x, d4DdyCoarse(uv) * gradScale.y);
}
