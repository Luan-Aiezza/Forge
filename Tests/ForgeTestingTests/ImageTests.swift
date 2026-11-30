// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeTesting

@Suite struct RGBAImageTests {
    @Test func subscriptReadsAndWritesPixels() {
        var image = RGBAImage(width: 3, height: 2, fill: .init(r: 1, g: 2, b: 3, a: 4))
        #expect(image[2, 1] == .init(r: 1, g: 2, b: 3, a: 4))
        image[1, 0] = .init(r: 9, g: 8, b: 7, a: 6)
        #expect(image[1, 0] == .init(r: 9, g: 8, b: 7, a: 6))
        #expect(image.pixels[4..<8] == [9, 8, 7, 6])   // rows top to bottom, RGBA
    }

    @Test func opaquePngRoundTripIsExact() throws {
        var image = RGBAImage(width: 17, height: 9, fill: .init(r: 0, g: 0, b: 0))
        for y in 0..<9 {
            for x in 0..<17 { image[x, y] = .init(r: UInt8(x * 15), g: UInt8(y * 28), b: UInt8((x * y) % 256)) }
        }
        let decoded = try RGBAImage(pngData: image.pngData())
        #expect(decoded == image)
    }

    @Test func semiTransparentPngKeepsStraightAlpha() throws {
        // Straight alpha: the color under a nearly transparent pixel must survive a round trip.
        var image = RGBAImage(width: 4, height: 1)
        image[0, 0] = .init(r: 200, g: 100, b: 50, a: 128)
        image[1, 0] = .init(r: 255, g: 0, b: 0, a: 10)
        image[2, 0] = .init(r: 10, g: 20, b: 30, a: 255)
        image[3, 0] = .init(r: 0, g: 0, b: 0, a: 0)
        let decoded = try RGBAImage(pngData: image.pngData())
        for x in 0..<3 {
            let a = image[x, 0], b = decoded[x, 0]
            #expect(a.a == b.a)
            #expect(abs(Int(a.r) - Int(b.r)) <= 1 && abs(Int(a.g) - Int(b.g)) <= 1 && abs(Int(a.b) - Int(b.b)) <= 1,
                    "pixel \(x): \(a) vs \(b)")
        }
        #expect(decoded[3, 0].a == 0)
    }

    @Test func pngDataIsDeterministic() throws {
        let image = RGBAImage(width: 8, height: 8, fill: .init(r: 12, g: 34, b: 56))
        #expect(try image.pngData() == image.pngData())
    }

    @Test func invalidPngThrows() {
        #expect(throws: ImageFileError.self) { _ = try RGBAImage(pngData: Data("not a png".utf8)) }
    }
}

@Suite struct ImageComparisonTests {
    private let base = RGBAImage(width: 4, height: 4, fill: .init(r: 100, g: 100, b: 100))

    @Test func identicalImagesPassWithExactTolerance() {
        let diff = ImageComparison.compare(base, base, tolerance: .exact)
        #expect(diff.passes && diff.differingPixels == 0)
        #expect(diff.metrics.max == 0 && diff.metrics.rootMeanSquared == 0)
        #expect(diff.metrics.peakSignalToNoise == .infinity)
    }

    @Test func smallDeltaPassesOnlyWithinTheChannelTolerance() {
        var other = base
        other[1, 1] = .init(r: 102, g: 100, b: 100)
        #expect(ImageComparison.compare(other, base, tolerance: .init(maxChannelDelta: 2, maxDifferingPixelFraction: 0)).passes)
        #expect(!ImageComparison.compare(other, base, tolerance: .init(maxChannelDelta: 1, maxDifferingPixelFraction: 0)).passes)
    }

    @Test func fractionOfDifferingPixelsIsRespected() {
        var other = base
        other[0, 0] = .init(r: 200, g: 100, b: 100)   // 1 of 16 pixels = 6.25%
        let strict = ImageTolerance(maxChannelDelta: 0, maxDifferingPixelFraction: 0.05)
        let loose = ImageTolerance(maxChannelDelta: 0, maxDifferingPixelFraction: 0.07)
        #expect(!ImageComparison.compare(other, base, tolerance: strict).passes)
        let diff = ImageComparison.compare(other, base, tolerance: loose)
        #expect(diff.passes)
        #expect(diff.differingPixels == 1)
        #expect(diff.firstMismatch?.x == 0 && diff.firstMismatch?.y == 0)
    }

    @Test func metricsMatchAHandComputedExample() {
        var other = base
        other[2, 3] = .init(r: 110, g: 100, b: 100)   // one channel differs by 10 across 64 samples
        let m = ImageComparison.compare(other, base, tolerance: .exact).metrics
        #expect(m.max == 10)
        #expect(abs(m.mean - 10.0 / 64) < 1e-12)
        #expect(abs(m.meanSquared - 100.0 / 64) < 1e-12)
        #expect(abs(m.rootMeanSquared - (100.0 / 64).squareRoot()) < 1e-12)
        #expect(abs(m.peakSignalToNoise - 20 * log10(255 / (100.0 / 64).squareRoot())) < 1e-9)
    }

    @Test func differentSizesNeverPass() {
        let small = RGBAImage(width: 2, height: 2)
        let diff = ImageComparison.compare(small, base, tolerance: .init(maxChannelDelta: 255, maxDifferingPixelFraction: 1))
        #expect(!diff.sizesMatch && !diff.passes)
    }

