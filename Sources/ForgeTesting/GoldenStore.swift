// Copyright © 2026 Luan Aiezza.

import Foundation

/// Pasta de imagens de referência (golden) com comparação e atualização controlada.
///
/// **Fluxo:**
/// - `verify` compara a imagem com `<nome>.png` da pasta de referências.
/// - Se a referência **não existe**, o resultado é `.missing` (falha). Nunca cria sozinho: no CI isso
///   faria o teste passar sem checar nada.
/// - Para criar ou atualizar de propósito, rode com `FORGE_UPDATE_GOLDEN=1`; o resultado é `.updated`
///   e o arquivo deve ser revisado e commitado.
/// - Em falha, grava `<nome>.actual.png` e `<nome>.diff.png` em `resultsDirectory` para inspeção
///   (padrão: `$FORGE_GOLDEN_RESULTS`, ou `forge-golden-results` na pasta temporária).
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
            case .invalidName(let name): "nome de golden inválido: \"\(name)\" (use letras, números, '.', '_' e '-')"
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

    /// Pasta `Goldens/` ao lado do arquivo de teste que chama.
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
        case .matched(let diff): "igual à referência (\(diff))"
        case .updated: "referência atualizada"
        case .missing(let url):
            "referência ausente: \(url.path). Rode com FORGE_UPDATE_GOLDEN=1, revise a imagem e faça o commit."
        case .mismatch(let diff, let actual, let diffURL):
            "difere da referência: \(diff). Veja \(actual.path) e \(diffURL.path)"
        }
    }
}
