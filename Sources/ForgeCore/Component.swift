// Copyright © 2026 Luan Aiezza.

/// Plain data attached to entities. Use structs: storage is a dense array per type, and value
/// semantics let `World` be copied (snapshot) with copy-on-write.
public protocol Component: Sendable {}
