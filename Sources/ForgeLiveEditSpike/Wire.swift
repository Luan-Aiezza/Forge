// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene

/// Protocolo do live edit (S7): quadros com prefixo de 4 bytes (big endian) e corpo JSON.
public enum LiveEditWire {
    public static let protocolVersion = 1
    public static let maxFrame = 1 << 20

    public enum WireError: Error, Equatable {
        case closed, frameTooLarge(Int), malformed(String), unsupportedVersion(Int)
    }

    public static func encode(_ message: JSONValue) -> [UInt8] {
        let body = JSONWriter.write(message, policy: .never)
        var out = [UInt8](repeating: 0, count: 4)
        out[0] = UInt8(truncatingIfNeeded: body.count >> 24); out[1] = UInt8(truncatingIfNeeded: body.count >> 16)
        out[2] = UInt8(truncatingIfNeeded: body.count >> 8); out[3] = UInt8(truncatingIfNeeded: body.count)
        return out + body
    }

    public static func json(_ v: FieldValue) -> JSONValue { v.json }
    public static func value(_ j: JSONValue, as type: FieldType) -> FieldValue? { FieldValue(json: j, as: type) }
}
