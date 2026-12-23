// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effect decals sunk into the ground (V7), `vfx_decal_parallax_*`: cracks and lava whose maps
// all read where the view meets the colour map's height, Env Pom Height deep. A shape, a dissolve
// and a swipe cut them. Each shader is one choice of the parts below; root: roots/vfx/decal_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_parallax_portal";
__include "graphs/vfx/decal";

namespace diablo4::decalparallax
{
/// The way from the scene's pixel to the eye, in the box's tangent space.
float3 eyeward(DecalPixel p, Interpolants i)
{
    float3 outward = VfxDecalLayout.outward(i);
    float4 tangent = VfxDecalLayout.tangent(i);
    return mul(float3x3(tangent.xyz, cross(outward, tangent.xyz) * tangent.w, outward), -p.viewPosition);
}

/// @p from pushed once along the view, by how far the colour map lies below its top (w = 1).
/// U's product takes that depth last, or with DepthFirst as V's does: they round apart.
float2 sunkOnce<let DepthFirst : bool>(DecalPixel p, Interpolants i, float2 from)
{
    float depth = 1.0 - sampleMap(albedo, p.uv(D4_VFX_PAIR_color)).w;
    float3 eye = eyeward(p, i);
    float toward = rsqrt(dot(eye, eye));
    float sunk = depth * mat(EnvPomHeight);
    float across = DepthFirst ? sunk * eye.x : (eye.x * mat(EnvPomHeight)) * depth;
    return float2(from.x - across * toward, (sunk * eye.y) * toward + from.y);
}

/// @p from pushed as far as the height map (the colour's w) lets the view in: marched in
/// @p count steps along @p offset, the full depth's shift, then met between the last two.
/// parallaxPortal::occluded for the decals' colour map.
float2 occluded(float2 from, float2 offset, int count)
{
    float2 dx = ddxCoarse(from), dy = ddyCoarse(from);
    float flip = invertBy(mat(EnvInvertHeights), mat(EnvInvertParallax));
    float stepHeight = 1.0 / float(count);
    float2 step = stepHeight * offset;
    float2 uv = from;
    float layer = 1.0, previous = 1.0, sampled = 1.0;
    for (int k = 0; k < count; k++)
    {
        uv -= step;
        sampled = invertBy(albedo.SampleGrad(pomSampler, uv, dx, dy).w, flip);
        layer -= stepHeight;
        if (sampled > layer)
            break;
        previous = sampled;
    }
    float above = layer + stepHeight;
    float after = layer - sampled, before = above - previous;
    float hit = (before * layer - after * above) / ((before + parallaxPortal::kHitEpsilon) - after);
    return from - (1.0 - hit) * offset;
}

/// @p color under the decal's colour and the effects' recolours.
float3 recolored(float3 color) { return vfxHostileTint(vfx::damageRemap(vfx::grade(color * decal::color()))); }

/// The decal's shape.
float shape(float2 at) { return sampleMapWith(vfx::shapeMap, vfxShapeSampler, at).x; }

/// Schlick's gain, held at 0.4: @p x steeper about its middle.
static const float kGainLowStart = 1.5;
static const float kGainHighStart = 0.33333325;
static const float kGainHighScale = 0.66666675;
float gain(float x)
{
    float twice = x * 2.0;
    if (x >= 0.5)
        return ((twice - 1.0) / (x * kGainHighScale + kGainHighStart)) * 0.5 + 0.5;
    return (twice / (kGainLowStart - x)) * 0.5;
}
} // namespace diablo4::decalparallax

/// Where a sunk decal's maps read.
public interface IVfxDecalSink
{
    static float2 at(DecalPixel p, Interpolants i);
}

/// One push from the pixel's place across the decal, whatever set the height reads on.
public struct VfxDecalSinkAcross : IVfxDecalSink
{
    public static float2 at(DecalPixel p, Interpolants i) { return decalparallax::sunkOnce<false>(p, i, p.across); }
};

/// ... from the colour map's own UV.
public struct VfxDecalSinkMapped<let DepthFirst : bool> : IVfxDecalSink
{
    public static float2 at(DecalPixel p, Interpolants i)
    {
        return decalparallax::sunkOnce<DepthFirst>(p, i, p.uv(D4_VFX_PAIR_color));
    }
};

