// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_LiquidFill`: liquid in a vessel, wrapped around the bounds as a
// cylinder (or by the mesh's UVs). The fill level (TEXCOORD9.x, cupped toward the
// sides) against the world height, waved and rippled, cuts the pixel; bubbles drift
// under a parallaxed surface, lit toward the camera and away from the sun.

#include "prelude.slangh"

/// Translucent with no colour of its own.
public struct LiquidTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return float3(0.0, 0.0, 0.0); }
};

public struct PropLiquidFill : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float3 world = mul(scene::inverseView(), float4(px.viewPos, 1.0)).xyz;

        float2 uvCylinder = liquidCylinderUv(liquidAxes(px.objectPos.xyz), liquidAxes(actor::boundsMin().xyz),
                                             liquidAxes(actor::boundsMax().xyz));
        float2 uv = matOn(UseTextureUV) ? px.uv0.xy : uvCylinder;

        // The surface's height: the world's, waved and rippled.
        float flow = mat(LiquidSurfaceSpeed) * scene::time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = sampleMap(worldDye, float2(freq * px.objectPos.x + flow, freq * px.objectPos.z + flow)).x;
        float wave = sin(scene::time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float3 viewVec = normalize(-px.viewPos);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3 n = mul(unpackNormal(sampleMap(actor::liquidNormalMap, uv).xy),
                       float3x3(tangent.xyz, bitangent, px.geomNormal));
        float facing = dot(n, viewVec);
        float parallax = facing * mat(LiquidParallax);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * kFillRipple *
                      mat(LiquidHeightSmoothness);
        float depth = (pow(abs(px.objectPos.x), kFillConcavePower) * mat(LiquidFillConcaveFactor) + px.uv0.z) -
                      level;

        // Two bubble layers at two parallax depths, drifting with the depth.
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

        // The surface seen from above (the vertex normal toward the camera) over the liquid.
        float above = clamp(ceil(dot(px.geomNormal, viewVec) + kFillFacingBias), 0.0, 1.0);
        float fresnel = pow(max(facing, 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 *
                         (clamp(scatter, 0.0, 1.0) * kFillScatterScale + kFillScatterFloor);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * (edge + scatter);
        float glow = scene::sunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) :
                     mat(EmissiveMultiplierNight);

        // The dissolve and its swipe, on the unturned cylinder.
        float2 uvDissolve = liquidCylinderUv(px.objectPos.xyz, actor::boundsMin().xyz, actor::boundsMax().xyz);
        float dissolve = saturate(toSigned(mat(CharacterDissolve)) +
                                  saturate(sampleMapWith(actor::dissolveMap, dissolveSampler, uvDissolve).x));
        float swipe = saturate(sampleMapWith(actor::dissolveSwipeMap, swipeSampler, uvDissolve).x +
                               mat(CharacterDissolveSwipe));

        actor::Surface s;
        s.albedo = ((top - under) + liquid) * above + under;
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.viewNormal = float3(above * n.x, above * n.y, above * (n.z + 1.0) - 1.0);
        s.emission = glow * (((fresnel + kFillUnderLift) + sun) - above * kFillUnderLift);
        s.visible = true;
        s.alpha = saturate((swipe * dissolve) * max(float(sign(depth)), 0.0));
        return s;
    }
};
