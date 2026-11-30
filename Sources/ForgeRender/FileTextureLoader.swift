// Copyright © 2026 Luan Aiezza.

import CoreGraphics
import Foundation
import ForgeScene
import ImageIO

/// Carrega PNG/JPEG de uma raiz de projeto (`res://` do Forge). Devolve alfa **reto** (ADR 0013).
/// Caminhos fora da raiz (`..`, absolutos) são recusados; imagens grandes demais também.
public struct FileTextureLoader: Sendable {
    public static let maxDimension = 16384
    public var root: URL
    public init(root: URL) { self.root = root }

    public func load(_ ref: AssetRef) -> TextureData? {
        guard AssetRef.isValidPath(ref.path) else { return nil }
        let url = root.appendingPathComponent(ref.path)
        guard url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = img.width, h = img.height
        guard w > 0, h > 0, w <= Self.maxDimension, h <= Self.maxDimension else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: px.count, by: 4) {   // pré-multiplicado → reto
            let a = Int(px[i + 3])
            if a > 0 && a < 255 { for c in 0..<3 { px[i + c] = UInt8(min(255, (Int(px[i + c]) * 255 + a / 2) / a)) } }
        }
        return TextureData(width: w, height: h, rgba: px)
    }
}
