// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene
import ForgeSKS
#if canImport(SpriteKit)
import ForgeSKSExport
#endif

// Command-line tools. No external argument-parsing dependency: the CLI must build offline.

let usage = """
forge — Forge command-line tools

usage:
  forge export-schema [--out <file>]
      Writes the component schema (.forge/schema.json).
  forge validate <file.forge.json> [--strict] [--format text|json] [--root <folder>]
      Validates the scene: structure, hierarchy, field types, references and assets.
      Exit 0 = no errors; 1 = errors found; 2 = could not read.
  forge fmt <file.forge.json>... [--check] [--write]
      Rewrites in canonical format (without --write it prints; --check exits 1 if it would change).
  forge convert <input> [--out <file>] [--report <file|->] [--format text|json]
      Converts between .sks (SpriteKit) and .forge.json, and imports Tiled maps (.tmj) and Aseprite JSON exports (.json). The direction is chosen by the input extension.
      The report says what was converted, what produced a warning and what was ignored.
  forge atlas <folder> --out <name> [--padding 1] [--max-size 4096]
      Packs the folder's PNG/JPEG files into <name>.png and <name>.atlas.json (straight alpha, extruded gutter).
  forge import <project-root>
      Creates/updates the `.forgeimport` sidecar files (UID, parameters), reimports what changed and cleans the cache.
  forge version
"""

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func option(_ name: String, in args: inout [String]) -> String? {
    guard let i = args.firstIndex(of: name) else { return nil }
    guard i + 1 < args.count else { fail("missing value for \(name)") }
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
    print("forge — format \(SceneFormat.currentVersion)")

case "export-schema":
    let out = option("--out", in: &args)
    let text = JSONWriter(policy: .hybridCount(["default", "cases"], maxScalars: 4)).text(registry.exportSchema())
    if let out {
        do {
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: out).deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(toFile: out, atomically: true, encoding: .utf8)
        } catch { fail("could not write \(out): \(error.localizedDescription)") }
    } else {
        print(text, terminator: "")
    }

case "validate":
    let strict = flag("--strict", in: &args)
    let format = option("--format", in: &args) ?? "text"
    let root = option("--root", in: &args)
    guard args.count == 1 else { fail("usage: forge validate <file> [--strict] [--format text|json] [--root <folder>]") }
    guard ["text", "json"].contains(format) else { fail("--format must be text or json") }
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
        print("\(errors) error(s), \(diagnostics.filter { $0.severity == .warning }.count) warning(s)")
    }
    exit(diagnostics.contains { $0.severity == .error } ? 1 : 0)

case "fmt":
    let check = flag("--check", in: &args)
    let write = flag("--write", in: &args)
    guard !args.isEmpty else { fail("usage: forge fmt <file>... [--check] [--write]") }
    var wouldChange = false
    for path in args {
        let url = URL(fileURLWithPath: path)
        let scene = loadScene(path)
        let canonical = scene.write(registry: registry)
        let current = (try? Data(contentsOf: url)).map { Array($0) } ?? []
        if canonical != current {
            wouldChange = true
            if check { print("\(path): would be reformatted") }
            if write { do { try Data(canonical).write(to: url, options: .atomic) } catch { fail("could not write \(path): \(error.localizedDescription)") } }
        }
        if !check && !write { FileHandle.standardOutput.write(Data(canonical)) }
    }
    if check && wouldChange { exit(1) }

