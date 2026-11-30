// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// `forge atlas <folder> --out <name>`: packs the folder's PNG/JPEG files into `<name>.png` + `<name>.atlas.json`.
/// Straight (non-premultiplied) alpha; padding is filled with the sprite's edge pixels ("extrusion"),
/// which avoids bleeding when sampling with linear filtering.
enum AtlasCommand {
    struct Sprite { var name: String; var width: Int; var height: Int; var pixels: [UInt8] }   // straight RGBA

    static func load(_ url: URL) -> Sprite? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = img.width, h = img.height
        guard w > 0, h > 0, w <= 16384, h <= 16384 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: px.count, by: 4) {   // premultiplied to straight
            let a = Int(px[i + 3])
            if a > 0 && a < 255 { for c in 0..<3 { px[i + c] = UInt8(min(255, (Int(px[i + c]) * 255 + a / 2) / a)) } }
        }
        return Sprite(name: url.deletingPathExtension().lastPathComponent, width: w, height: h, pixels: px)
    }

    static func run(folder: URL, out: URL, padding: Int, maxSize: Int) throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var sprites: [Sprite] = []
        for f in files {
            guard let s = load(f) else { FileHandle.standardError.write(Data("warning: could not read \(f.lastPathComponent)\n".utf8)); continue }
            sprites.append(s)
        }
        let result = try AtlasPacker(padding: padding, maxSize: maxSize).pack(sprites.map { .init(name: $0.name, width: $0.width, height: $0.height) })
        var atlas = [UInt8](repeating: 0, count: result.width * result.height * 4)
        let byName = Dictionary(uniqueKeysWithValues: sprites.map { ($0.name, $0) })
        for p in result.placements {
            let s = byName[p.name]!
            for y in -padding..<(s.height + padding) {
                for x in -padding..<(s.width + padding) {
                    let sx = min(max(x, 0), s.width - 1), sy = min(max(y, 0), s.height - 1)
                    let dst = ((p.y + y) * result.width + (p.x + x)) * 4, src = (sy * s.width + sx) * 4
                    for c in 0..<4 { atlas[dst + c] = s.pixels[src + c] }
                }
            }
        }
        let provider = CGDataProvider(data: Data(atlas) as CFData)!
        let image = CGImage(width: result.width, height: result.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: result.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let png = out.appendingPathExtension("png")
        guard let dest = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        var regions = JSONObject()
        for p in result.placements.sorted(by: { $0.name < $1.name }) {
            regions[p.name] = .array([.int(Int64(p.x)), .int(Int64(p.y)), .int(Int64(p.width)), .int(Int64(p.height))])
        }
        let meta = JSONValue.object(JSONObject([("image", .string(png.lastPathComponent)), ("size", .array([.int(Int64(result.width)), .int(Int64(result.height))])),
                                                ("padding", .int(Int64(padding))), ("regions", .object(regions))]))
        try JSONWriter(policy: .hybridCount([], maxScalars: 4)).text(meta).write(to: out.appendingPathExtension("atlas.json"), atomically: true, encoding: .utf8)
        print("\(result.placements.count) image(s) in \(result.width)x\(result.height) (occupancy \(Int(result.occupancy * 100))%) -> \(png.lastPathComponent)")
    }
}
#endif
