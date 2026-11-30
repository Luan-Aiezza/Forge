// Copyright © 2026 Luan Aiezza.

import CryptoKit
import Foundation
import ForgeJSON

/// Importador de um tipo de asset (3.4b). Recebe o arquivo-fonte e os parâmetros do arquivo lateral e produz o artefato
/// derivado em `outputDirectory`. `version` entra no hash: mudar o importador reimporta tudo daquele tipo.
public protocol AssetImporter: Sendable {
    var id: String { get }
    var version: Int { get }
    var extensions: Set<String> { get }
    /// Parâmetros padrão gravados no arquivo lateral na primeira importação.
    var defaultParameters: JSONObject { get }
    /// Devolve o nome do artefato gerado dentro de `outputDirectory`.
    func run(source: URL, parameters: JSONObject, outputDirectory: URL) throws -> String
}

/// Importador mínimo: valida que o arquivo existe e não está vazio e o copia (texturas e áudio entram como são; os
/// importadores que transformam — atlas, Aseprite, Tiled — implementam o mesmo protocolo).
public struct CopyImporter: AssetImporter {
    public var id: String
    public var version = 1
    public var extensions: Set<String>
    public var defaultParameters = JSONObject()
    public init(id: String, extensions: Set<String>, defaultParameters: JSONObject = JSONObject()) {
        self.id = id; self.extensions = extensions; self.defaultParameters = defaultParameters
    }
    public func run(source: URL, parameters: JSONObject, outputDirectory: URL) throws -> String {
        let data = try Data(contentsOf: source)
        guard !data.isEmpty else { throw ImportError.emptySource(source.lastPathComponent) }
        let name = source.lastPathComponent
        try data.write(to: outputDirectory.appendingPathComponent(name), options: .atomic)
        return name
    }
}

public enum ImportError: Error, Equatable {
    case emptySource(String), unreadableSidecar(String, String)
}

/// Conteúdo de `hero.png.forgeimport` (ADR 0001): onde o UID mora para assets importados.
public struct ImportRecord: Equatable, Sendable {
    public var uid: String
    public var importer: String
    public var importerVersion: Int
    public var parameters: JSONObject
    /// Hash do fonte + parâmetros + versão do importador na última importação bem-sucedida.
    public var lastHash: String?

    var json: JSONValue {
        var o = JSONObject([("kind", .string("import")), ("version", .int(1)), ("uid", .string(uid)), ("importer", .string(importer)),
                            ("importerVersion", .int(Int64(importerVersion))), ("parameters", .object(parameters))])
        if let lastHash { o["lastHash"] = .string(lastHash) }
        return .object(o)
    }

    init?(json: JSONValue) {
        guard case .object(let o) = json, case .string("import")? = o["kind"], case .string(let uid)? = o["uid"], AssetRef.isValidUID(uid),
              case .string(let imp)? = o["importer"], case .number(let v)? = o["importerVersion"], let ver = v.int64.flatMap({ Int(exactly: $0) }) else { return nil }
        self.uid = uid; importer = imp; importerVersion = ver
        if case .object(let p)? = o["parameters"] { parameters = p } else { parameters = JSONObject() }
        if case .string(let h)? = o["lastHash"] { lastHash = h }
    }

    init(uid: String, importer: String, importerVersion: Int, parameters: JSONObject, lastHash: String? = nil) {
        self.uid = uid; self.importer = importer; self.importerVersion = importerVersion; self.parameters = parameters; self.lastHash = lastHash
    }
}

/// Varre a raiz do projeto, mantém os arquivos laterais e o cache derivado (`.forge/cache`, fora do git).
public final class ImportDatabase {
    public struct Report: Equatable {
        public var imported: [String] = []
        public var upToDate: [String] = []
        public var newUIDs: [String] = []
        public var diagnostics: [Diagnostic] = []
        public var removedOrphans: [String] = []
    }

    public let root: URL
    public private(set) var importers: [String: any AssetImporter] = [:]
    /// UID → caminho relativo. Cache derivado, reconstruído a cada varredura.
    public private(set) var uidIndex: [String: String] = [:]

    public var cacheDirectory: URL { root.appendingPathComponent(".forge/cache") }

    public init(root: URL, importers: [any AssetImporter]) {
        self.root = root.resolvingSymlinksInPath()   // /var → /private/var: os caminhos relativos dependem de uma raiz canônica
        for i in importers { self.importers[i.id] = i }
    }

    public static func makeUID() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return "uid://" + String((0..<10).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
    }

    private func importer(forExtension ext: String) -> (any AssetImporter)? { importers.values.sorted { $0.id < $1.id }.first { $0.extensions.contains(ext) } }

