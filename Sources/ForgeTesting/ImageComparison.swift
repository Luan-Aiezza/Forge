// Copyright © 2026 Luan Aiezza.

import Foundation

/// Quanto uma imagem pode diferir da de referência e ainda assim passar.
///
/// Um pixel "difere" se **algum canal** passa de `maxChannelDelta` (em níveis de 0 a 255). A imagem
/// passa se a fração de pixels que diferem for no máximo `maxDifferingPixelFraction`.
/// GPUs diferentes arredondam mistura e rasterização de forma ligeiramente diferente; por isso o
/// padrão para cenas de GPU não é exato.
public struct ImageTolerance: Equatable, Sendable {
    public var maxChannelDelta: Int
    public var maxDifferingPixelFraction: Double

    public init(maxChannelDelta: Int, maxDifferingPixelFraction: Double) {
        self.maxChannelDelta = maxChannelDelta
        self.maxDifferingPixelFraction = maxDifferingPixelFraction
    }

    /// Bit a bit idêntica.
    public static let exact = ImageTolerance(maxChannelDelta: 0, maxDifferingPixelFraction: 0)
    /// Padrão para renderização em GPU: ±2 níveis em até 0,1% dos pixels (bordas, arredondamento de mistura).
    public static let gpu = ImageTolerance(maxChannelDelta: 2, maxDifferingPixelFraction: 0.001)
}

/// Métricas de diferença entre duas imagens, no mesmo espírito de `Image::compute_image_metrics`
/// do Godot (`core/io/image.cpp:4896`): máximo, média, média quadrática, raiz da média quadrática
/// e relação sinal-ruído de pico — todas sobre as diferenças absolutas por canal (0 a 255).
public struct ImageMetrics: Equatable, Sendable {
    public var max: Int
    public var mean: Double
    public var meanSquared: Double
    public var rootMeanSquared: Double
    /// Em dB; `.infinity` quando as imagens são idênticas.
    public var peakSignalToNoise: Double
}

public struct ImageDiff: Equatable, Sendable {
    public var sizesMatch: Bool
    public var width: Int
    public var height: Int
    /// Pixels com algum canal acima de `maxChannelDelta`.
    public var differingPixels: Int
    public var totalPixels: Int
    public var metrics: ImageMetrics
    /// Primeiro pixel que difere, em ordem de leitura.
    public var firstMismatch: (x: Int, y: Int)?
    public var tolerance: ImageTolerance

    public var differingFraction: Double { totalPixels == 0 ? 0 : Double(differingPixels) / Double(totalPixels) }

    public var passes: Bool { sizesMatch && differingFraction <= tolerance.maxDifferingPixelFraction }

    public static func == (a: ImageDiff, b: ImageDiff) -> Bool {
        a.sizesMatch == b.sizesMatch && a.width == b.width && a.height == b.height
            && a.differingPixels == b.differingPixels && a.totalPixels == b.totalPixels
            && a.metrics == b.metrics && a.firstMismatch?.x == b.firstMismatch?.x
            && a.firstMismatch?.y == b.firstMismatch?.y && a.tolerance == b.tolerance
    }
}

extension ImageDiff: CustomStringConvertible {
    public var description: String {
        if !sizesMatch { return "tamanhos diferentes" }
        let pct = String(format: "%.4f", differingFraction * 100)
        let first = firstMismatch.map { " (primeiro em \($0.x), \($0.y))" } ?? ""
        let rms = String(format: "%.3f", metrics.rootMeanSquared)
        return "\(differingPixels)/\(totalPixels) pixels diferem (\(pct)%)\(first); máx \(metrics.max), RMS \(rms); "
            + "tolerância ±\(tolerance.maxChannelDelta) em até \(tolerance.maxDifferingPixelFraction * 100)%"
    }
}

public enum ImageComparison {
    /// Compara `actual` com `expected`. Com tamanhos diferentes devolve `sizesMatch == false`.
    public static func compare(_ actual: RGBAImage, _ expected: RGBAImage, tolerance: ImageTolerance = .gpu) -> ImageDiff {
        guard actual.width == expected.width, actual.height == expected.height else {
            return ImageDiff(
                sizesMatch: false, width: actual.width, height: actual.height, differingPixels: 0,
                totalPixels: 0,
                metrics: ImageMetrics(max: 255, mean: 255, meanSquared: 65025, rootMeanSquared: 255, peakSignalToNoise: 0),
                firstMismatch: nil, tolerance: tolerance)
        }
        let total = actual.width * actual.height
        var differing = 0
        var maxDelta = 0
        var sum = 0.0, sumSquares = 0.0
        var first: (x: Int, y: Int)?
        actual.pixels.withUnsafeBufferPointer { a in
            expected.pixels.withUnsafeBufferPointer { e in
                for p in 0..<total {
                    var pixelMax = 0
                    for c in 0..<4 {
                        let d = abs(Int(a[p * 4 + c]) - Int(e[p * 4 + c]))
                        pixelMax = Swift.max(pixelMax, d)
                        sum += Double(d)
                        sumSquares += Double(d * d)
                    }
                    maxDelta = Swift.max(maxDelta, pixelMax)
                    if pixelMax > tolerance.maxChannelDelta {
                        differing += 1
                        if first == nil { first = (p % actual.width, p / actual.width) }
                    }
                }
            }
        }
        let samples = Double(total * 4)
        let meanSquared = sumSquares / samples
        let rms = meanSquared.squareRoot()
        let metrics = ImageMetrics(
            max: maxDelta, mean: sum / samples, meanSquared: meanSquared, rootMeanSquared: rms,
            peakSignalToNoise: rms == 0 ? .infinity : 20 * log10(255 / rms))
        return ImageDiff(
            sizesMatch: true, width: actual.width, height: actual.height, differingPixels: differing,
            totalPixels: total, metrics: metrics, firstMismatch: first, tolerance: tolerance)
    }

    /// Imagem para inspeção: a de referência esmaecida, com os pixels que diferem em magenta.
    public static func visualDiff(_ actual: RGBAImage, _ expected: RGBAImage, tolerance: ImageTolerance = .gpu) -> RGBAImage {
        let width = Swift.min(actual.width, expected.width), height = Swift.min(actual.height, expected.height)
        var out = RGBAImage(width: width, height: height, fill: .init(r: 0, g: 0, b: 0))
        for y in 0..<height {
            for x in 0..<width {
                let a = actual[x, y], e = expected[x, y]
                let delta = Swift.max(
                    abs(Int(a.r) - Int(e.r)), abs(Int(a.g) - Int(e.g)),
                    abs(Int(a.b) - Int(e.b)), abs(Int(a.a) - Int(e.a)))
                if delta > tolerance.maxChannelDelta {
                    out[x, y] = .init(r: 255, g: 0, b: 255)
                } else {
                    out[x, y] = .init(r: e.r / 3, g: e.g / 3, b: e.b / 3)
                }
            }
        }
        return out
    }
}
