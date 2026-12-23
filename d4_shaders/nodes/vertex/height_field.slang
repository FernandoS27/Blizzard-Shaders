// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The surface of a height field (the engine's `vs_graph_terrain`): a flat grid of one stream, its
// position in cells, raised by the height map (texture 140) and stitched to its neighbours' where
// they are drawn coarser. The draw's constants are types/cbuffers.slang's heightfield.

#include "prelude.slangh"

namespace diablo4::heightfield
{
/// A field's maps have four texels past each of its edges, so a cell's texel centre is this far
/// in from the map's.
public static const float kMapBorders = 8.0;
public static const float kMapStart = 4.5;
/// A height is 16 bits, its high byte in the map's red and its low byte in green, about zero.
static const float kHighByte = 65280.0;  // formula: 255 * 256
static const float kLowByte = 255.0;
static const float kHeightZero = 32768.0;
/// The map's alpha holds the field's opacity in its high four bits.
static const float kAlphaByte = 255.0;
static const uint kOpacityShift = 4u;
/// What the grid's compares and roundings are nudged by, in cells.
static const float kGridNudge = 0.01;
/// A normal closer than this to the field's up is up.
static const float kFlatCosine = 0.99;
/// The world's UV repeats every this many of the draw's detail sizes.
static const float kWorldTile = 8.0;

/// The step of the grid drawn at @p level, in cells.
float levelStep(uint level) { return 1.0 / float(1u << level); }

/// @p at put on a multiple of @p stride: a low edge's vertices cut down to it, a high one's up,
/// once moved half a stride and the nudge the other way (the game takes the half in cells).
float snapLow(float at, float stride) { return trunc((stride * 0.5 + kGridNudge) + at / stride) * stride; }
float snapHigh(float at, float stride) { return ceil((-kGridNudge - stride * 0.5) + at / stride) * stride; }

/// The grid's vertex @p at, in cells, put on the coarser grid of the neighbour whose edge it is
/// on, so no gap opens between the two.
public float2 stitched(float2 at)
{
    uint own = heightfield::level();
    if (own == 0u)
        return at;
    float stride = levelStep(own);
    uint4 others = heightfield::neighbourLevels();
    if (own > others.x && at.y < stride - kGridNudge)
        at = float2(snapLow(at.x, levelStep(others.x)), snapLow(at.y, stride));
    if (own > others.y && at.y > (kGridNudge - stride) + heightfield::cells().y)
        at = float2(snapHigh(at.x, levelStep(others.y)), snapHigh(at.y, stride));
    if (own > others.z && at.x < stride - kGridNudge)
        at = float2(snapLow(at.x, stride), snapLow(at.y, levelStep(others.z)));
    if (own > others.w && at.x > (kGridNudge - stride) + heightfield::cells().x)
        at = float2(snapHigh(at.x, stride), snapHigh(at.y, levelStep(others.w)));
    return at;
}

/// The field's own map @p uv in the atlas it shares with others along u, its tile's offset and
/// size @p tile.
public float2 inAtlas(float2 tile, float2 uv) { return float2(tile.y * uv.x + tile.x, uv.y); }

[ForceInline]
float4 heightTexel(float2 uv) { return heightFieldMap.SampleLevel(d4Sampler0, inAtlas(heightfield::heightTile(), uv), 0.0); }

/// The height at @p uv in the field's scale, its offset not added.
float scaledHeight(float2 uv)
{
    float4 texel = heightTexel(uv);
    return heightfield::cellSize().z * ((texel.y * kLowByte - kHeightZero) + texel.x * kHighByte);
}

/// The field's opacity at @p uv, 0..15.
float opacityNibble(float2 uv) { return float(uint(heightTexel(uv).w * kAlphaByte) >> kOpacityShift); }

/// How much higher @p high is than @p low; the game's offsets cancel after they round.
float rise(float low, float high)
{
    float offset = heightfield::origin().z;
    return ((-offset - low) + offset) + high;
}

/// A vertex of the field.
public struct Point
{
    /// Where it stands on the grid, in cells, and in the object.
    public float2 at;
    public float3 position;
    /// Its normal, and its tangent along the field's v, from the heights a cell away.
    public float3 normal;
    public float3 tangent;
    /// One less the map's opacity [inferred: how much of the field is cut away].
    public float cut;

    public __init(float2 grid)
    {
        at = stitched(grid);
        float2 texel = 1.0 / (heightfield::cells() + kMapBorders);
        float2 uv = texel * (at + kMapStart);
        float3 cell = heightfield::cellSize();
        float3 corner = heightfield::origin();
        position = float3((corner.xy + at) * cell.xy, scaledHeight(uv) + corner.z);

        // Two cells apart along either axis, by the width of one.
        float run = cell.x * 2.0;
        float3 alongU = normalize(float3(run, 0.0, rise(scaledHeight(float2(uv.x - texel.x, uv.y)),
                                                        scaledHeight(float2(uv.x + texel.x, uv.y)))));
        tangent = normalize(float3(0.0, run, rise(scaledHeight(float2(uv.x, uv.y - texel.y)),
                                                  scaledHeight(float2(uv.x, uv.y + texel.y)))));
        float3 up = normalize(float3(-(alongU.z * tangent.y), -(alongU.x * tangent.z), tangent.y * alongU.x));
        normal = up.z > kFlatCosine ? float3(0.0, 0.0, 1.0) : up;

        // The opacity's four texels about the vertex, blended by hand: its bits do not filter.
        float2 between = frac(at);
        float2 low = (trunc(at) + kMapStart) * texel;
        float2 high = low + texel;
        float corner00 = opacityNibble(low), corner01 = opacityNibble(float2(low.x, high.y));
        float corner10 = opacityNibble(float2(high.x, low.y)), corner11 = opacityNibble(high);
        float bottom = (corner10 - corner00) * between.x + corner00;
        float top = (corner11 - corner01) * between.x + corner01;
        cut = (1.0 - bottom * gbuffer::kNibbleStep) - ((top - bottom) * gbuffer::kNibbleStep) * between.y;
    }

    /// Its UV in the field's own maps, which have detailCells() texels to a cell.
    public float2 fieldUv()
    {
        float detail = heightfield::detailCells();
        return (at * detail + kMapStart) * (1.0 / (heightfield::cells() * detail + kMapBorders));
    }

    /// Its UV over the world, turned: the world's y along u.
    public float2 worldUv()
    {
        float3x4 world = draw::world();
        return float2(world[1].w + position.y, world[0].w + position.x) / (heightfield::worldTileSize() * kWorldTile);
    }
};
} // namespace diablo4::heightfield
