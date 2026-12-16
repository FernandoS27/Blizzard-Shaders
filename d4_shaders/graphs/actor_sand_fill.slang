// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_SandFill`: `prop_def_gbuff_LiquidFill`'s vessel filled with sand.
// Always the bounds' cylinder, sliding down with the level; the sand's grains (a
// parallaxed mask over a plain one) and its albedo take the place of the bubbles,
// and the level is TEXCOORD8.x.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// RT2.y holds no flag: no metal and no specular level.
public struct PropSandFill : actor::ISpecularGraph
{
    public static actor::Surface evaluate(Interpolants i, out float specular)
    {
        specular = 0.0;
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float3 world = mul(scene::inverseView(), float4(viewPos, 1.0)).xyz;

        // The surface's height: the world's, waved and rippled.
        float flow = mat(LiquidSurfaceSpeed) * scene::time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = sampleMap(worldDye, float2(freq * objectPos.x + flow, freq * objectPos.z + flow)).x;
        float wave = sin(scene::time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float2 uvCylinder = liquidCylinderUv(objectPos.xyz, actor::boundsMin().xyz, actor::boundsMax().xyz);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * 0.00999999978 * mat(LiquidHeightSmoothness);
        float2 uv = float2(uvCylinder.x * mat(LiquidTextureScale), uvCylinder.y * mat(LiquidTextureScale) - level);

        float bias = gStatic[107].w;
        float2 nxy = tex48.SampleBias(d4Sampler0, uv, bias - 1.0).xy * 2.0 - 1.0;
        float nz = normalZ(nxy);
        float r = rsqrt(dot(-viewPos, -viewPos));
        float parallax = r * (-viewPos.y - viewPos.x);
        float depth = (pow(abs(objectPos.x), 1.39999998) * mat(LiquidFillConcaveFactor) + i.texcoord8().x) - level;
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3 n = mul(float3(nxy, nz), float3x3(tangent.xyz, bitangent, geomNormal));
        float3 v = -viewPos * r;

        // The grains: a parallaxed mask over a plain one, on the albedo.
        float grains = tex13.SampleBias(d4Sampler0, float2(uv.x + parallax, uv.y + parallax), bias + 1.0).x;
        float scatter = pow(max(1.0 - depth / mat(LiquidFillSurfaceScatteringFactor), 0.0), mat(LiquidFillScatteringFade)) *
                        mat(LiquidFillScatteringIntensity);
        float sun = max(pow(0.5 - max(dot(n, scene::sunDirection()), 0.0), 3.0) * 0.400000006, 0.0);
        float sand = clamp(albedo.SampleBias(d4Sampler0, uv, bias + 2.0).x, 0.0, 1.0) * 0.949999988 +
                     (sampleMap(tex13, uv).x * 6.0) * min(grains * 5.0, 1.0);

        // The surface seen from above (the vertex normal toward the camera) over the sand.
        float above = clamp(ceil(dot(geomNormal, v) + 0.0500000007), 0.0, 1.0);
        float fresnel = pow(max(dot(n, v), 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(sampleMapWith(tex46, dissolveSampler, uvCylinder).x));
        float swipe = saturate(sampleMapWith(tex94, swipeSampler, uvCylinder).x + mat(CharacterDissolveSwipe));
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 * (clamp(scatter, 0.0, 1.0) * 0.699999988 + 0.300000012);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * scatter;
        float3 colour = saturate(mat(LiquidColor).xyz * sand);
        float glow = scene::sunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) : mat(EmissiveMultiplierNight);

        actor::Surface s;
        s.albedo = ((top - under) + colour) * above + under;
        s.roughness = grains;
        s.metal = 0.0;
        s.ao = 1.0;
        s.viewNormal = float3(above * n.x, above * n.y, above * (n.z + 1.0) - 1.0);
        s.emission = glow * ((((sand + 0.300000012) + fresnel) + sun) - above * 0.300000012);
        s.visible = true;
        s.alpha = saturate((swipe * dissolve) * max(float(sign(depth)), 0.0));
        return s;
    }
};
