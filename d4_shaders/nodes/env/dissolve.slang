// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' dissolve: its direction and its edge colour.

#include "prelude.slangh"

/// Where the dissolve's direction measures a pixel: its object position in the
/// appearance's bounds (TEXCOORD7), or the world sphere the vertex program places
/// (TEXCOORD8, centre and radius).
public struct DissolveUvs
{
    public float3 objectPos;
    public float4 sphere;

    public __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        sphere = i.texcoord8();
    }
}

namespace diablo4::env
{
/// The dissolve edge's colour: AlphaDissolveEdgeColor, or where DissolveEdgeColorMode
/// is 1 the gradient's at 1 - @p edge.
public float3 dissolveEdgeColor(float edge)
{
    float3 color = mat(AlphaDissolveEdgeColor).xyz;
    if (mat(DissolveEdgeColorMode) == EdgeColor.Gradient)
        color = sampleMapWith(gradientMap, gradientSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;
    return color;
}

/// The order a program sums a pixel's place in the dissolve's world sphere: its
/// camera @p translation, the sphere's radius and centre, and the view-space
/// position turned to the world (@p offset).
public interface IDissolveSphere
{
    static float3 place(float3 translation, float4 sphere, float3 offset);
}

/// (radius - centre) + translation + offset: the props' and the layered blends'.
public struct SphereFromCorner : IDissolveSphere
{
    public static float3 place(float3 translation, float4 sphere, float3 offset)
    {
        return (sphere.w - sphere.xyz) + translation + offset;
    }
}

/// translation + radius + offset - centre: the translucent props', blends' and cinematics'.
public struct SphereFromCentre : IDissolveSphere
{
    public static float3 place(float3 translation, float4 sphere, float3 offset)
    {
        return translation + sphere.w + offset - sphere.xyz;
    }
}

/// Where along EnvDir a pixel sits, 0..1: in the appearance's bounds
/// (DirectionalDissolveSpace 0) or in a world sphere (1), summed as @p P does.
public float dissolveDirectionWith<P : IDissolveSphere>(Interpolants i)
{
    DissolveUvs at = DissolveUvs(i);
    float3 p = float3(0.0, 0.0, 0.0);
    if (mat(DirectionalDissolveSpace) == DissolveSpace.Bounds)
    {
        p = boundsUvw(at.objectPos);
    }
    else if (mat(DirectionalDissolveSpace) == DissolveSpace.Sphere)
    {
        float4x4 m = scene::inverseView();
        float3 translation = float3(m[0].w, m[1].w, m[2].w);
        p = P.place(translation, at.sphere, mul((float3x3)m, i.viewPosition())) / (at.sphere.w * 2.0);
    }
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return saturate(abs(dot(p, dir)));
}

public float dissolveDirection(Interpolants i) { return dissolveDirectionWith<SphereFromCorner>(i); }

/// The dissolve's two sides: where the surface stands (`value`) and how far
/// the dissolve has run (`progress`); a pixel is kept while value < progress.
public struct Dissolve
{
    public float value, progress;
}

/// The dissolve of the map at @p mapUv and the direction summed as @p P does.
public Dissolve dissolveWith<P : IDissolveSphere>(Interpolants i, float2 mapUv)
{
    Dissolve d;
    d.value = lerp(1.0, sampleMap(dissolveMap, mapUv).x, mat(AlphaTextureDissolveContribution));
    if (matOn(EnvUseDirectionalDissolve))
    {
        float along = dissolveDirectionWith<P>(i);
        along = matOn(EnvFlipDirection) ? 1.0 - along : along;
        d.value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * d.value;
    }
    float run = saturate(appearance::age() * mat(Speed));
    if (mat(DissolveAnimationMethod) == DissolveDriver.Value)
        run = mat(AlphaDissolve);
    d.progress = matOn(EnvUseFadeIn) ? run : 1.0 - run;
    return d;
}

public Dissolve dissolve(Interpolants i, float2 mapUv) { return dissolveWith<SphereFromCorner>(i, mapUv); }

/// The angle around the bounds' z axis and the height down it, of the object position @p obj.
float2 boundsCylinder(float3 obj)
{
    float3 inBounds = boundsUvw(obj);
    return float2(angleTurns(toSigned(inBounds.y), toSigned(inBounds.x)), 1.0 - inBounds.z);
}

public Dissolve dissolveCentred(Interpolants i, float2 mapUv) { return dissolveWith<SphereFromCentre>(i, mapUv); }
} // namespace diablo4::env
