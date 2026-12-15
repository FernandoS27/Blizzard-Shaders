// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_SandFill`: `prop_def_gbuff_LiquidFill`'s vessel filled with sand.
// Always the bounds' cylinder, sliding down with the level; the sand's grains (a
// parallaxed mask over a plain one) and its albedo take the place of the bubbles,
// and the level is TEXCOORD8.x.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// RT2.y holds no flag: no metal and no specular level.
public struct PropSandFill : ID4ActorSpecularGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i, out float specular)
    {
        specular = 0.0;
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float3 world = mul(d4InverseView(), float4(p, 1.0)).xyz;

        // The surface's height: the world's, waved and rippled.
        float flow = mat(LiquidSurfaceSpeed) * d4Time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = d4Sample(worldDye, float2(freq * obj.x + flow, freq * obj.z + flow)).x;
        float wave = sin(d4Time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float2 uvCylinder = liquidCylinderUv(obj.xyz, d4BoundsMin().xyz, d4BoundsMax().xyz);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * 0.00999999978 * mat(LiquidHeightSmoothness);
        float2 uv = float2(uvCylinder.x * mat(LiquidTextureScale), uvCylinder.y * mat(LiquidTextureScale) - level);

        float bias = gStatic[107].w;
        float2 nxy = tex48.SampleBias(d4Sampler0, uv, bias - 1.0).xy * 2.0 - 1.0;
        float nz = sqrt(max(1.0 - nxy.x * nxy.x - nxy.y * nxy.y, 0.0));
        float r = rsqrt(dot(-p, -p));
        float parallax = r * (-p.y - p.x);
        float depth = (pow(abs(obj.x), 1.39999998) * mat(LiquidFillConcaveFactor) + i.texcoord8().x) - level;
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3 n = mul(float3(nxy, nz), float3x3(t.xyz, bitangent, g));
        float3 v = -p * r;

        // The grains: a parallaxed mask over a plain one, on the albedo.
        float grains = tex13.SampleBias(d4Sampler0, float2(uv.x + parallax, uv.y + parallax), bias + 1.0).x;
        float scatter = pow(max(1.0 - depth / mat(LiquidFillSurfaceScatteringFactor), 0.0), mat(LiquidFillScatteringFade)) *
                        mat(LiquidFillScatteringIntensity);
        float sun = max(pow(0.5 - max(dot(n, d4SunDirection()), 0.0), 3.0) * 0.400000006, 0.0);
        float sand = clamp(albedo.SampleBias(d4Sampler0, uv, bias + 2.0).x, 0.0, 1.0) * 0.949999988 +
                     (d4Sample(tex13, uv).x * 6.0) * min(grains * 5.0, 1.0);

        // The surface seen from above (the vertex normal toward the camera) over the sand.
        float above = clamp(ceil(dot(g, v) + 0.0500000007), 0.0, 1.0);
        float fresnel = pow(max(dot(n, v), 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(d4SampleWith(tex46, dissolveSampler, uvCylinder).x));
        float swipe = saturate(d4SampleWith(tex94, swipeSampler, uvCylinder).x + mat(CharacterDissolveSwipe));
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 * (clamp(scatter, 0.0, 1.0) * 0.699999988 + 0.300000012);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * scatter;
        float3 colour = saturate(mat(LiquidColor).xyz * sand);
        float glow = d4SunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) : mat(EmissiveMultiplierNight);

        D4ActorSurface s;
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
