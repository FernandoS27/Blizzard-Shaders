// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_LiquidFill`: liquid in a vessel, wrapped around the bounds as a
// cylinder (or by the mesh's UVs). The fill level (TEXCOORD9.x, cupped toward the
// sides) against the world height, waved and rippled, cuts the pixel; bubbles drift
// under a parallaxed surface, lit toward the camera and away from the sun.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// The bubble sparkle's sampler and the dissolve swipe's (their registers per slot).
#ifndef D4_S_bubbleSampler
#define D4_S_bubbleSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_bubbleSampler, 2)]]
#endif
SamplerState bubbleSampler : register(D4_S_bubbleSampler);
#ifndef D4_S_swipeSampler
#define D4_S_swipeSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_swipeSampler, 2)]]
#endif
SamplerState swipeSampler : register(D4_S_swipeSampler);

/// The bounds' axes turned so the cylinder stands on the projection direction's.
float3 liquidAxes(float3 axes)
{
    float dir = mat(CylindricalUVProjectionDirection);
    return dir == 0.0 ? axes.xyz
         : dir == 1.0 ? axes.zxy
         : dir == 2.0 ? axes.yzx
         : axes.xyz;
}

/// The angle around the bounds' third axis and the height down it, 0..1.
float2 liquidCylinderUv(float3 position, float3 boundsMin, float3 boundsMax)
{
    float3 t = (position - boundsMin) / (boundsMax - boundsMin);
    float x = t.x * 2.0 - 1.0, y = t.y * 2.0 - 1.0;
    return float2(angleTurns(y, x), 1.0 - t.z);
}

/// Translucent with no colour of its own.
public struct LiquidTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return float3(0.0, 0.0, 0.0); }
};

public struct PropLiquidFill : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float3 world = mul(scene::inverseView(), float4(viewPos, 1.0)).xyz;

        float2 uvCylinder = liquidCylinderUv(liquidAxes(objectPos.xyz), liquidAxes(actor::boundsMin().xyz),
                                             liquidAxes(actor::boundsMax().xyz));
        float2 uv = mat(UseTextureUV) > 0.5 ? i.texcoord8().xy : uvCylinder;

        // The surface's height: the world's, waved and rippled.
        float flow = mat(LiquidSurfaceSpeed) * scene::time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = sampleMap(worldDye, float2(freq * objectPos.x + flow, freq * objectPos.z + flow)).x;
        float wave = sin(scene::time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float3 viewVec = normalize(-viewPos);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3 n = mul(unpackNormal(sampleMap(tex48, uv).xy), float3x3(tangent.xyz, bitangent, geomNormal));
        float facing = dot(n, viewVec);
        float parallax = facing * mat(LiquidParallax);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * 0.00999999978 * mat(LiquidHeightSmoothness);
        float depth = (pow(abs(objectPos.x), 1.39999998) * mat(LiquidFillConcaveFactor) + i.texcoord9().x) - level;

        // Two bubble layers at two parallax depths, drifting with the depth.
        float2 scaled = mat(LiquidTextureScale) * uv;
        float2 bubbleUv = mat(LiquidBubbleSize) * scaled;
        float drift = mat(LiquidInternalMovement) * depth;
        float near = parallax * 2.0, far = parallax * 0.300000012;
        float a = sampleMap(tex43, float2(scaled.x + near, (scaled.y + near) + drift)).x;
        float b = sampleMap(tex43, float2(scaled.x + far, (scaled.y + far) + drift * 1.29999995)).x;
        float scatter = pow(max(1.0 - depth / mat(LiquidFillSurfaceScatteringFactor), 0.0), mat(LiquidFillScatteringFade)) *
                        mat(LiquidFillScatteringIntensity);
        float edge = pow(max(1.0 - depth * 200.0, 0.0), 1.0) * 2.0;
        float sun = max(pow(0.5 - max(dot(n, scene::sunDirection()), 0.0), 3.0) * 0.400000006, 0.0);
        float2 sparkleUv = float2(bubbleUv.x + level, (scene::time() * 0.00999999978 + level) + bubbleUv.y);
        float3 sparkle = clamp(tex45.SampleBias(bubbleSampler, sparkleUv, gStatic[107].w - 2.0).xyz, 0.0, 1.0) * 5.0;
        float variation = lerp(1.0 / mat(LiquidColorVariation), mat(LiquidColorVariation) + 16.0, b * a);
        float3 liquid = saturate(mat(LiquidColor).xyz * (sparkle + variation));

        // The surface seen from above (the vertex normal toward the camera) over the liquid.
        float above = clamp(ceil(dot(geomNormal, viewVec) + 0.0500000007), 0.0, 1.0);
        float fresnel = pow(max(facing, 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 * (clamp(scatter, 0.0, 1.0) * 0.699999988 + 0.300000012);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * (edge + scatter);
        float glow = scene::sunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) : mat(EmissiveMultiplierNight);

        // The dissolve and its swipe, on the unturned cylinder.
        float2 uvDissolve = liquidCylinderUv(objectPos.xyz, actor::boundsMin().xyz, actor::boundsMax().xyz);
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(sampleMapWith(tex46, dissolveSampler, uvDissolve).x));
        float swipe = saturate(sampleMapWith(tex94, swipeSampler, uvDissolve).x + mat(CharacterDissolveSwipe));

        actor::Surface s;
        s.albedo = ((top - under) + liquid) * above + under;
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.viewNormal = float3(above * n.x, above * n.y, above * (n.z + 1.0) - 1.0);
        s.emission = glow * (((fresnel + 0.300000012) + sun) - above * 0.300000012);
        s.visible = true;
        s.alpha = saturate((swipe * dissolve) * max(float(sign(depth)), 0.0));
        return s;
    }
};
