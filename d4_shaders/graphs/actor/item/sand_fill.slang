// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_SandFill`: `prop_def_gbuff_LiquidFill`'s vessel filled with sand.
// Always the bounds' cylinder, sliding down with the level; the sand's grains (a
// parallaxed mask over a plain one) and its albedo take the place of the bubbles,
// and the level is TEXCOORD8.x.

#include "prelude.slangh"

/// RT2.y holds no flag: no metal and no specular level.
public struct PropSandFill : actor::ISpecularGraph
{
    public static actor::Surface evaluate(Interpolants i, out float specular)
    {
        specular = 0.0;
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float3 world = mul(scene::inverseView(), float4(px.viewPos, 1.0)).xyz;

        // The surface's height: the world's, waved and rippled.
        float flow = mat(LiquidSurfaceSpeed) * scene::time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = sampleMap(worldDye, float2(freq * px.objectPos.x + flow, freq * px.objectPos.z + flow)).x;
        float wave = sin(scene::time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float2 uvCylinder = liquidCylinderUv(px.objectPos.xyz, actor::boundsMin().xyz, actor::boundsMax().xyz);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * kFillRipple *
                      mat(LiquidHeightSmoothness);
        float2 uv = float2(uvCylinder.x * mat(LiquidTextureScale), uvCylinder.y * mat(LiquidTextureScale) - level);

        float bias = scene::mipBias();
        float2 nxy = toSigned(actor::sandNormalMap.SampleBias(d4Sampler0, uv, bias - 1.0).xy);
        float nz = normalZ(nxy);
        float r = rsqrt(dot(-px.viewPos, -px.viewPos));
        float parallax = r * (-px.viewPos.y - px.viewPos.x);
        float depth = (pow(abs(px.objectPos.x), kFillConcavePower) * mat(LiquidFillConcaveFactor) + px.uv0.x) -
                      level;
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3 n = mul(float3(nxy, nz), float3x3(tangent.xyz, bitangent, px.geomNormal));
        float3 v = -px.viewPos * r;

        // The grains: a parallaxed mask over a plain one, on the albedo.
        float grains = actor::sandGrainMap.SampleBias(d4Sampler0, float2(uv.x + parallax, uv.y + parallax), bias +
                                                      1.0).x;
        float scatter = pow(max(1.0 - depth / mat(LiquidFillSurfaceScatteringFactor), 0.0),
                            mat(LiquidFillScatteringFade)) *
                        mat(LiquidFillScatteringIntensity);
        float sun = max(pow(0.5 - max(dot(n, scene::sunDirection()), 0.0), kFillSunPower) * kFillSunGain, 0.0);
        float sand = clamp(albedo.SampleBias(d4Sampler0, uv, bias + 2.0).x, 0.0, 1.0) * kSandWeight +
                     (sampleMap(actor::sandGrainMap, uv).x * kSandGrainMapGain) * min(grains * kSandGrainGain, 1.0);

        // The surface seen from above (the vertex normal toward the camera) over the sand.
        float above = clamp(ceil(dot(px.geomNormal, v) + kFillFacingBias), 0.0, 1.0);
        float fresnel = pow(max(dot(n, v), 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float dissolve = saturate(toSigned(mat(CharacterDissolve)) +
                                  saturate(sampleMapWith(actor::dissolveMap, dissolveSampler, uvCylinder).x));
        float swipe = saturate(sampleMapWith(actor::dissolveSwipeMap, swipeSampler, uvCylinder).x +
                               mat(CharacterDissolveSwipe));
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 *
                         (clamp(scatter, 0.0, 1.0) * kFillScatterScale + kFillScatterFloor);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * scatter;
        float3 colour = saturate(mat(LiquidColor).xyz * sand);
        float glow = scene::sunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) :
                     mat(EmissiveMultiplierNight);

        actor::Surface s;
        s.albedo = ((top - under) + colour) * above + under;
        s.roughness = grains;
        s.metal = 0.0;
        s.ao = 1.0;
        s.viewNormal = float3(above * n.x, above * n.y, above * (n.z + 1.0) - 1.0);
        s.emission = glow * ((((sand + kFillUnderLift) + fresnel) + sun) - above * kFillUnderLift);
        s.visible = true;
        s.alpha = saturate((swipe * dissolve) * max(float(sign(depth)), 0.0));
        return s;
    }
};