case "convert":
    let outPath = option("--out", in: &args)
    let reportPath = option("--report", in: &args)
    let format = option("--format", in: &args) ?? "text"
    guard args.count == 1, ["text", "json"].contains(format) else { fail("usage: forge convert <input> [--out <file>] [--report <file|->] [--format text|json]") }
    let input = URL(fileURLWithPath: args[0])
    let report: ConversionReport
    if input.pathExtension == "sks" {
        let result: SKSImportResult
        do { result = try SKSImporter.importScene(contentsOf: input) } catch { fail("\(args[0]): \(error)") }
        let outURL = URL(fileURLWithPath: outPath ?? input.deletingPathExtension().appendingPathExtension("forge.json").path)
        do { try Data(result.scene.write(registry: registry)).write(to: outURL, options: .atomic) } catch { fail("could not write \(outURL.path): \(error.localizedDescription)") }
        report = result.report
        FileHandle.standardError.write(Data("wrote \(outURL.path)\n".utf8))
    } else if input.pathExtension == "tmj" {
        // Tiled map to Forge scene; external tilesets (.tsj) are read from the same folder.
        let dir = input.deletingLastPathComponent()
        let result: TiledImporter.Result
        do {
            let data = try Data(contentsOf: input)
            result = try TiledImporter.convert(Array(data), name: input.deletingPathExtension().lastPathComponent) { src in
                (try? Data(contentsOf: dir.appendingPathComponent(src))).map { Array($0) }
            }
        } catch { fail("\(args[0]): \(error)") }
        let outURL = URL(fileURLWithPath: outPath ?? input.deletingPathExtension().appendingPathExtension("forge.json").path)
        do { try Data(result.scene.write(registry: registry)).write(to: outURL, options: .atomic) } catch { fail("could not write \(outURL.path): \(error.localizedDescription)") }
        var r = ConversionReport()
        for d in result.diagnostics { r.add(d.severity == .error ? .ignored : .warning, d.path, "Tiled", d.message) }
        r.add(.converted, input.lastPathComponent, "Tiled", "node: map with \(result.scene.entities.count) entity(ies)", isNode: true)
        report = r
        FileHandle.standardError.write(Data("wrote \(outURL.path)\n".utf8))
    } else if input.pathExtension == "json" && !input.lastPathComponent.hasSuffix(".forge.json") {
        // Aseprite JSON export to a spriteFrames resource.
        let result: AsepriteImporter.Result
        do { result = try AsepriteImporter.convert(Array(try Data(contentsOf: input))) } catch { fail("\(args[0]): \(error)") }
        let base = input.deletingPathExtension().path
        let outURL = URL(fileURLWithPath: outPath ?? base + ".frames.forge.json")
        do { try Data(result.frames.write()).write(to: outURL, options: .atomic) } catch { fail("could not write \(outURL.path): \(error.localizedDescription)") }
        var r = ConversionReport()
        for d in result.diagnostics { r.add(.warning, d.path, "Aseprite", d.message) }
        r.add(.converted, input.lastPathComponent, "Aseprite", "node: \(result.frames.frames.count) frame(s), \(result.frames.animations.count) animation(s)", isNode: true)
        report = r
        FileHandle.standardError.write(Data("wrote \(outURL.path)\n".utf8))
    } else if input.lastPathComponent.hasSuffix(".forge.json") {
        #if canImport(SpriteKit)
        let scene = loadScene(args[0])
        let outURL = URL(fileURLWithPath: outPath ?? input.deletingPathExtension().deletingPathExtension().appendingPathExtension("sks").path)
        do { report = try SKSExporter.export(scene, to: outURL, registry: registry) } catch { fail("could not export: \(error.localizedDescription)") }
        FileHandle.standardError.write(Data("wrote \(outURL.path)\n".utf8))
        #else
        fail("exporting to .sks requires SpriteKit (macOS only)")
        #endif
    } else {
        fail("unrecognized extension: use .sks, .tmj, .json (Aseprite) or .forge.json")
    }
    let rendered = format == "json" ? JSONWriter(policy: .hybridCount([], maxScalars: 4)).text(report.json) : report.text
    if reportPath == "-" || reportPath == nil {
        print(rendered, terminator: "")
    } else if let p = reportPath {
        do { try rendered.write(toFile: p, atomically: true, encoding: .utf8) } catch { fail("could not write \(p): \(error.localizedDescription)") }
    }

case "atlas":
    #if canImport(ImageIO)
    let outName = option("--out", in: &args)
    let padding = Int(option("--padding", in: &args) ?? "1") ?? 1
    let maxSize = Int(option("--max-size", in: &args) ?? "4096") ?? 4096
    guard args.count == 1, let outName else { fail("usage: forge atlas <folder> --out <name> [--padding 1] [--max-size 4096]") }
    do {
        try AtlasCommand.run(folder: URL(fileURLWithPath: args[0]), out: URL(fileURLWithPath: outName), padding: padding, maxSize: maxSize)
    } catch let e as AtlasPacker.PackError {
        fail("atlas: \(e)")
    } catch {
        fail("atlas: \(error.localizedDescription)")
    }
    #else
    fail("forge atlas requires ImageIO (Apple platforms only)")
    #endif

case "import":
    guard args.count == 1 else { fail("usage: forge import <project-root>") }
    let importers: [any AssetImporter] = [
        CopyImporter(id: "texture", extensions: ["png", "jpg", "jpeg"], defaultParameters: JSONObject([("filter", .string("nearest"))])),
        CopyImporter(id: "audio", extensions: ["wav", "mp3", "m4a", "caf", "aif", "aiff"]),
    ]
    let db = ImportDatabase(root: URL(fileURLWithPath: args[0]), importers: importers)
    do {
        let r = try db.scan()
        for d in r.diagnostics { print(d) }
        print("\(r.imported.count) imported, \(r.upToDate.count) up to date, \(r.newUIDs.count) new UID(s), \(r.removedOrphans.count) orphan artifact(s) removed")
        exit(r.diagnostics.contains { $0.severity == .error } ? 1 : 0)
    } catch { fail("import: \(error)") }

case "help", "--help", "-h":
    print(usage)

default:
    fail("unknown command: \(command)\n\n\(usage)")
}