/// The parallax occlusion march, its steps by how the box faces the view.
public struct VfxDecalSinkMarched : IVfxDecalSink
{
    public static float2 at(DecalPixel p, Interpolants i)
    {
        float3 eye = decalparallax::eyeward(p, i);
        float3 ray = float3(eye.x, -eye.y, eye.z);
        float invLen = rsqrt(dot(ray, ray));
        float rayZ = invLen * ray.z;
        float slope = (sqrt(1.0 - rayZ * rayZ) * (1.0 - mat(EnvInvertParallax) * 2.0)) / rayZ;
        float2 offset = float2(((ray.x * mat(EnvPomHeight)) * invLen) * slope, ((mat(EnvPomHeight) * ray.y) * invLen) * slope);
        return decalparallax::occluded(p.across, offset, parallaxPortal::steps(abs(VfxDecalLayout.outward(i).z)));
    }
};

/// What a dissolve map's @p value leaves of the decal.
public interface IVfxDecalSunkDissolve
{
    static float left(float value);
}

/// As the uber's cut.
public struct VfxDecalSunkDissolveCut : IVfxDecalSunkDissolve
{
    public static float left(float value) { return decalcut::dissolved(decal::dissolveAmount(), value); }
};

/// ... the map's power not held to 1 before the amount.
public struct VfxDecalSunkDissolveOpen : IVfxDecalSunkDissolve
{
    public static float left(float value)
    {
        return saturate(toSigned(decal::dissolveAmount()) + powExp2(value, mat(AlphaDissolvePowerMax)));
    }
};

/// The map's power falls to 0 as the decal comes whole.
public struct VfxDecalSunkDissolveEased : IVfxDecalSunkDissolve
{
    public static float left(float value)
    {
        float power = mat(AlphaDissolvePowerMax) - mat(AlphaDissolvePowerMax) * decal::dissolveAmount();
        return min(max(powExp2(value, power) * 2.0, 0.0), 1.0);
    }
};

/// A sunk decal's colour, whole, its glow before the alpha masks it, and its shape.
public struct VfxDecalSunkPaint
{
    public float3 color;
    public float glow;
    public float shape;
};

public interface IVfxDecalSunkPaint
{
    static VfxDecalSunkPaint paint(DecalPixel p, float2 at);
}

/// Black, glowing by the emissive mask: the `_normalOnly` shader.
public struct VfxDecalSunkBlack : IVfxDecalSunkPaint
{
    public static VfxDecalSunkPaint paint(DecalPixel p, float2 at)
    {
        VfxDecalSunkPaint o;
        o.color = float3(0.0, 0.0, 0.0);
        o.glow = sampleMap(emissiveMaskMap, at).x * decal::glow();
        o.shape = decalparallax::shape(at);
        return o;
    }
};

/// Color Glow Color alone, glowing evenly: `_colorOnly`.
public struct VfxDecalSunkEven : IVfxDecalSunkPaint
{
    public static VfxDecalSunkPaint paint(DecalPixel p, float2 at)
    {
        VfxDecalSunkPaint o;
        o.color = decalparallax::recolored(mat(ColorGlowColor).xyz);
        o.glow = decal::glow();
        o.shape = decalparallax::shape(at);
        return o;
    }
};

/// The colour map, toward Emissive Color and glowing by the emissive mask: `_colorNormal`.
public struct VfxDecalSunkMasked : IVfxDecalSunkPaint
{
    public static VfxDecalSunkPaint paint(DecalPixel p, float2 at)
    {
        VfxDecalSunkPaint o;
        float mask = sampleMap(emissiveMaskMap, at).x;
        float3 base = sampleMap(albedo, at).xyz;
        float3 color = (mat(EmissiveColor).xyz - base) * (mask * mat(EmissiveColorLerp)) + base;
        o.color = decalparallax::recolored(color);
        o.glow = mask * decal::glow();
        o.shape = decalparallax::shape(at);
        return o;
    }
};

