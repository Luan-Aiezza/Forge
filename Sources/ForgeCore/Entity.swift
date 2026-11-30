// Copyright © 2026 Luan Aiezza.

/// Handle de entidade: índice + geração. Reusar o índice de uma entidade destruída incrementa a geração,
/// então handles antigos deixam de ser válidos em vez de apontar para a entidade nova.
///
/// Não é o ID estável da cena (texto, serializável): esse mapeamento vive em `ForgeScene`.
public struct Entity: Hashable, Sendable {
    public let index: UInt32
    public let generation: UInt32

    @inlinable public init(index: UInt32, generation: UInt32) {
        self.index = index
        self.generation = generation
    }
}
