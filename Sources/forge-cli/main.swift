// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene
import ForgeSKS
#if canImport(SpriteKit)
import ForgeSKSExport
#endif

// forge — ferramentas de linha de comando (Fase 1.10).
// Sem dependências externas de argumentos: o CLI precisa compilar offline.

let usage = """
forge — ferramentas do Forge

uso:
  forge export-schema [--out <arquivo>]
      Escreve o schema dos componentes (.forge/schema.json, ADR 0011).
  forge validate <arquivo.forge.json> [--strict] [--format text|json] [--root <pasta>]
      Valida a cena: estrutura, hierarquia, tipos dos campos, referências e assets.
      Saída 0 = sem erros; 1 = há erros; 2 = não conseguiu ler.
  forge fmt <arquivo.forge.json>... [--check] [--write]
      Reescreve no formato canônico (sem --write imprime; --check sai com 1 se mudaria).
  forge convert <entrada> [--out <arquivo>] [--report <arquivo|->] [--format text|json]
      Converte entre .sks (SpriteKit) e .forge.json, e importa mapas do Tiled (.tmj) e a exportação JSON do Aseprite (.json). O sentido vem da extensão de entrada.
      O relatório diz o que foi convertido, o que gerou aviso e o que foi ignorado.
  forge atlas <pasta> --out <nome> [--padding 1] [--max-size 4096]
      Empacota os PNG/JPEG da pasta em <nome>.png e <nome>.atlas.json (alfa reto, gutter com extrusão).
  forge import <raiz-do-projeto>
      Cria/atualiza os arquivos laterais `.forgeimport` (UID, parâmetros), reimporta o que mudou e limpa o cache.
  forge version
"""

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func option(_ name: String, in args: inout [String]) -> String? {
    guard let i = args.firstIndex(of: name) else { return nil }
    guard i + 1 < args.count else { fail("faltou o valor de \(name)") }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

func flag(_ name: String, in args: inout [String]) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

func loadScene(_ path: String) -> SceneFile {
    do { return try SceneFile.read(contentsOf: URL(fileURLWithPath: path)) } catch let e as SceneError { fail("\(path): \(e)") } catch { fail("\(path): \(error.localizedDescription)") }
}

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { print(usage); exit(0) }
args.removeFirst()
let registry = ComponentRegistry.standard()

switch command {
case "version", "--version":
    print("forge — formato \(SceneFormat.currentVersion)")

case "export-schema":
    let out = option("--out", in: &args)
    let text = JSONWriter(policy: .hybridCount(["default", "cases"], maxScalars: 4)).text(registry.exportSchema())
    if let out {
        do {
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: out).deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(toFile: out, atomically: true, encoding: .utf8)
        } catch { fail("não consegui gravar \(out): \(error.localizedDescription)") }
    } else {
        print(text, terminator: "")
    }

case "validate":
    let strict = flag("--strict", in: &args)
    let format = option("--format", in: &args) ?? "text"
    let root = option("--root", in: &args)
    guard args.count == 1 else { fail("uso: forge validate <arquivo> [--strict] [--format text|json] [--root <pasta>]") }
    guard ["text", "json"].contains(format) else { fail("--format precisa ser text ou json") }
    let scene = loadScene(args[0])
    var diagnostics = SceneValidator(registry: registry, strict: strict).validate(scene)
    if let root {
        diagnostics += AssetResolver(root: URL(fileURLWithPath: root), mode: strict ? .strict : .tolerant).check(scene, registry: registry)
    }
    if format == "json" {
        let items = diagnostics.map { d in JSONValue.object(JSONObject([("severity", .string(d.severity.rawValue)), ("path", .string(d.path)), ("message", .string(d.message))])) }
        print(JSONWriter(policy: .hybridCount([], maxScalars: 4)).text(.array(items)), terminator: "")
    } else {
        for d in diagnostics { print(d) }
        let errors = diagnostics.filter { $0.severity == .error }.count
        print("\(errors) erro(s), \(diagnostics.filter { $0.severity == .warning }.count) aviso(s)")
    }
    exit(diagnostics.contains { $0.severity == .error } ? 1 : 0)

case "fmt":
    let check = flag("--check", in: &args)
    let write = flag("--write", in: &args)
    guard !args.isEmpty else { fail("uso: forge fmt <arquivo>... [--check] [--write]") }
    var wouldChange = false
    for path in args {
        let url = URL(fileURLWithPath: path)
        let scene = loadScene(path)
        let canonical = scene.write(registry: registry)
        let current = (try? Data(contentsOf: url)).map { Array($0) } ?? []
        if canonical != current {
            wouldChange = true
            if check { print("\(path): seria reformatado") }
            if write { do { try Data(canonical).write(to: url, options: .atomic) } catch { fail("não consegui gravar \(path): \(error.localizedDescription)") } }
        }
        if !check && !write { FileHandle.standardOutput.write(Data(canonical)) }
    }
    if check && wouldChange { exit(1) }

case "convert":
    let outPath = option("--out", in: &args)
    let reportPath = option("--report", in: &args)
    let format = option("--format", in: &args) ?? "text"
    guard args.count == 1, ["text", "json"].contains(format) else { fail("uso: forge convert <entrada> [--out <arquivo>] [--report <arquivo|->] [--format text|json]") }
    let input = URL(fileURLWithPath: args[0])
    let report: ConversionReport
    if input.pathExtension == "sks" {
        let result: SKSImportResult
        do { result = try SKSImporter.importScene(contentsOf: input) } catch { fail("\(args[0]): \(error)") }
        let outURL = URL(fileURLWithPath: outPath ?? input.deletingPathExtension().appendingPathExtension("forge.json").path)
        do { try Data(result.scene.write(registry: registry)).write(to: outURL, options: .atomic) } catch { fail("não consegui gravar \(outURL.path): \(error.localizedDescription)") }
        report = result.report
        FileHandle.standardError.write(Data("gravado \(outURL.path)\n".utf8))
    } else if input.pathExtension == "tmj" {
        // mapa do Tiled → cena Forge; tilesets externos (.tsj) são lidos da mesma pasta
        let dir = input.deletingLastPathComponent()
        let result: TiledImporter.Result
        do {
            let data = try Data(contentsOf: input)
            result = try TiledImporter.convert(Array(data), name: input.deletingPathExtension().lastPathComponent) { src in
                (try? Data(contentsOf: dir.appendingPathComponent(src))).map { Array($0) }
            }
        } catch { fail("\(args[0]): \(error)") }
        let outURL = URL(fileURLWithPath: outPath ?? input.deletingPathExtension().appendingPathExtension("forge.json").path)
        do { try Data(result.scene.write(registry: registry)).write(to: outURL, options: .atomic) } catch { fail("não consegui gravar \(outURL.path): \(error.localizedDescription)") }
        var r = ConversionReport()
        for d in result.diagnostics { r.add(d.severity == .error ? .ignored : .warning, d.path, "Tiled", d.message) }
        r.add(.converted, input.lastPathComponent, "Tiled", "nó: mapa com \(result.scene.entities.count) entidade(s)", isNode: true)
        report = r
        FileHandle.standardError.write(Data("gravado \(outURL.path)\n".utf8))
    } else if input.pathExtension == "json" && !input.lastPathComponent.hasSuffix(".forge.json") {
        // exportação JSON do Aseprite → recurso spriteFrames
        let result: AsepriteImporter.Result
        do { result = try AsepriteImporter.convert(Array(try Data(contentsOf: input))) } catch { fail("\(args[0]): \(error)") }
        let base = input.deletingPathExtension().path
        let outURL = URL(fileURLWithPath: outPath ?? base + ".frames.forge.json")
        do { try Data(result.frames.write()).write(to: outURL, options: .atomic) } catch { fail("não consegui gravar \(outURL.path): \(error.localizedDescription)") }
        var r = ConversionReport()
        for d in result.diagnostics { r.add(.warning, d.path, "Aseprite", d.message) }
        r.add(.converted, input.lastPathComponent, "Aseprite", "nó: \(result.frames.frames.count) quadro(s), \(result.frames.animations.count) animação(ões)", isNode: true)
        report = r
        FileHandle.standardError.write(Data("gravado \(outURL.path)\n".utf8))
    } else if input.lastPathComponent.hasSuffix(".forge.json") {
        #if canImport(SpriteKit)
        let scene = loadScene(args[0])
        let outURL = URL(fileURLWithPath: outPath ?? input.deletingPathExtension().deletingPathExtension().appendingPathExtension("sks").path)
        do { report = try SKSExporter.export(scene, to: outURL, registry: registry) } catch { fail("não consegui exportar: \(error.localizedDescription)") }
        FileHandle.standardError.write(Data("gravado \(outURL.path)\n".utf8))
        #else
        fail("exportar para .sks exige o SpriteKit (só macOS)")
        #endif
    } else {
        fail("extensão não reconhecida: use .sks, .tmj, .json (Aseprite) ou .forge.json")
    }
    let rendered = format == "json" ? JSONWriter(policy: .hybridCount([], maxScalars: 4)).text(report.json) : report.text
    if reportPath == "-" || reportPath == nil {
        print(rendered, terminator: "")
    } else if let p = reportPath {
        do { try rendered.write(toFile: p, atomically: true, encoding: .utf8) } catch { fail("não consegui gravar \(p): \(error.localizedDescription)") }
    }

case "atlas":
    #if canImport(ImageIO)
    let outName = option("--out", in: &args)
    let padding = Int(option("--padding", in: &args) ?? "1") ?? 1
    let maxSize = Int(option("--max-size", in: &args) ?? "4096") ?? 4096
    guard args.count == 1, let outName else { fail("uso: forge atlas <pasta> --out <nome> [--padding 1] [--max-size 4096]") }
    do {
        try AtlasCommand.run(folder: URL(fileURLWithPath: args[0]), out: URL(fileURLWithPath: outName), padding: padding, maxSize: maxSize)
    } catch let e as AtlasPacker.PackError {
        fail("atlas: \(e)")
    } catch {
        fail("atlas: \(error.localizedDescription)")
    }
    #else
    fail("forge atlas exige ImageIO (só plataformas Apple)")
    #endif

case "import":
    guard args.count == 1 else { fail("uso: forge import <raiz-do-projeto>") }
    let importers: [any AssetImporter] = [
        CopyImporter(id: "texture", extensions: ["png", "jpg", "jpeg"], defaultParameters: JSONObject([("filter", .string("nearest"))])),
        CopyImporter(id: "audio", extensions: ["wav", "mp3", "m4a", "caf", "aif", "aiff"]),
    ]
    let db = ImportDatabase(root: URL(fileURLWithPath: args[0]), importers: importers)
    do {
        let r = try db.scan()
        for d in r.diagnostics { print(d) }
        print("\(r.imported.count) importado(s), \(r.upToDate.count) em dia, \(r.newUIDs.count) UID(s) novo(s), \(r.removedOrphans.count) artefato(s) órfão(s) removido(s)")
        exit(r.diagnostics.contains { $0.severity == .error } ? 1 : 0)
    } catch { fail("import: \(error)") }

case "help", "--help", "-h":
    print(usage)

default:
    fail("comando desconhecido: \(command)\n\n\(usage)")
}
