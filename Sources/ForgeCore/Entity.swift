// Copyright © 2026 Luan Aiezza.

/// Entity handle: index + generation. Reusing the index of a destroyed entity bumps the generation,
/// so stale handles become invalid instead of pointing at the new entity.
///
/// Not the stable scene ID (text, serializable): that mapping lives in `ForgeScene`.
public struct Entity: Hashable, Sendable {
    public let index: UInt32
    public let generation: UInt32

    @inlinable public init(index: UInt32, generation: UInt32) {
        self.index = index
        self.generation = generation
    }
}
