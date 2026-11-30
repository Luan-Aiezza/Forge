// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal

public enum OffscreenError: Error, CustomStringConvertible {
    case noDevice
    case commandFailed(String)
    case shaderFailed(String)
    case invalidSize(Int, Int)

    public var description: String {
        switch self {
        case .noDevice: "sem dispositivo Metal"
        case .commandFailed(let why): "comando Metal falhou: \(why)"
        case .shaderFailed(let why): "shader falhou: \(why)"
        case .invalidSize(let w, let h): "tamanho inválido: \(w)x\(h)"
        }
    }
}

/// Renderiza para uma textura fora da tela e devolve os pixels. Base de todos os testes de render
/// (imagem de referência, blend analítico, benchmark de GPU).
///
/// O alvo segue a ADR 0013: `bgra8Unorm`, valores sRGB, sem conversão de gama. A leitura de volta
/// converte para `RGBAImage` (origem no canto superior esquerdo, Y para baixo, ADR 0014).
///
/// Será absorvido pelo núcleo do renderer (etapa 3.2); por enquanto vive aqui para que os testes
/// existam **antes** do renderer.
public final class OffscreenContext {
    public struct Frame {
        /// Presente só se `readback == true`.
        public var image: RGBAImage?
        /// Tempo de GPU do command buffer (inclui a cópia de leitura, se houver).
        public var gpuMilliseconds: Double
    }

    public let device: MTLDevice
    public let queue: MTLCommandQueue

    /// `nil` se não houver GPU (por exemplo, em runners de CI virtualizados).
    public init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
    }

    public static var isAvailable: Bool { MTLCreateSystemDefaultDevice() != nil }

    public func render(
        width: Int, height: Int, clear: MTLClearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1),
        readback: Bool = true, encode: (MTLRenderCommandEncoder) throws -> Void
    ) throws -> Frame {
        guard width > 0, height > 0, width <= 16384, height <= 16384 else { throw OffscreenError.invalidSize(width, height) }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .private
        guard let target = device.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer() else {
            throw OffscreenError.commandFailed("sem textura ou command buffer")
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            throw OffscreenError.commandFailed("sem render encoder")
        }
        try encode(encoder)
        encoder.endEncoding()

        var readbackBuffer: MTLBuffer?
        if readback {
            let length = width * height * 4
            guard let buffer = device.makeBuffer(length: length, options: .storageModeShared),
                  let blit = commands.makeBlitCommandEncoder()
            else { throw OffscreenError.commandFailed("sem buffer de leitura") }
            blit.copy(
                from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: width, height: height, depth: 1),
                to: buffer, destinationOffset: 0, destinationBytesPerRow: width * 4, destinationBytesPerImage: length)
            blit.endEncoding()
            readbackBuffer = buffer
        }

        commands.commit()
        commands.waitUntilCompleted()
        if commands.status != .completed {
            throw OffscreenError.commandFailed(commands.error.map { "\($0)" } ?? "status \(commands.status.rawValue)")
        }
        let gpuMs = (commands.gpuEndTime - commands.gpuStartTime) * 1000

        guard let readbackBuffer else { return Frame(image: nil, gpuMilliseconds: gpuMs) }
        // BGRA → RGBA.
        let count = width * height * 4
        let source = UnsafeBufferPointer(start: readbackBuffer.contents().assumingMemoryBound(to: UInt8.self), count: count)
        var bytes = [UInt8](repeating: 0, count: count)
        for i in stride(from: 0, to: count, by: 4) {
            bytes[i] = source[i + 2]; bytes[i + 1] = source[i + 1]; bytes[i + 2] = source[i]; bytes[i + 3] = source[i + 3]
        }
        return Frame(image: RGBAImage(width: width, height: height, pixels: bytes), gpuMilliseconds: gpuMs)
    }
}
