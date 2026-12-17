// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The stages the actor graphs run in the same arithmetic: what a pixel reads besides its
// maps, the maps nearly every actor has, the emissive maps, the rim and the emission's
// exposure. A graph keeps the order of its layers; where its arithmetic differs, it
// spells its own line. Each stage stands for an expression the graphs wrote inline, so
// it is [ForceInline]: dxc sees the same shape.

#include "prelude.slangh"

/// The druid dissolve's reach up the bounds, and its noise's tiling along u.
static const float kDruidDissolveReach = 1.5;
static const float kDruidNoiseScaleU = 4.0;

namespace diablo4::actor
{
/// The UVs of the maps nearly every actor has. A family with more maps embeds this.
public struct Uvs
{
    public float2 metal, ao, albedo, normal, emissive, emissiveColor;
};

/// Where the actor template puts the first two UV sets (TEXCOORD8's and 9's xy); the
/// object position is ObjectLayout's (TEXCOORD7).
public struct PixelLayout
{
    public static float4 uv0(Interpolants i) { return float4(i.texcoord8().xy, i.texcoord9().xy); }
};

/// What an actor graph reads of its pixel besides the maps: the view-space position and
/// vertex normal, the object position, the first two UV sets, the tangent frame, and the
/// view vectors taken from them.
public struct Pixel
{
    public float3 viewPos, geomNormal;
    public float4 objectPos, uv0;
    public float3x3 tbn;
    /// Toward the camera, normalised once and twice (as the graphs do), and the vertex
    /// normal's facing toward it.
    public float3 viewDir, viewVec;
    public float gDotV;

    [ForceInline] public __init(Interpolants i)
    {
        viewPos = i.viewPosition();
        geomNormal = i.viewNormal();
        objectPos = ObjectLayout.objectPos(i);
        uv0 = PixelLayout.uv0(i);
        tbn = i.tangentFrame();
        viewDir = normalize(-viewPos);
        viewVec = normalize(viewDir);
        gDotV = dot(viewVec, normalize(geomNormal));
    }

    /// The blood map laid around the bounds, by the material's bias and colour.
    [ForceInline] public Blood blood() { return Blood(bloodMap, objectPos, mat(BloodinessBias), mat(BloodColor).w); }

    /// The hit flash at the fresnel of the mapped @p viewNormal.
    [ForceInline] public HitFlash hit(float3 viewNormal) { return HitFlash(hitFlashFresnel(viewNormal, geomNormal, viewDir), viewPos); }

    /// The height in the bounds.
    [ForceInline] public float height() { return boundsHeight(objectPos); }

    /// The rim glow of @p viewNormal (unnormalised) at the height in the bounds.
    [ForceInline] public float glow(float3 viewNormal) { return rimGlow(normalize(viewNormal), boundsHeight(objectPos)); }
};

/// The rim: its glow and the override colour (CBActor 61.z) it lays.
public struct Rim
{
    public float glow;
    public float4 overColor;

    [ForceInline] public __init(float glow)
    {
        this.glow = glow;
        overColor = overrideColor();
    }

    /// @p color toward the override colour, by its alpha on the glow.
    [ForceInline] public float3 over(float3 color) { return lerp(color, overColor.xyz, overColor.w * glow); }
};

/// The emissive mask, the fresnel-weighted emissive map, their weight on the emissive
/// colour, and that colour.
public struct Emissive
{
    public float mask, map, weight;
    public float3 color;

    /// @p mask the emissive mask; the map at @p mapUv, the colour map at @p colorUv.
    [ForceInline] public __init(float mask, Pixel px, float2 mapUv, float2 colorUv)
    {
        this.mask = mask;
        map = emissiveMap(mapUv, px.gDotV);
        weight = mat(EmissiveColorLerp) * mask + map;
        color = emissiveColor(px.objectPos, colorUv, D4_MATTEX_EMISSIVE);
    }
    [ForceInline] public __init(float mask, Pixel px, Uvs uv) { this = Emissive(mask, px, uv.emissive, uv.emissiveColor); }

    /// @p albedo toward the emissive colour.
    [ForceInline] public float3 over(float3 albedo) { return lerp(albedo, color, weight); }

    /// The emissive maps' emission, before blood dims it.
    [ForceInline] public float term() { return (mat(EmissiveTextureMultiplier) * (mask + map)) * mat(EmissiveMultiplier); }
};

/// The emission over the exposure: the selection @p highlight's share added to @p sum.
[ForceInline] public float emitted(float3 highlight, float sum)
{
    return mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), sum) / viewExposure();
}

/// The druid's form under the shapeshift: the ramp (@p rampTex, read at the bounds'
/// @p angle and the height less the dissolve's progress) run up or down, broken by a
/// noise (@p noiseTex).
[ForceInline] public float druidShapeshift(Texture2D<float4> rampTex, Texture2D<float4> noiseTex, float angle,
                                           Interpolants i)
{
    float4 run = dissolve();
    float2 uv = float2(angle, (kDruidDissolveReach - boundsAt(ObjectLayout.objectPos(i), 2)) - run.y * kDruidDissolveReach);
    float4 ramp = sampleMapWith(rampTex, dissolveSampler, uv);
    float4 uv0 = PixelLayout.uv0(i);
    float noise = sampleMap(noiseTex, float2(uv0.x * kDruidNoiseScaleU, uv0.y * 0.5)).x;
    return saturate(floor(ramp.y * 2.0 * (run.x == DissolveRun.Down ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
}

/// The druid's form: the shapeshift's at @p angle, 1 where the form override shows the
/// form, else 0.
[ForceInline] public float druidForm(Texture2D<float4> rampTex, Texture2D<float4> noiseTex, float angle, Interpolants i)
{
    float form = 0.0;
    if (mat(OverrideDruidForm) == DruidForm.Shapeshift)
        form = druidShapeshift(rampTex, noiseTex, angle, i);
    else if (mat(OverrideDruidForm) == DruidForm.Shown)
        form = 1.0;
    return form;
}

/// As druidForm, the angle the bounds' own, read under the shapeshift alone.
[ForceInline] public float druidForm(Texture2D<float4> rampTex, Texture2D<float4> noiseTex, Interpolants i)
{
    float form = 0.0;
    if (mat(OverrideDruidForm) == DruidForm.Shapeshift)
        form = druidShapeshift(rampTex, noiseTex, boundsAngle(ObjectLayout.objectPos(i)), i);
    else if (mat(OverrideDruidForm) == DruidForm.Shown)
        form = 1.0;
    return form;
}
} // namespace diablo4::actor
