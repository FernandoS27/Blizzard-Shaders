// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A material graph: what one shader computes for a pixel. Diablo IV authors
// each shader as a node graph over one engine template; a graph here is that
// network written out, named after what it computes, in graphs/.

implementing d4_shaders;

public interface ID4Graph
{
    static D4Surface evaluate(D4Interpolants i);
}

/// A graph that builds its normal in view space and packs RT2.y itself
/// (`D4Surface.metal` is the byte as written; see d4WriteGBufferPacked).
public interface ID4ViewGraph
{
    static D4Surface evaluate(D4Interpolants i);
}
