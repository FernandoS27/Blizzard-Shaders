// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Andariel's two-sided actor (`actor_2sided_alphatest_pbr_Andariel`):
// actor_opaque_pbr's hit flash on a tinted colour, cut by a dissolve and by a
// fade that runs down the colour's V, roughened by a hash of its U.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvActorAndariel : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float3 n = i.viewNormal();
        float3 rim = n - mat(HitFlashNormalMapInfluence) * n;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 base = sampleMap(albedo, uv01.zw);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);

        float fade = saturate(((1.0 - uv01.w) + hash(floor(uv01.z * 600.0) * 0.00166666671) +
                               ditherNoise(i.position().xy)) * 0.600000024);
        float dissolve = saturate((mat(AlphaDissolve) * 2.0 - 1.0) + sampleMap(tex94, uv23.zw).x);
        float cut = base.a * fade * dissolve;

        float4 t = sampleMap(normal, uv23.xy);
        float3 tn = unpackNormal(t.xy);

        Surface s;
        s.albedo = lerp(mat(Color).xyz * base.rgb * hit.tint, flashColor, saturate(hit.strength));
        s.roughness = sampleMap(roughness, uv45.zw).x;
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = 1.0;
        s.normal = float3((t.x * 10.0 - 5.0) * tn.x, (t.y * 10.0 - 5.0) * tn.y, tn.z * tn.z * 5.0);
        s.emission = powExp2(sampleMap(tex86, uv45.xy).x, 4.0) / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x;
        s.coverage = cut * i.color0().x >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        s.alpha = cut;
        return s;
    }
};
