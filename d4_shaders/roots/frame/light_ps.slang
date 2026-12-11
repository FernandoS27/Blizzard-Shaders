// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The deferred local lights (`gbuffer_light_*`), one screen pass per light:
// each reads the G-buffer and depth, finds its light's direction, falloff and
// colour from its rows of CBLights, and adds specular and diffuse. Positions
// and directions are in view space.

implementing d4_shaders;

/// What every light starts from: the pixel, its view position and the direction to the eye.
struct D4LitPixel
{
    D4GBufferPixel px;
    float3 position;
    float3 V;
};

D4LitPixel d4LitPixel(D4Interpolants i)
{
    float2 uv = i.texcoord0().xy;
    D4LitPixel p;
    p.px = d4ReadGBuffer(uv);
    p.position = d4ViewPositionFromDepth(uv, pass39.SampleLevel(passSampler1, uv, 0.0).x);
    p.V = normalize(-p.position);
    return p;
}

/// Point light (CBLights 199..202): a sphere of a source and a soft radius.
[shader("fragment")]
public float4 light_point_ps_main(D4Interpolants i) : SV_Target
{
    D4LitPixel p = d4LitPixel(i);
    D4GBufferPixel px = p.px;

    float4 place = gLights[199];  // position, 1 / radius
    float4 color = gLights[200];  // rgb, the specular's scale
    float4 shape = gLights[201];  // falloff bias, -, source radius, soft radius
    // Two halves: the falloff exponent high, the profiled surface's specular low.
    uint halves = asuint(gLights[202].z);
    float sourceRadius = shape.z;
    float softRadius = shape.w;

    float3 L = place.xyz - p.position;
    float dist = length(L);
    float falloff = d4LightFalloff(d4RadiusWindow(dist, place.w), dist, shape.x, f16tof32(halves >> 16));
    float specularScale = (px.model == kD4ShadingProfiled ? f16tof32(halves & 0xFFFFu) : 1.0) * color.w;

    D4Roughness r = d4Roughness(px.roughness);
    D4LightDots d;
    [branch]
    if (sourceRadius > 0.001 || softRadius > 0.001)
    {
        float invDist = rsqrt(dot(L, L));
        float sinAlpha = saturate((1.0 - r.a) * invDist * sourceRadius);
        float sinAlphaSoft = saturate(softRadius * invDist);
        float3 R = reflect(-p.V, px.normal);
        d = d4LightDots(px.normal, p.V, d4SphereLightDirection(L, R, sourceRadius));
        if (sourceRadius > 0.0 && px.model != kD4ShadingAnisotropic)
            d.NoL = d4SphereHorizonNoL(d.NoL, saturate(sourceRadius * invDist));
        r = d4SphereRoughness(r, d.VoH, sinAlpha, sinAlphaSoft);
    }
    else
        d = d4LightDots(px.normal, p.V, normalize(L));

    D4LightResult o = d4ShadeLight(px, p.V, d, r, color.rgb * falloff, specularScale * px.specularColor);
    return float4(o.specular * specularScale + o.diffuse, 0.0);
}

/// A spot's cone: whole inside cos @p cosInner, falling linearly to 0 at cos @p cosOuter.
float d4SpotCone(float cosAngle, float cosOuter, float cosInner)
{
    float inside = cosAngle < cosInner ? 0.0 : 1.0;
    return (1.0 - inside) * max((cosAngle - cosOuter) / (cosInner - cosOuter), 0.0) + inside;
}

