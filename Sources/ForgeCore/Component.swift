// Copyright © 2026 Luan Aiezza.

/// Dados puros anexados a entidades. Use `struct`s: o armazenamento é um array denso por tipo,
/// e valores permitem que `World` seja copiado (snapshot) com copy-on-write.
public protocol Component: Sendable {}