/// ... by a noise that drifts over itself at Flow Speed, within the mask and in the colours of a
/// second map (`89`), both lying on top: `_colorNormal_emissiveNoise`.
public struct VfxDecalSunkFlowing : IVfxDecalSunkPaint
{
    /// The two reads' drift; the second runs over the map twice as often.
    static const float kDriftBack = -0.15;
    static const float kDriftOn = 0.1;

    public static VfxDecalSunkPaint paint(DecalPixel p, float2 at)
    {
        VfxDecalSunkPaint o;
        float wide = sampleMap(vfx::noiseMap1, at + scene::time() * (mat(FlowSpeed) * kDriftBack)).x;
        float fine = sampleMap(vfx::noiseMap1, at * 2.0 + scene::time() * (mat(FlowSpeed) * kDriftOn)).x;
        float mask = sampleMap(emissiveMaskMap, p.uv(D4_VFX_PAIR_emissive)).x;
        float flow = decalparallax::gain((fine * wide) * mat(Emissive));
        o.glow = ((flow * decal::glow()) * mask) * mat(EmissiveColorLerp);
        float3 tint = sampleMapWith(vfx::gradientMap, passSampler1, p.uv(D4_VFX_PAIR_gradient)).xyz;
        float3 hot = mat(EmissiveColor).xyz * tint;
        float3 base = sampleMap(albedo, at).xyz;
        o.color = decalparallax::recolored((hot - base) * o.glow + base);
        o.shape = decalparallax::shape(at);
        return o;
    }
};

/// The colour map, toward the emissive gradient by a heat map (`12`) and glowing by it; its shape
/// is the mask map: `_normalAO_emissiveColor`.
public struct VfxDecalSunkHeated : IVfxDecalSunkPaint
{
    /// Emissive Gradient Color: Bottom to Mid up to its Mid Point, then Mid to Top.
    static float3 gradient(float heat)
    {
        float middle = mat(EmissiveGradientColorMidPoint);
        float3 mid = mat(EmissiveGradientColorMid).xyz;
        float3 bottom = mat(EmissiveGradientColorBottom).xyz;
        float3 low = (mid - bottom) * (heat / middle) + bottom;
        float3 high = (mat(EmissiveGradientColorTop).xyz - mid) * ((heat - middle) / (1.0 - middle)) + mid;
        return heat >= middle ? high : low;
    }

    public static VfxDecalSunkPaint paint(DecalPixel p, float2 at)
    {
        VfxDecalSunkPaint o;
        float heat = decalparallax::shape(at);
        o.glow = heat * decal::glow();
        float3 base = sampleMap(albedo, at).xyz;
        o.color = decalparallax::recolored((gradient(heat) * mat(ColorGlowColor).xyz - base) * saturate(o.glow) + base);
        o.shape = sampleMapWith(vfx::decalMaskMap, vfxShapeSampler, at).x;
        return o;
    }
};

/// A sunk decal: @p Turned by its normal map, @p Ao under its occlusion map; else flat and open.
/// It is rough and no metal, whatever its material says.
public struct VfxDecalSunk<S : IVfxDecalSink, D : IVfxDecalSunkDissolve, P : IVfxDecalSunkPaint, let Turned : bool, let Ao : bool>
    : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float2 at = S.at(p, i);
        VfxDecalSunkPaint paint = P.paint(p, at);
        float dissolve = D.left(sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, at).x);
        float swipe = decalcut::swiped(decal::strength(), sampleMap(vfx::alpha2Map, at).x);
        float cut = saturate(((paint.shape * dissolve) * swipe) * mat(AlphaBrightnessGlobal));

        DecalSurface s;
        s.alpha = vfxDecalGrounded(p, cut);
        s.albedo = paint.color;
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = Ao ? sampleMap(ao, at).x : 1.0;
        s.normal = Turned ? decal::viewNormal(i, vfx::normalIntensity(unpackNormal(sampleMap(normal, at).xy))) : decal::boxNormal(i);
        s.emission = mat(RemotePlayerAlphaFadeValue) * (decal::maskedGlow(paint.glow, s.alpha) / viewExposure());
        return s;
    }
};
