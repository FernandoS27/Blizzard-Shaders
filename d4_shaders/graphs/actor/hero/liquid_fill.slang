// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_human_LiquidFill`: the prop's liquid (graphs/actor/item/liquid_fill.slang) on a
// hero, its fill level in TEXCOORD11. A hero's surface laid over it: the wetness, the
// highlight fresnel, the rim glow on the twice-turned normal and the override colour;
// a druid's form may dissolve it.

#include "prelude.slangh"

/// What the hero's dissolve makes of the liquid's alpha.
public interface IHeroLiquidDissolve
{
    static float alpha(float alpha, Interpolants i);
}

public struct HeroLiquidDissolveOff : IHeroLiquidDissolve
{
    public static float alpha(float alpha, Interpolants i) { return alpha; }
};

/// The druid's form, as HeroDissolveDruid lays it, from its ramp (texture 159, on the
/// swipe's sampler) and noise (160).
public struct HeroLiquidDissolveDruid : IHeroLiquidDissolve
{
    public static float alpha(float alpha, Interpolants i)
    {
        float form = 0.0;
        if (mat(OverrideDruidForm) == DruidForm.Shapeshift)
        {
            float4 d = actor::dissolve();
            float2 uv = float2(actor::boundsAngle(ObjectLayout.objectPos(i)),
                               (kDruidDissolveReach - actor::boundsAt(ObjectLayout.objectPos(i), 2)) - d.y *
                                   kDruidDissolveReach);
            float4 ramp = sampleMapWith(actor::shapeshiftRampMap, swipeSampler, uv);
            float noise = sampleMap(actor::shapeshiftNoiseMap,
                                    float2(actor::PixelLayout.uv0(i).x * kDruidNoiseScaleU,
                                           actor::PixelLayout.uv0(i).y * 0.5)).x;
            form =
                saturate(floor(ramp.y * 2.0 * (d.x == actor::DissolveRun.Down ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
        }
        else if (mat(OverrideDruidForm) == DruidForm.Shown)
        {
            form = 1.0;
        }
        float a = saturate(form * alpha);
        portableClip(a - kAlphaCutoff);
        return a;
    }
};

struct HeroLiquidFillUvs
{
    float fillDepth;
    [ForceInline] __init(Interpolants i) { fillDepth = i.texcoord11().x; }
};

public struct HeroLiquidFill<D : IHeroLiquidDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroLiquidFillUvs uvs = HeroLiquidFillUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float3 world = mul(scene::inverseView(), float4(px.viewPos, 1.0)).xyz;

        float2 uvCylinder = liquidCylinderUv(liquidAxes(px.objectPos.xyz), liquidAxes(actor::boundsMin().xyz),
                                             liquidAxes(actor::boundsMax().xyz));
        float2 uv = matOn(UseTextureUV) ? px.uv0.xy : uvCylinder;

        float flow = mat(LiquidSurfaceSpeed) * scene::time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = sampleMap(worldDye, float2(freq * px.objectPos.x + flow, freq * px.objectPos.z + flow)).x;
        float wave = sin(scene::time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float3 viewVec = normalize(-px.viewPos);
        float3 n = mul(unpackNormal(sampleMap(actor::liquidNormalMap, uv).xy), px.tbn);
        float facing = dot(n, viewVec);
        float parallax = facing * mat(LiquidParallax);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * kFillRipple *
                      mat(LiquidHeightSmoothness);
        float depth = (pow(abs(px.objectPos.x), kFillConcavePower) * mat(LiquidFillConcaveFactor) + uvs.fillDepth) -
                      level;

        float2 scaled = mat(LiquidTextureScale) * uv;
        float2 bubbleUv = mat(LiquidBubbleSize) * scaled;
        float drift = mat(LiquidInternalMovement) * depth;
        float near = parallax * 2.0, far = parallax * kFillBubbleFar;
        float a = sampleMap(actor::bubbleMap, float2(scaled.x + near, (scaled.y + near) + drift)).x;
        float b = sampleMap(actor::bubbleMap, float2(scaled.x + far, (scaled.y + far) + drift * kFillBubbleDrift)).x;
        float scatter = pow(max(1.0 - depth / mat(LiquidFillSurfaceScatteringFactor), 0.0),
                            mat(LiquidFillScatteringFade)) *
                        mat(LiquidFillScatteringIntensity);
        float edge = pow(max(1.0 - depth * kFillEdgeSharpness, 0.0), 1.0) * 2.0;
        float sun = max(pow(0.5 - max(dot(n, scene::sunDirection()), 0.0), kFillSunPower) * kFillSunGain, 0.0);
        float2 sparkleUv = float2(bubbleUv.x + level, (scene::time() * kFillSparkleScroll + level) + bubbleUv.y);
        float3 sparkle = clamp(actor::bubbleSparkleMap.SampleBias(bubbleSampler, sparkleUv, scene::mipBias() - 2.0).xyz,
                               0.0, 1.0) * kFillSparkleGain;
        float variation = lerp(1.0 / mat(LiquidColorVariation), mat(LiquidColorVariation) + kFillVariationRange, b * a);
        float3 liquid = saturate(mat(LiquidColor).xyz * (sparkle + variation));

        float above = clamp(ceil(dot(px.geomNormal, viewVec) + kFillFacingBias), 0.0, 1.0);
        float fresnel = pow(max(facing, 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 *
                         (clamp(scatter, 0.0, 1.0) * kFillScatterScale + kFillScatterFloor);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * (edge + scatter);
        float glowMul = scene::sunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) :
                        mat(EmissiveMultiplierNight);
        float3 turned = float3(above * n.x, above * n.y, above * (n.z + 1.0) - 1.0);

        float2 uvDissolve = liquidCylinderUv(px.objectPos.xyz, actor::boundsMin().xyz, actor::boundsMax().xyz);
        float dissolve = saturate(toSigned(mat(CharacterDissolve)) +
                                  saturate(sampleMapWith(actor::dissolveMap, dissolveSampler, uvDissolve).x));
        float swipe = saturate(sampleMapWith(actor::dissolveSwipeMap, swipeSampler, uvDissolve).x +
                               mat(CharacterDissolveSwipe));

        // The hero's layer: the rim glow reads the turned normal taken through the frame again.
        float wet = actor::wetness();
        float3 highlight = actor::highlight(dot(normalize(viewVec), normalize(px.geomNormal)));
        float rim = actor::rimGlow(normalize(mul(turned, px.tbn)), actor::boundsHeight(px.objectPos));
        float4 over = actor::overrideColor();
        float3 color = (1.0 - wet * actor::kWetDarkening) * (((top - under) + liquid) * above + under);

        actor::Surface s;
        s.albedo = lerp(actor::highlighted(color, highlight), over.xyz, over.w * rim);
        s.roughness = 0.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.viewNormal = turned;
        s.emission = actor::emitted(highlight, glowMul *
                                    (((kFillUnderLift - above * kFillUnderLift) + fresnel) + sun)) + rim;
        s.visible = true;
        s.alpha = D.alpha(saturate((swipe * dissolve) * max(float(sign(depth)), 0.0)), i);
        return s;
    }
};