    @Test func alphaChannelIsCompared() {
        var other = base
        other[0, 0].a = 200
        #expect(!ImageComparison.compare(other, base, tolerance: .exact).passes)
    }

    @Test func visualDiffMarksMismatchesInMagenta() {
        var other = base
        other[3, 0] = .init(r: 255, g: 0, b: 0)
        let visual = ImageComparison.visualDiff(other, base, tolerance: .exact)
        #expect(visual[3, 0] == .init(r: 255, g: 0, b: 255))
        #expect(visual[0, 0] == .init(r: 33, g: 33, b: 33))   // dimmed reference
    }
}

@Suite struct GoldenStoreTests {
    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("forge-golden-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func image(_ value: UInt8) -> RGBAImage { RGBAImage(width: 8, height: 8, fill: .init(r: value, g: 0, b: 0)) }

    @Test func missingGoldenFailsAndNeverCreatesItSilently() throws {
        let root = try makeDirectory()
        let store = GoldenStore(
            directory: root.appendingPathComponent("g"), resultsDirectory: root.appendingPathComponent("r"), updateMode: false)
        let outcome = try store.verify(image(10), named: "scene")
        guard case .missing = outcome else { Issue.record("expected .missing, got \(outcome)"); return }
        #expect(!outcome.isSuccess)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("g/scene.png").path))
        #expect("\(outcome)".contains("FORGE_UPDATE_GOLDEN=1"))
    }

    @Test func updateModeWritesTheGoldenAndALaterRunMatches() throws {
        let root = try makeDirectory()
        let results = root.appendingPathComponent("r")
        let updating = GoldenStore(directory: root.appendingPathComponent("g"), resultsDirectory: results, updateMode: true)
        #expect(try updating.verify(image(10), named: "scene") == .updated)

        let checking = GoldenStore(directory: root.appendingPathComponent("g"), resultsDirectory: results, updateMode: false)
        let outcome = try checking.verify(image(10), named: "scene")
        #expect(outcome.isSuccess)
        guard case .matched = outcome else { Issue.record("expected .matched"); return }
    }

    @Test func mismatchWritesActualAndDiffImages() throws {
        let root = try makeDirectory()
        let results = root.appendingPathComponent("r")
        _ = try GoldenStore(directory: root.appendingPathComponent("g"), resultsDirectory: results, updateMode: true)
            .verify(image(10), named: "scene")
        let store = GoldenStore(
            directory: root.appendingPathComponent("g"), resultsDirectory: results, updateMode: false)
        let outcome = try store.verify(image(200), named: "scene", tolerance: .exact)
        guard case .mismatch(let diff, let actual, let diffURL) = outcome else { Issue.record("expected .mismatch"); return }
        #expect(diff.differingPixels == 64)
        #expect(FileManager.default.fileExists(atPath: actual.path))
        #expect(FileManager.default.fileExists(atPath: diffURL.path))
        #expect(try RGBAImage(pngData: Data(contentsOf: actual)) == image(200))
    }

    @Test func toleranceAllowsSmallDrift() throws {
        let root = try makeDirectory()
        let results = root.appendingPathComponent("r")
        _ = try GoldenStore(directory: root.appendingPathComponent("g"), resultsDirectory: results, updateMode: true)
            .verify(image(100), named: "scene")
        let store = GoldenStore(directory: root.appendingPathComponent("g"), resultsDirectory: results, updateMode: false)
        #expect(try store.verify(image(102), named: "scene", tolerance: .gpu).isSuccess)
        #expect(try !store.verify(image(110), named: "scene", tolerance: .gpu).isSuccess)
    }

    @Test func differentSizeIsAMismatch() throws {
        let root = try makeDirectory()
        _ = try GoldenStore(directory: root.appendingPathComponent("g"), updateMode: true).verify(image(1), named: "scene")
        let store = GoldenStore(
            directory: root.appendingPathComponent("g"), resultsDirectory: root.appendingPathComponent("r"), updateMode: false)
        let outcome = try store.verify(RGBAImage(width: 4, height: 4), named: "scene")
        #expect(!outcome.isSuccess)
    }

    @Test func resultsDirectoryCanBeSetByEnvironment() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("target-\(UUID().uuidString)").path
        setenv("FORGE_GOLDEN_RESULTS", path, 1)
        defer { unsetenv("FORGE_GOLDEN_RESULTS") }
        let store = GoldenStore(directory: FileManager.default.temporaryDirectory, updateMode: false)
        #expect(store.resultsDirectory.path == path)
        let explicit = GoldenStore(
            directory: FileManager.default.temporaryDirectory, resultsDirectory: URL(fileURLWithPath: "/x"), updateMode: false)
        #expect(explicit.resultsDirectory.path == "/x")   // the explicit argument wins
    }

    @Test(arguments: ["", "../escape", "a/b", ".hidden", "with space", "ç"])
    func unsafeNamesAreRejected(name: String) {
        let store = GoldenStore(directory: FileManager.default.temporaryDirectory, updateMode: false)
        #expect(throws: GoldenStore.StoreError.self) { _ = try store.url(for: name) }
    }
}
