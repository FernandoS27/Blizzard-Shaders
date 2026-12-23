// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The later passes of the cinematics' vertex-animated fire, blood and cloth (fork C): the blur
// they smear the scene by (layer 23), and the push of the blood that refracts it (layer 4). None
// compares a vertex's place with last frame's: the motion is a texture's, or the intensity alone.
// Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

namespace diablo4::vat
{
/// The refracting blood's push is gone 10 metres from the eye, by the view's z, which is negative
/// ahead of it.
static const float kRefractFadeRate = -0.1;

/// The texel of a vertex whose uv1 is @p uv1 in the frame before the playhead's at @p age: the
/// first of the two frames() gives a vertex program.
[ForceInline]
float2 heldFrameUv(float2 uv1, float age)
{
    Layout layout = layout();
    float held = max(floor(playhead(layout, age)) - 1.0, 0.0);
    return float2(layout.width * uv1.x,
                  (mat(VertAnimVATFrameSkip) * uv1.y +
                   ((1.0 / layout.frames) * layout.frames) * fmod(held / layout.frames, 1.0)) * layout.height);
}
} // namespace diablo4::vat

/// Where the vertex-animated passes leave what their pixels read.
struct VatMotionLayout
{
    /// The fire's motion, and the refracting blood's normal in the world.
    [ForceInline] static float3 carried(Interpolants i) { return i.texcoord8().xyz; }
    /// The cloth's place in its simulation.
    [ForceInline] static float2 simulationUv(Interpolants i) { return i.texcoord7().xy; }
};

/// Where a simulated surface's motion comes from.
public interface IVatMotion
{
    static float3 motion(Interpolants i);
}

/// `IGC_POP_VAT_fire*`: the vertex's own, which its program read beside its place.
public struct VatMotionCarried : IVatMotion
{
    public static float3 motion(Interpolants i) { return VatMotionLayout.carried(i); }
};

/// `IGC_actor_blood_mbVAT*`: the blood's motion map, at the UV the vertex left on TEXCOORD kUv.
public struct VatMotionMapped<let kUv : int> : IVatMotion
{
    public static float3 motion(Interpolants i) { return sampleMap(vfx::bloodMotionMap, i.texcoord(kUv).xy).xyz; }
};

/// Neyrelle's sleeve: the simulation's motion at the cloth's frame, looked up per pixel.
public struct VatMotionHeldFrame : IVatMotion
{
    public static float3 motion(Interpolants i)
    {
        float2 uv = vat::heldFrameUv(VatMotionLayout.simulationUv(i), appearance::age());
        return sampleMap(vertex::vatMotionMap, uv).xyz;
    }
};

/// The scene smeared by M's motion, Motion Blur Intensity long, wherever the surface is.
public struct VatMotionBlur<M : IVatMotion> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i) { return float4(mat(MotionBlurIntensity) * M.motion(i), 1.0); }
};

/// The blood that has no motion baked (`IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3`, the paint):
/// the scene smeared down the screen by Motion Blur Intensity.
public struct VatMotionBlurDown : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i) { return float4(0.0, mat(MotionBlurIntensity), 0.0, 1.0); }
};

/// `IGC_*_actor_gBuffer_vertexAnim_VAT_refract`: the surface's normal in the world as the push,
/// under Distortion Multiplier, less by the square of the distance.
public struct VatRefractPush : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float far = saturate(i.viewPosition().z * vat::kRefractFadeRate);
        return float4(VatMotionLayout.carried(i), mat(DistortionMultiplier) * (1.0 - far * far));
    }
};
