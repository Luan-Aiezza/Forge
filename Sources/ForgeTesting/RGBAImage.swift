// Copyright © 2026 Luan Aiezza.

import Foundation
import ImageIO

/// Imagem RGBA de 8 bits por canal, **alpha reto** (não pré-multiplicado).
///
/// Convenção (ADR 0014): `pixels` guarda as linhas **de cima para baixo**, então `(0, 0)` é o canto
/// superior esquerdo e o eixo Y cresce para baixo, igual ao espaço de tela do Forge.
public struct RGBAImage: Equatable, Sendable {
    public struct Pixel: Equatable, Sendable {
        public var r: UInt8, g: UInt8, b: UInt8, a: UInt8
        public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
            self.r = r; self.g = g; self.b = b; self.a = a
        }
    }

    public let width: Int
    public let height: Int
    /// `width · height · 4` bytes, ordem R, G, B, A.
    public private(set) var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(width > 0 && height > 0, "RGBAImage: dimensões devem ser positivas")
        precondition(pixels.count == width * height * 4, "RGBAImage: \(pixels.count) bytes para \(width)x\(height)")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: Pixel = Pixel(r: 0, g: 0, b: 0, a: 0)) {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = fill.r; bytes[i + 1] = fill.g; bytes[i + 2] = fill.b; bytes[i + 3] = fill.a
        }
        self.init(width: width, height: height, pixels: bytes)
    }

    public subscript(x: Int, y: Int) -> Pixel {
        get {
            let i = offset(x, y)
            return Pixel(r: pixels[i], g: pixels[i + 1], b: pixels[i + 2], a: pixels[i + 3])
        }
        set {
            let i = offset(x, y)
            pixels[i] = newValue.r; pixels[i + 1] = newValue.g; pixels[i + 2] = newValue.b; pixels[i + 3] = newValue.a
        }
    }

    private func offset(_ x: Int, _ y: Int) -> Int {
        precondition(x >= 0 && x < width && y >= 0 && y < height, "RGBAImage: (\(x), \(y)) fora de \(width)x\(height)")
        return (y * width + x) * 4
    }
}

public enum ImageFileError: Error, CustomStringConvertible {
    case encodingFailed
    case decodingFailed(String)

    public var description: String {
        switch self {
        case .encodingFailed: "falha ao codificar PNG"
        case .decodingFailed(let why): "falha ao decodificar PNG: \(why)"
        }
    }
}

// MARK: - PNG

extension RGBAImage {
    /// Codifica em PNG de 8 bits, RGBA, alpha reto, marcado como sRGB (sem conversão de cor).
    public func pngData() throws -> Data {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ImageFileError.encodingFailed }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw ImageFileError.encodingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImageFileError.encodingFailed }
        return data as Data
    }

    /// Decodifica um PNG. Quando o arquivo já está em RGBA8 com alpha reto os bytes são copiados
    /// sem conversão; qualquer outro formato é redesenhado em sRGB (e desfaz a pré-multiplicação).
    public init(pngData: Data) throws {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ImageFileError.decodingFailed("dados inválidos") }
        let width = image.width, height = image.height

        if image.bitsPerComponent == 8, image.bitsPerPixel == 32, image.alphaInfo == .last,
           image.bitmapInfo.contains(.byteOrderDefault), let raw = image.dataProvider?.data as Data? {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            for y in 0..<height {
                let row = y * image.bytesPerRow
                bytes.replaceSubrange((y * width * 4)..<((y + 1) * width * 4), with: raw[row..<(row + width * 4)])
            }
            self.init(width: width, height: height, pixels: bytes)
            return
        }

        // Caminho geral: desenhar em RGBA pré-multiplicado e desfazer.
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ImageFileError.decodingFailed("sem contexto de desenho") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let base = context.data else { throw ImageFileError.decodingFailed("sem dados") }
        let buffer = UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self), count: width * height * 4)
        var bytes = Array(buffer)
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i + 3] != 0 && bytes[i + 3] != 255 {
            let alpha = Double(bytes[i + 3]) / 255
            for c in 0..<3 { bytes[i + c] = UInt8(min(255, (Double(bytes[i + c]) / alpha).rounded())) }
        }
        self.init(width: width, height: height, pixels: bytes)
    }
}
