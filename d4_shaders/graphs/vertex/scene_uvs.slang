// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment graphs' vertex halves: which UV set each texture is read
// with and through which of the material's UV transforms (d4UvTransform: k is
// the texture's UV slot), packed two to an interpolant. A lane the graph does
// not use is written 0.

implementing d4_shaders;

/// uv0 alone: Remesh, the bidirectional and vtex blends.
public struct Uv0Only : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
    }
};

/// Both UV sets as they are: the mask blends.
public struct UvSetsRaw : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};

/// The standard surface (`scene_def_gbuff_basic`).
public struct BasicUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord8(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
    }
};

/// The standard surface with a fourth map on uv0 (`scene_def_gbuff_blenddir`).
public struct BlendDirUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord8(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord9(float4(d4UvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The two-layer directional blend.
public struct Layered2Uvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord9(float4(d4UvTransform(1, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord10(float4(d4UvTransform(3, uv0), d4UvTransform(2, uv1)));
    }
};

/// The two-layer blend whose second layer is read through the vertex texture (`_vtex`).
public struct Layered2VtexUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord9(float4(d4UvTransform(1, uv1), 0.0, 0.0));
    }
};

/// The two-layer blend with the albedo alone on its second layer (`_albedoOnly`).
public struct Layered2AlbedoOnlyUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord9(float4(d4UvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// The two-layer blend with its first transform on both sets (`_softBlendControl`,
/// `_worldPositionLine`, `_HSVcontrol`, `_emissive`).
public struct Layered2SoftBlendUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(0, uv1)));
        o.setTexcoord9(float4(d4UvTransform(1, uv0), d4UvTransform(2, uv0)));
        o.setTexcoord10(float4(d4UvTransform(1, uv1), 0.0, 0.0));
    }
};

/// The two-layer blend with physical translucency: a fifth map on uv0.
public struct Layered2TranslucencyUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord9(float4(d4UvTransform(2, uv0), d4UvTransform(2, uv1)));
        o.setTexcoord10(float4(d4UvTransform(3, uv0), d4UvTransform(4, uv0)));
        o.setTexcoord11(float4(d4UvTransform(3, uv1), 0.0, 0.0));
    }
};

/// The directional blend whose emissive the vertex colour scales
/// (`_emissive_mult`): the colour to linear, the object-space position and
/// both raw UV sets, and two maps on uv0.
public struct LayeredEmissiveMultUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float4 c = v.color0();
        o.setColor0(float4(d4GammaDecode(c.xyz), c.w));
        o.setTexcoord7(v.position());
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord8(float4(uv0, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord10(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
    }
};

/// The instance's scale along its world matrix's axis @p axis points along most.
float d4DominantScale(float3 axis, float3 scale)
{
    axis = abs(axis);
    if (axis.x > axis.y && axis.x > axis.z)
        return scale.x;
    return axis.y > axis.z ? scale.y : scale.z;
}

/// The standard surface with uv0 stretched by the instance's scale (`_uvscale`):
/// u by the scale along the tangent, v along the bitangent, so a scaled piece
/// keeps its texel density.
public struct BasicUvScaleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3 scale = float3(sqrt(w0.x * w0.x + w1.x * w1.x + w2.x * w2.x),
                              sqrt(w0.y * w0.y + w1.y * w1.y + w2.y * w2.y),
                              sqrt(w0.z * w0.z + w1.z * w1.z + w2.z * w2.z));
        float3 t = v.tangent().xyz;
        float2 uv0 = v.texcoord0().xy * float2(d4DominantScale(t, scale),
                                               d4DominantScale(cross(v.normal().xyz, t), scale));
        float2 uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord8(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
    }
};

/// The two-layer blend tiled by the appearance's box (`_tilingScaleBB`): the
/// box's centre in world space and its radius at the instance's largest scale.
public struct Layered2TilingScaleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(d4BoxInWorld(v.texcoord5(), v.texcoord6(), v.texcoord7()));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord9(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord10(float4(d4UvTransform(3, uv0), d4UvTransform(2, uv1)));
    }
};
