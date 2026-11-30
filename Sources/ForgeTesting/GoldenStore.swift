// Copyright © 2026 Luan Aiezza.

import Foundation

/// A folder of golden reference images with comparison and controlled updating.
///
/// - `verify` compares the image with `<name>.png` in the golden folder.
/// - A missing golden yields `.missing` (a failure); it is never created implicitly, since on CI that
///   would make the test pass without checking anything.
/// - To create or update on purpose, run with `FORGE_UPDATE_GOLDEN=1` (result `.updated`); review and
///   commit the file.
/// - On mismatch, `<name>.actual.png` and `<name>.diff.png` are written to `resultsDirectory`
///   (default: `$FORGE_GOLDEN_RESULTS`, else `forge-golden-results` in the temp directory).
public struct GoldenStore: Sendable {
    public enum Outcome: Equatable, Sendable {
        case matched(ImageDiff)
        case updated
        case missing(URL)
        case mismatch(ImageDiff, actual: URL, diff: URL)

        public var isSuccess: Bool {
            switch self {
            case .matched, .updated: true
            case .missing, .mismatch: false
            }
        }
    }

    public enum StoreError: Error, CustomStringConvertible {
        case invalidName(String)
        public var description: String {
            switch self {
            case .invalidName(let name): "invalid golden name: \"\(name)\" (use letters, digits, '.', '_' and '-')"
            }
        }
    }

    public let directory: URL
    public let resultsDirectory: URL
    public let updateMode: Bool

    public init(directory: URL, resultsDirectory: URL? = nil, updateMode: Bool? = nil) {
        self.directory = directory
        let environment = ProcessInfo.processInfo.environment
        self.resultsDirectory = resultsDirectory
            ?? environment["FORGE_GOLDEN_RESULTS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("forge-golden-results", isDirectory: true)
        self.updateMode = updateMode ?? (ProcessInfo.processInfo.environment["FORGE_UPDATE_GOLDEN"] == "1")
    }

    /// The `Goldens/` folder next to the calling test file.
    public static func besideTestFile(_ filePath: StaticString = #filePath, folder: String = "Goldens") -> GoldenStore {
        let testFile = URL(fileURLWithPath: "\(filePath)")
        return GoldenStore(directory: testFile.deletingLastPathComponent().appendingPathComponent(folder, isDirectory: true))
    }

    public func url(for name: String) throws -> URL {
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }),
              !name.hasPrefix(".")
        else { throw StoreError.invalidName(name) }
        return directory.appendingPathComponent("\(name).png")
    }

    public func verify(_ image: RGBAImage, named name: String, tolerance: ImageTolerance = .gpu) throws -> Outcome {
        let file = try url(for: name)
        let fm = FileManager.default

        if updateMode {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try image.pngData().write(to: file, options: .atomic)
            return .updated
        }
        guard fm.fileExists(atPath: file.path) else { return .missing(file) }

        let expected = try RGBAImage(pngData: Data(contentsOf: file))
        let diff = ImageComparison.compare(image, expected, tolerance: tolerance)
        if diff.passes { return .matched(diff) }

        try fm.createDirectory(at: resultsDirectory, withIntermediateDirectories: true)
        let actualURL = resultsDirectory.appendingPathComponent("\(name).actual.png")
        let diffURL = resultsDirectory.appendingPathComponent("\(name).diff.png")
        try image.pngData().write(to: actualURL, options: .atomic)
        if diff.sizesMatch {
            try ImageComparison.visualDiff(image, expected, tolerance: tolerance).pngData().write(to: diffURL, options: .atomic)
        }
        return .mismatch(diff, actual: actualURL, diff: diffURL)
    }
}

extension GoldenStore.Outcome: CustomStringConvertible {
    public var description: String {
        switch self {
        case .matched(let diff): "matches the golden (\(diff))"
        case .updated: "golden updated"
        case .missing(let url):
            "missing golden: \(url.path). Run with FORGE_UPDATE_GOLDEN=1, review the image and commit it."
        case .mismatch(let diff, let actual, let diffURL):
            "differs from the golden: \(diff). See \(actual.path) and \(diffURL.path)"
        }
    }
}
