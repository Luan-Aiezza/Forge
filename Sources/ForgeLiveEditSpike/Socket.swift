// Copyright © 2026 Luan Aiezza.

import Foundation

/// Soquete de domínio Unix (POSIX) com leitura e escrita completas.
final class UnixSocket: @unchecked Sendable {
    let fd: Int32
    init(fd: Int32) { self.fd = fd }
    deinit { close(fd) }

    static func listen(path: String) throws -> UnixSocket {
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw posix() }
        var addr = try address(path)
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard ok == 0, Foundation.listen(fd, 4) == 0 else { close(fd); throw posix() }
        return UnixSocket(fd: fd)
    }

    static func connect(path: String) throws -> UnixSocket {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw posix() }
        var addr = try address(path)
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Foundation.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard ok == 0 else { close(fd); throw posix() }
        return UnixSocket(fd: fd)
    }

    func accept() throws -> UnixSocket {
        let c = Foundation.accept(fd, nil, nil)
        guard c >= 0 else { throw Self.posix() }
        return UnixSocket(fd: c)
    }

    func write(_ bytes: [UInt8]) throws {
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { send(fd, $0.baseAddress! + sent, bytes.count - sent, 0) }
            if n < 0 { if errno == EINTR { continue }; throw Self.posix() }
            sent += n
        }
    }

    /// `nil` = o outro lado fechou antes do primeiro byte; fechar no meio de um quadro lança `closed`.
    func read(count: Int) throws -> [UInt8]? {
        var buf = [UInt8](repeating: 0, count: count)
        var got = 0
        while got < count {
            let n = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, count - got, 0) }
            if n == 0 { if got == 0 { return nil }; throw LiveEditWire.WireError.closed }
            if n < 0 { if errno == EINTR { continue }; throw Self.posix() }
            got += n
        }
        return buf
    }

    func shutdownBoth() { shutdown(fd, SHUT_RDWR) }

    static func posix() -> Error { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }

    private static func address(_ path: String) throws -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw LiveEditWire.WireError.malformed("caminho do soquete longo demais") }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        return addr
    }
}

extension UnixSocket {
    func readFrame() throws -> [UInt8]? {
        guard let h = try read(count: 4) else { return nil }
        let n = Int(h[0]) << 24 | Int(h[1]) << 16 | Int(h[2]) << 8 | Int(h[3])
        guard n <= LiveEditWire.maxFrame else { throw LiveEditWire.WireError.frameTooLarge(n) }
        return try read(count: n) ?? { throw LiveEditWire.WireError.closed }()
    }
}
