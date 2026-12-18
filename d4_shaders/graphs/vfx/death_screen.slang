// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `deathScreen` and `deathScreen_blur` (V5 round 3, fork H): the screen the dead see, a model
// laid over the view. Two noises are read about their pairs' centres in polar UVs (radius along
// U, angle along V), a ripple mask the same way; both distortions move the noises and the
// dissolve, which eats them, and the edge map dims them. The colour runs along the gradient,
// toward Color where the alpha thins, then takes the uber's recolour, the hostile tint and the
// water; unfogged. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// The death screen's UV pairs, packed from TEXCOORD8 (vfxPair): the two distortions', the
/// edge's, the first layer's, the ripple's, the second layer's and the dissolve's.
public struct VfxDeathScreenUvs
{
    [ForceInline] public static float2 distortion1(Interpolants i) { return vfxPair(i, 0); }
    [ForceInline] public static float2 distortion2(Interpolants i) { return vfxPair(i, 1); }
    [ForceInline] public static float2 edge(Interpolants i) { return vfxPair(i, 2); }
    [ForceInline] public static float2 layer1(Interpolants i) { return vfxPair(i, 3); }
    [ForceInline] public static float2 ripple(Interpolants i) { return vfxPair(i, 4); }
    [ForceInline] public static float2 layer2(Interpolants i) { return vfxPair(i, 5); }
    [ForceInline] public static float2 dissolve(Interpolants i) { return vfxPair(i, 6); }
};

/// @p uv, each lane clamped to 0..1 where its switch (@p clampU, @p clampV) is on.
float2 vfxDeathScreenClamped(float2 uv, bool clampU, bool clampV)
{
    return float2(clampU ? saturate(uv.x) : uv.x, clampV ? saturate(uv.y) : uv.y);
}

/// The distortion's offset: the first map (`105`) at its pair as clamped, the second (`106`)
/// likewise, by their U and V strengths, and the first once more at its pair unclamped (the game
/// counts it twice), by the actor's strength.
float2 vfxDeathScreenOffset(Interpolants i)
{
    float2 uv1 = VfxDeathScreenUvs.distortion1(i);
    float2 uv2 = vfxDeathScreenClamped(VfxDeathScreenUvs.distortion2(i), matOn(UVdistortion2UClamped), matOn(UVdistortion2VClamped));
    float2 clamped1 = vfxDeathScreenClamped(uv1, matOn(UVdistortion1UClamped), matOn(UVdistortion1VClamped));
    float2 second = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, uv2).xy);
    float2 first = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, clamped1).xy);
    float2 again = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv1).xy);
    float u = mat(UVDistortion1UStrength) * again.x + (mat(UVDistortion1UStrength) * first.x + mat(UVDistortion2UStrength) * second.x);
    float v = mat(UVDistortion1VStrength) * again.y + (mat(UVDistortion1VStrength) * first.y + mat(UVDistortion2VStrength) * second.y);
    return actor::vfxValues().y * float2(u, v);
}

/// A layer's polar UV about its pair's centre: the radius by @p scale, the angle in half turns
/// by half of it about 0.5.
float2 vfxDeathScreenLayer(float2 uv, float scale)
{
    float2 c = toSigned(uv);
    return float2(sqrt(c.x * c.x + c.y * c.y) * scale, (scale * 0.5) * (atan2(c.y, c.x) * kInvPi) + 0.5);
}

/// Polar UV @p polar scrolled by @p speed per second and tiled by @p tile, then offset by
/// where it started.
float2 vfxDeathScreenScrolled(float2 polar, float2 speed, float2 tile)
{
    float time = scene::time();
    return float2((speed.x * time + polar.x) * tile.x + polar.x, (polar.y + time * speed.y) * tile.y + polar.y);
}

/// The death screen's alpha before its brightness (x), its gradient's U (y), and how far its
/// colour goes toward Color (z): noise 1 (`12`) by noise 2 (`14`), doubled, by Alpha 1 and 2
/// Intensity, eaten by the dissolve (`94`), the ripple mask (`108`, by Mask 1 Strength) added;
/// the edge (`19`) keeps it where dark.
float3 vfxDeathScreenShape(Interpolants i, float2 offset)
{
    float2 layer1 = vfxDeathScreenScrolled(vfxDeathScreenLayer(VfxDeathScreenUvs.layer1(i), mat(DeathScreenLayer1Scale)),
                                           float2(mat(PolarUVsNoiseUScrollSpeed), mat(PolarUVSNoiseVScrollSpeed)),
                                           float2(mat(Layer1UScale), mat(Layer1VScale)));
    float2 layer2 = vfxDeathScreenScrolled(vfxDeathScreenLayer(VfxDeathScreenUvs.layer2(i), mat(DeathScreenLayer2Scale)),
                                           float2(mat(PolarUVSNoise2UScrollSpeed), mat(PolarUVSNoise2VScrollSpeed)),
                                           float2(mat(Layer2UScale), mat(Layer2VScale)));
    float2 c = toSigned(VfxDeathScreenUvs.ripple(i));
    float2 ripple = vfxDeathScreenScrolled(float2(sqrt(c.x * c.x + c.y * c.y), angleTurns(c.y, c.x)),
                                           float2(mat(PolarUVSDeathScreenRippleUScrollSpeed), mat(PolarUVSDeathScreenRippleVScrollSpeed)),
                                           float2(mat(Mask1UScale), mat(Mask1VScale)));
    float2 dissolveUv = offset * mat(UVDistortionDissolveStrength) + VfxDeathScreenUvs.dissolve(i);
    float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float noise2 = sampleMapWith(vfx::alpha2Map, vfxNoiseSampler, offset * mat(UVDistortionShapeStrength) + layer2).x;
    float noise1 = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, offset * mat(UVDistortionShapeStrength) + layer1).x;
    float eaten = saturate(powExp2(dissolve * mat(AlphaDissolve), mat(AlphaDissolvePowerMax)));
    float noise = (((mat(DeathScreenAlpha2Intensity) * 2.0) * noise2) * mat(DeathScreenAlpha1Intensity)) * noise1;
    float edge = sampleMapWith(vfx::screenEdgeMap, rampSampler, VfxDeathScreenUvs.edge(i)).x;
    float mask = sampleMapWith(vfx::rippleMaskMap, vfxShapeSampler, ripple).x * mat(Mask1Strength);
    float gradientU = saturate(saturate(noise) * (1.0 - eaten) + mask);
    float alpha = saturate((gradientU + mask) * saturate(mat(AlphaBrightness) * (1.0 - edge)));
    float toColor = saturate(powExp2(mat(DeathScreenSecondaryColorLERP) * (1.0 - alpha), mat(DeathScreenSecondaryColorPowerLERP)));
    return float3(alpha, gradientU, toColor);
}

/// `deathScreen`: its gradient (`89`) toward Color, by the vertex's colour where Use Vertex
/// Color, Color Global Tint, recoloured; its alpha by Alpha Brightness Global, against the
/// scene's depth. The gradient, the edge and the damage ramp share one sampler (s0).
public struct VfxDeathScreen : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 shape = vfxDeathScreenShape(i, vfxDeathScreenOffset(i));
        float3 gradient = sampleMapWith(vfx::gradientMap, rampSampler, float2(shape.y, mat(ColorGradientV))).xyz;
        float3 color = (mat(Color).xyz - gradient) * shape.z + gradient;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float shaped = mat(AlphaBrightnessGlobal) * shape.x;
        float exposure = viewExposure();
        return float4(vfxBlendColor(recolored, shaped, gradient.x, exposure), vfxBlendAlpha(i, shaped, gap, exposure));
    }
};
