// Copyright © 2026 Luan Aiezza.

/// `component.field` or `component.field.sub` (e.g. `sprite.tint.a`).
public struct FieldPath: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let component: String
    public let field: String
    public let sub: String?

    public init(component: String, field: String, sub: String? = nil) {
        self.component = component; self.field = field; self.sub = sub
    }

    /// Fails on an empty path, an empty segment, or more than 3 segments.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard (2...3).contains(parts.count), !parts.contains(where: \.isEmpty) else { return nil }
        self.init(component: parts[0], field: parts[1], sub: parts.count == 3 ? parts[2] : nil)
    }

    public var description: String { ([component, field] + (sub.map { [$0] } ?? [])).joined(separator: ".") }
}
