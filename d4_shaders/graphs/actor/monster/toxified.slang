// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `toxified_monster_opaque_pbr` (layer 22): a monster turned to sludge by the raw vertex colour
// (TEXCOORD15). Where its red passes half, the albedo map under the gradient's top; elsewhere
// the three-colour gradient, its top by the green, shaded by a bubbling normal map (tex50) as
// the blue fills it, which with the bubbles cuts the alpha. The rest (blood, hit flash,
// wetness, death, highlight, rim) is MonsterOpaque's without the frost. The root is
// roots/blend/actor_blend_ps.slang, its alpha the graph's own (ActorBlendGraph).

#include "prelude.slangh"

namespace diablo4::toxified
{
/// The bubbles' normal map [inferred].
public property Texture2D<float4> bubbleMap { get { return tex50; } }

/// The bubbles' v scale on the albedo's set, and their normal's depth.
public static const float kBubbleV = 0.75;
public static const float kBubbleDepth = 1.5;
/// The bubbles' shade: this less the second read's green, tinted.
public static const float kShadeBias = 1.25;
public static const float3 kShadeTint = float3(1.0, 0.89938498, 0.50543201);
/// The gradient's top: past this along the green's square root.
public static const float kTopFloor = 0.25;
/// The fill's curves: their powers and the deep fade's.
public static const float kFillCube = 3.0;
public static const float kDeepPower = 25.0;
public static const float kDeepFade = 0.55;
/// The surface fades in over a twentieth of the depth gap.
public static const float kSoftSharpness = 20.0;

/// The gradient's top: mid toward top along the green @p green's square root.
public float3 gradientTop(float green)
{
    return lerp(mat(GradientColorMid1).xyz, mat(GradientColorTop1).xyz, saturate(powExp2(green, 0.5) + kTopFloor));
}

/// The gradient's colour at the green @p green and fill @p fill (1 - the blue), bottom toward
/// its top by the bubbles' depth @p bubble: the full curve where the red is set (@p red),
/// the cubic one where it is not.
public float3 gradient(float red, float green, float fill, float bubble)
{
    float depth = bubble * kBubbleDepth;
    float square = fill * fill * 2.0;
    float cube = powExp2(fill, kFillCube) * kFillCube;
    float full = saturate(((square + 1.0) - depth * depth) * square);       // formula
    float cubic = saturate(((kBubbleDepth - depth * depth) + cube) * cube); // formula
    return lerp(mat(GradientColorBottom1).xyz, gradientTop(green), lerp(cubic, full, ceil(red)));
}
} // namespace diablo4::toxified

/// Where the toxified monster's vertex program leaves its sets: metal and albedo in
/// TEXCOORD12, AO and the emissive map in 13, the normal and the emissive colour in 14, the
/// raw vertex colour in 15.
public struct MonsterToxifiedUvs
{
    public float2 metal, albedo, ao, emissive, normal, emissiveColor;
    public float4 paint;

    [ForceInline] public __init(Interpolants i)
    {
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), ao, emissive);
        split(i.texcoord14(), normal, emissiveColor);
        paint = i.texcoord15();
    }
};

/// The graph's alpha as it stands: the blend root's policy for a graph that softens its own.
public struct ActorBlendGraph : IActorBlendAlpha
{
    public static float alpha(actor::Surface s, Interpolants i) { return s.alpha; }
};

public struct MonsterToxified : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterToxifiedUvs uv = MonsterToxifiedUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float3 viewNormal = mul(unpackNormal(sampleMap(normal, uv.normal).xy), px.tbn);
        actor::HitFlash hit = px.hit(viewNormal);
        actor::Blood blood = px.blood();
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Emissive em = actor::Emissive(MonsterFrontPlain.mask(i), px, uv.emissive, uv.emissiveColor);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);

        // The sludge: the gradient shaded by the bubbles, or the albedo map under its top.
        float4 paint = uv.paint;
        float2 bubbleUv = float2(uv.albedo.x, uv.albedo.y * toxified::kBubbleV);
        float4 bubbles = sampleMap(toxified::bubbleMap, float2(uv.albedo.x * 2.0, bubbleUv.y));
        float3 shaded = toxified::gradient(paint.x, paint.y, 1.0 - paint.z,
                                           unpackNormal(sampleMap(toxified::bubbleMap, bubbleUv).xy).z) *
                        ((toxified::kShadeBias - bubbles.y) * toxified::kShadeTint);
        float shown = ceil(paint.x - 0.5);
        float3 base = lerp(shaded, sampleMap(albedo, uv.albedo).xyz * toxified::gradientTop(paint.y), shown);

        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = blood.albedo(em.over(base));
        color = actor::vertexColorTinted(hit.over(color), i) * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), px.height()));
        float term = em.term();

        // The blue's fill less the bubbles cuts whole or not at all, softened where the scene
        // meets the surface; the albedo's part is kept.
        float fill = 1.0 - paint.z;
        float cut = ceil(((paint.z + 1.0) - bubbles.x * 2.0) -
                         saturate(powExp2(fill, toxified::kDeepPower)) * toxified::kDeepFade);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float soft = powExp2(saturate(gap * toxified::kSoftSharpness), mat(AlphaSoftDist));

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(
            color, actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld()), highlight));
        s.roughness = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * sampleMap(ao, uv.ao).x;
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, blood.emissionScale() *
                                    (skin ? mat(EmissiveMin) * (1.0 - term) + term : term) + hit.emission()) +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = max(min(lerp(cut, 1.0, shown), soft), shown);
        return s;
    }
};