/// Spot light (CBLights 383..388): the point light's sphere inside a cone.
[shader("fragment")]
public float4 light_spot_ps_main(D4Interpolants i) : SV_Target
{
    D4LitPixel p = d4LitPixel(i);
    D4GBufferPixel px = p.px;

    float4 axis = gLights[384];  // axis, falloff bias
    float4 cone = gLights[385];  // 1 / radius, -, cos outer, cos inner
    float4 size = gLights[386];  // source radius, soft radius
    float sourceRadius = size.x;
    float softRadius = size.y;

    float3 toLight = gLights[383].xyz - p.position;
    float dist = length(toLight);
    float3 L = normalize(toLight);
    float exponent = f16tof32(asuint(gLights[387].w) & 0xFFFFu);
    float falloff = d4SpotCone(dot(L, -axis.xyz), cone.z, cone.w) *
                    d4LightFalloff(d4RadiusWindow(dist, cone.x), dist, axis.w, exponent);

    D4Roughness r = d4Roughness(px.roughness);
    D4LightDots d;
    [branch]
    if (sourceRadius > 0.001 || softRadius > 0.001)
    {
        // The spot measures its sphere from the unit direction: its 1 / distance is 1,
        // and the representative point moves by the source radius over pi.
        float invDist = rsqrt(dot(L, L));
        float sinAlpha = saturate((1.0 - r.a) * invDist * sourceRadius);
        float sinAlphaSoft = saturate(softRadius * invDist);
        float3 R = reflect(-p.V, px.normal);
        d = d4LightDots(px.normal, p.V, d4SphereLightDirection(L, R, sourceRadius * kD4BrdfInvPi));
        if (sourceRadius > 0.0 && px.model != kD4ShadingAnisotropic)
            d.NoL = d4SphereHorizonNoL(d.NoL, saturate(sourceRadius * invDist));
        r = d4SphereRoughness(r, d.VoH, sinAlpha, sinAlphaSoft);
    }
    else
        d = d4LightDots(px.normal, p.V, L);

    D4LightResult o = d4ShadeLight(px, p.V, d, r, gLights[388].rgb * falloff, px.specularColor);
    return float4(o.specular + o.diffuse, 0.0);
}

/// Capsule light (CBLights 698..701): a segment, lit from its point nearest the
/// pixel, inverse-square.
[shader("fragment")]
public float4 light_capsule_ps_main(D4Interpolants i) : SV_Target
{
    D4LitPixel p = d4LitPixel(i);
    D4GBufferPixel px = p.px;

    float4 center = gLights[698];  // centre, 1 / radius
    float4 axis = gLights[699];    // axis, half the segment's length
    float along = max(min(dot(p.position - center.xyz, axis.xyz), axis.w), -axis.w);
    float3 L = center.xyz - p.position + axis.xyz * along;
    float dist = length(L);
    float falloff = d4InverseSquareFalloff(d4RadiusWindow(dist, center.w), dist, gLights[701].x);

    D4LightDots d = d4LightDots(px.normal, p.V, normalize(L));
    D4LightResult o = d4ShadeLight(px, p.V, d, d4Roughness(px.roughness), gLights[700].rgb * falloff,
                                   px.specularColor);
    return float4(o.specular + o.diffuse, 0.0);
}

/// The character light (CBLights 743..746, `monster_cyl`): directional, kept to a
/// cylinder. CBOther 6..8 carry the pixel into the cylinder's frame (their w and
/// 743 place it); its radius fades out smoothly from 746.x to .y and its height
/// linearly from 746.z to .w. A profiled surface's specular is scaled by the colour's w.
[shader("fragment")]
public float4 light_character_ps_main(D4Interpolants i) : SV_Target
{
    D4LitPixel p = d4LitPixel(i);
    D4GBufferPixel px = p.px;

    float4 color = gLights[745];
    D4LightDots d = d4LightDots(px.normal, p.V, -gLights[744].xyz);
    D4LightResult o = d4ShadeLight(px, p.V, d, d4Roughness(px.roughness), color.rgb, px.specularColor);
    float specularScale = px.model == kD4ShadingProfiled ? color.w : 1.0;

    float3x3 frame = float3x3(gOther[6].xyz, gOther[7].xyz, gOther[8].xyz);
    float3 offset = float3(gOther[6].w, gOther[7].w, gOther[8].w);
    float3 local = -offset - mul(frame, p.position) + gLights[743].xyz;
    float4 bounds = gLights[746];
    float t = saturate(1.0 - saturate((length(local.xy) - bounds.x) / (bounds.y - bounds.x)));
    float cylinder = t * t * (3.0 - t * 2.0) * (1.0 - saturate((abs(local.z) - bounds.z) / (bounds.w - bounds.z)));
    return float4(cylinder * (o.diffuse + o.specular * specularScale), 0.0);
}
