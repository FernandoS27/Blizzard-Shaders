// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred scenery's permutation without the flow (`scene_def_gbuff_hatred`
// with no flow map): EnvSceneHatredFlow's surface on the plain normal map.

#include "prelude.slangh"
__include "graphs/env/hatred/scene";

/// The plain scenery: the normal map alone.
public struct HatredScenePlain : IHatredVariant
{
    public static HatredUvs uvs(Interpolants i) { return HatredUvs.scenePlain(i); }
    public static float3 surfaceNormal(HatredUvs uv) { return unpackNormal(sampleMap(normal, uv.maps).xy); }
}

public typealias EnvSceneHatredPlain = EnvSceneHatredOf<HatredScenePlain>;
