// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The motion blur of the unique effect actors (pass 1 on layer 23; the later blur passes, fork A):
// the death screens', the ancients' and the environment's soft card. Their colour is pass 0's
// (graphs/vfx/). Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// Where these blurs' vertex programs leave their one UV set.
struct UniqueBlurLayout
{
    [ForceInline] static float2 uv(Interpolants i) { return i.texcoord7().xy; }
};

/// `deathScreen_blur` (and `vfx_actor_unique_deathScreen_combined`, its cut map in the edge map's
/// place): the scene smeared along the screen's V, by Motion Blur Velocity Scale, where the edge
/// map is dark: its complement by Motion Blur Intensity to the power Blur Distance, which is both
/// the smear's length and its coverage.
public struct DeathScreenBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float edge = sampleMap(vfx::screenEdgeMap, UniqueBlurLayout.uv(i)).x;
        float amount = saturate(powExp2((1.0 - edge) * mat(MotionBlurIntensity), mat(BlurDistance)));
        float2 along = (i.tangentFrame()[1].xy * mat(MotionBlurVelocityScale)) * amount;
        return float4(-along.x, along.y, 0.0, amount);
    }
};

/// `vfx_actor_unique_ancient_gsoft`: the scene pushed out along the ancient's mapped normal, the
/// harder the more it turns from the eye, by the draw's fade and Motion Blur Intensity. Its y runs
/// up as the view's does, where the other blurs turn it down the screen.
public struct AncientBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 bent = tangentToView(unpackNormal(sampleMap(normal, UniqueBlurLayout.uv(i)).xy), i);
        float turned = 1.0 - dot(normalize(normalize(-i.viewPosition())), normalize(bent));
        return float4(((bent * i.fade()) * (turned * turned)) * mat(MotionBlurIntensity), 1.0);
    }
};

/// `environmentVFX_actor_transparent_lit_fakeDoF_noShadows_noDoF_translucent_mmos`: the scene
/// smeared along the card's V, over its shape by the vertex's alpha, out where it meets the scene.
public struct SoftCardBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float shape = sampleMap(vfx::blurShapeMap, UniqueBlurLayout.uv(i)).x;
        return float4(vfx::smearAlong(i.tangentFrame()[1]), 0.0, (shape * i.color0().w) * vfx::softEdge(i));
    }
};