    static func hash(_ data: Data, _ record: ImportRecord) -> String {
        var h = SHA256()
        h.update(data: data)
        h.update(data: Data(JSONWriter.write(.object(record.parameters), policy: .never)))
        h.update(data: Data("\(record.importer)@\(record.importerVersion)".utf8))
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Varre, cria/atualiza arquivos laterais, resolve UID duplicado (cópia de arquivo), reimporta o que mudou
    /// e apaga artefatos órfãos. Idempotente: uma segunda chamada sem mudanças não importa nada.
    @discardableResult
    public func scan() throws -> Report {
        var report = Report()
        var seen: [String: String] = [:]   // uid → caminho
        let files = try sources().sorted { $0.path < $1.path }
        var liveArtifacts: Set<String> = []
        for file in files {
            let rel = String(file.path.dropFirst(root.path.count + 1))
            guard let imp = importer(forExtension: file.pathExtension.lowercased()) else { continue }
            let sidecar = file.appendingPathExtension("forgeimport")
            var record: ImportRecord
            if let existing = try? readSidecar(sidecar) {
                record = existing
            } else {
                if FileManager.default.fileExists(atPath: sidecar.path) {
                    report.diagnostics.append(.init(.warning, rel, "arquivo lateral ilegível: recriado (o UID antigo se perde)"))
                }
                record = ImportRecord(uid: Self.makeUID(), importer: imp.id, importerVersion: imp.version, parameters: imp.defaultParameters)
                report.newUIDs.append(rel)
            }
            if let other = seen[record.uid] {   // arquivo copiado junto com o `.forgeimport`: sorteia outro UID
                report.diagnostics.append(.init(.warning, rel, "UID duplicado de \"\(other)\": novo UID sorteado"))
                record.uid = Self.makeUID(); record.lastHash = nil
                report.newUIDs.append(rel)
            }
            seen[record.uid] = rel
            record.importer = imp.id; record.importerVersion = imp.version
            let data = try Data(contentsOf: file)
            let hash = Self.hash(data, record)
            let outDir = cacheDirectory.appendingPathComponent(String(hash.prefix(2))).appendingPathComponent(hash)
            liveArtifacts.insert(hash)
            if record.lastHash == hash, FileManager.default.fileExists(atPath: outDir.path) {
                report.upToDate.append(rel)
            } else {
                try? FileManager.default.removeItem(at: outDir)
                try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                do {
                    _ = try imp.run(source: file, parameters: record.parameters, outputDirectory: outDir)
                    record.lastHash = hash
                    report.imported.append(rel)
                } catch {
                    record.lastHash = nil
                    report.diagnostics.append(.init(.error, rel, "falha ao importar: \(error)"))
                }
            }
            try writeSidecar(record, to: sidecar)
        }
        uidIndex = Dictionary(uniqueKeysWithValues: seen.map { ($0.key, $0.value) })
        report.removedOrphans = removeOrphans(keeping: liveArtifacts)
        return report
    }

    public func artifactDirectory(forPath rel: String) -> URL? {
        let file = root.appendingPathComponent(rel)
        guard let r = try? readSidecar(file.appendingPathExtension("forgeimport")), let h = r.lastHash else { return nil }
        let dir = cacheDirectory.appendingPathComponent(String(h.prefix(2))).appendingPathComponent(h)
        return FileManager.default.fileExists(atPath: dir.path) ? dir : nil
    }

    // MARK: arquivos

    private func sources() throws -> [URL] {
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return [] }
        var out: [URL] = []
        for case let url as URL in e where url.pathExtension != "forgeimport" && !url.path.contains("/.forge/") {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { out.append(url.resolvingSymlinksInPath()) }
        }
        return out
    }

    func readSidecar(_ url: URL) throws -> ImportRecord {
        let data = try Data(contentsOf: url)
        guard let json = try? JSONParser.parse(Array(data)), let r = ImportRecord(json: json) else { throw ImportError.unreadableSidecar(url.lastPathComponent, "formato inválido") }
        return r
    }

    private func writeSidecar(_ r: ImportRecord, to url: URL) throws {
        try Data(JSONWriter.write(r.json)).write(to: url, options: .atomic)
    }

    private func removeOrphans(keeping live: Set<String>) -> [String] {
        var removed: [String] = []
        guard let shards = try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) else { return [] }
        for shard in shards {
            for item in (try? FileManager.default.contentsOfDirectory(at: shard, includingPropertiesForKeys: nil)) ?? [] where !live.contains(item.lastPathComponent) {
                try? FileManager.default.removeItem(at: item); removed.append(item.lastPathComponent)
            }
        }
        return removed
    }
}
