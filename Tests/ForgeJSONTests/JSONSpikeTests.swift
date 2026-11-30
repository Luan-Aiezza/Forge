// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeJSON

private struct RNG {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}

@Suite struct NumberFormatTests {
    @Test func knownDoubleFormats() {
        let table: [(Double, String)] = [
            (0, "0"), (-0.0, "0"), (1, "1"), (-1, "-1"), (0.1, "0.1"), (0.5, "0.5"), (100, "100"), (1.5, "1.5"),
            (123.456, "123.456"), (0.0001, "0.0001"), (0.00001, "1e-5"), (0.000123, "0.000123"), (0.0000123, "1.23e-5"),
            (1e14, "100000000000000"), (1e15, "1e15"), (999999999999999, "999999999999999"), (1e16, "1e16"), (1.5e16, "1.5e16"),
            (123456789012345680, "1.2345678901234568e17"), (9007199254740992, "9.007199254740992e15"),
            (5e-324, "5e-324"), (Double.greatestFiniteMagnitude, "1.7976931348623157e308"), (-2.5e-7, "-2.5e-7"),
            (3.141592653589793, "3.141592653589793"),
        ]
        for (value, expected) in table { #expect(NumberFormat.canonical(value) == expected, "\(value)") }
    }

    @Test func knownFloatFormatsHaveNoDoubleGarbage() {
        #expect(NumberFormat.canonical(Float(0.1)) == "0.1")
        #expect(NumberFormat.canonical(Float(0.1)) != NumberFormat.canonical(Double(Float(0.1))))
        #expect(NumberFormat.canonical(Double(Float(0.1))) == "0.10000000149011612")
        #expect(NumberFormat.canonical(Float(16777216)) == "16777216")
        #expect(NumberFormat.canonical(Float(3.1415927)) == "3.1415927")   // Float.pi do Swift é o float abaixo: 3.1415925
        #expect(NumberFormat.canonical(Float.leastNonzeroMagnitude) == "1e-45")
        #expect(NumberFormat.canonical(Float.greatestFiniteMagnitude) == "3.4028235e38")
        #expect(NumberFormat.canonical(Float(-0.0)) == "0")
    }

    @Test func nonCanonicalTextIsRewritten() {
        for (text, expected) in [("1.0", "1"), ("-0", "0"), ("-0.0", "0"), ("1E+2", "100"), ("1e2", "100"), ("0.10", "0.1"),
                                 ("10e-1", "1"), ("1.50", "1.5"), ("0e0", "0"), ("7", "7"), ("1e400", "1e400")] {
            #expect(NumberFormat.canonical(text: text) == expected, "\(text)")
        }
    }

    @Test func everySampledFloatRoundTripsBitExactAndIsTheShortest() {
        var rng = RNG(11)
        var checked = 0
        for _ in 0..<150_000 {
            let value = Float(bitPattern: UInt32(truncatingIfNeeded: rng.next()))
            guard value.isFinite, value != 0 else { continue }
            let text = NumberFormat.canonical(value)
            #expect(Float(text) == value, "\(value) → \(text)")
            let ours = NumberFormat.decompose("\(value.magnitude)")
            let oracle = NumberFormat.shortestByBruteForce(value)
            #expect(ours.digits == oracle.digits && ours.point == oracle.point, "\(value): \(ours) × \(oracle)")
            checked += 1
        }
        #expect(checked > 100_000)
    }

    @Test func everySampledDoubleRoundTripsBitExactAndIsTheShortest() {
        var rng = RNG(12)
        var checked = 0
        for _ in 0..<150_000 {
            let value = Double(bitPattern: rng.next())
            guard value.isFinite, value != 0 else { continue }
            let text = NumberFormat.canonical(value)
            #expect(Double(text) == value, "\(value) → \(text)")
            let ours = NumberFormat.decompose("\(value.magnitude)")
            let oracle = NumberFormat.shortestByBruteForce(value)
            #expect(ours.digits == oracle.digits && ours.point == oracle.point, "\(value): \(ours) × \(oracle)")
            checked += 1
        }
        #expect(checked > 100_000)
    }

    @Test func canonicalTextIsAFixedPoint() {
        var rng = RNG(13)
        for _ in 0..<20_000 {
            let value = Double(bitPattern: rng.next())
            guard value.isFinite else { continue }
            let once = NumberFormat.canonical(value)
            #expect(NumberFormat.canonical(text: once) == once)
        }
    }

    @Test func floatTextPassesThroughADoubleParserUnchanged() {
        // Componentes desconhecidos são preservados como texto de double; o texto de um Float não pode mudar.
        var rng = RNG(14)
        for _ in 0..<50_000 {
            let value = Float(bitPattern: UInt32(truncatingIfNeeded: rng.next()))
            guard value.isFinite else { continue }
            let text = NumberFormat.canonical(value)
            #expect(NumberFormat.canonical(text: text) == text, "\(text)")
        }
    }

    @Test func readingAFloatFromTextDiffersFromRoundingThroughDoubleSometimes() {
        // Justifica guardar o texto: Float(texto) ≠ Float(Double(texto)) em casos reais de dupla arredondagem.
        var rng = RNG(15)
        var found: String?
        for _ in 0..<2_000_000 where found == nil {
            let base = Float(bitPattern: UInt32(truncatingIfNeeded: rng.next()))
            guard base.isFinite, base.magnitude > 1e-3, base.magnitude < 1e6 else { continue }
            // Ponto médio entre dois floats vizinhos, com 17 dígitos: o caso clássico de dupla arredondagem.
            let mid = (Double(base) + Double(base.nextUp)) / 2
            let text = String(format: "%.17g", mid)
            if let direct = Float(text), direct != Float(Double(text)!) { found = text }
        }
        #expect(found != nil)
    }
}

@Suite struct JSONParserTests {
    private func error(_ text: String) -> JSONError? {
        do { _ = try JSONParser.parse(text); return nil } catch let e as JSONError { return e } catch { return nil }
    }

    @Test func parsesAllValueKinds() throws {
        let v = try JSONParser.parse(#"{"a": [1, 2.5, "x", true, false, null, {}], "b": {"c": -3}}"#)
        guard case .object(let o) = v, case .array(let a)? = o["a"] else { Issue.record("estrutura"); return }
        #expect(a.count == 7 && a[0] == .number(JSONNumber(text: "1")) && a[1] == .number(JSONNumber(text: "2.5")))
        #expect(o.keys == ["a", "b"])
    }

    @Test func keyOrderIsPreservedNotSorted() throws {
        let v = try JSONParser.parse(#"{"z": 1, "a": 2, "m": 3, "B": 4}"#)
        guard case .object(let o) = v else { return }
        #expect(o.keys == ["z", "a", "m", "B"])
    }

    @Test func bigIntegersAreRejectedAndStringsAreFine() throws {
        #expect(try JSONParser.parse("9007199254740992") == .number(JSONNumber(text: "9007199254740992")))
        #expect(try JSONParser.parse("-9007199254740992") == .number(JSONNumber(text: "-9007199254740992")))
        let e = error("9007199254740993")
        #expect(e?.message.contains("2^53") == true)
        #expect(error("[1, 9223372036854775807]")?.path == "$[1]")
        #expect(error("99999999999999999999") != nil)
        #expect(try JSONParser.parse(#""9223372036854775807""#) == .string("9223372036854775807"))
        // Com ponto ou expoente é double: sem a regra do inteiro.
        #expect(error("1e30") == nil && error("12345678901234567890.0") == nil)
    }

    @Test func nonFiniteAndOverflowingNumbersAreRejected() {
        for bad in ["NaN", "Infinity", "-Infinity", "nan", "inf", "1e999", "-1e999"] { #expect(error(bad) != nil, "\(bad)") }
    }

    @Test func negativeZeroIsAcceptedAndReadsAsZero() throws {
        let v = try JSONParser.parse("-0")
        guard case .number(let n) = v else { return }
        #expect(n.int64 == 0 && n.double == 0)
    }

    @Test(arguments: [
        ("", "fim inesperado"), ("[1,]", "caractere inesperado"), ("{\"a\":1,}", "esperava chave"), ("[1 2]", "esperava ','"),
        ("01", "zero à esquerda"), ("1.", "faltam dígitos"), ("1e", "faltam dígitos"), (".5", "caractere inesperado"),
        ("+1", "caractere inesperado"), ("\"abc", "string sem fechar"), ("[1] x", "conteúdo depois"),
        ("// c\n1", "caractere inesperado"), ("{'a':1}", "esperava chave"), ("\"\\x\"", "escape inválido"),
        ("\"\\ud800\"", "substituto alto"), ("\"\\udc00\"", "substituto baixo"),
        ("\"\\u12\"", "incompleto"), ("\"\\u12zz\"", "hexadecimal"),
        ("tru", "esperava true"), ("{\"a\" 1}", "esperava ':'"), ("\"a\nb\"", "controle"), ("\"a\tb\"", "controle"),
    ])
    func rejectsMalformedInput(input: String, fragment: String) {
        let e = error(input)
        #expect(e != nil && e!.message.contains(fragment), "\(input.debugDescription): \(String(describing: e))")
    }

    @Test func bomAndInvalidUTF8AreRejected() {
        #expect((try? JSONParser.parse([0xEF, 0xBB, 0xBF, 0x31])) == nil)
        #expect((try? JSONParser.parse([0x22, 0xFF, 0xFE, 0x22])) == nil)
        #expect((try? JSONParser.parse([0x22, 0xC0, 0x80, 0x22])) == nil)          // overlong
        #expect((try? JSONParser.parse([0x22, 0xED, 0xA0, 0x80, 0x22])) == nil)    // substituto em UTF-8
    }

    @Test func duplicateKeysAreErrorsIncludingCanonicallyEquivalentOnes() {
        let e = error(#"{"a": 1, "b": 2, "a": 3}"#)
        #expect(e?.message.contains("repetida") == true && e?.column == 18)
        #expect(error("{\"\u{00E9}\": 1, \"e\u{0301}\": 2}")?.message.contains("repetida") == true)   // NFC × NFD
        #expect(error(#"{"a": {"x": 1}, "b": {"x": 2}}"#) == nil)                                      // mesmas chaves em níveis diferentes
    }

    @Test func errorsCarryPathLineAndColumn() {
        let e = error("{\n  \"entities\": [\n    {\"pos\": [1, 2, x]}\n  ]\n}")
        #expect(e?.path == "$.entities[0].pos[2]" && e?.line == 3 && e?.column == 20, "\(String(describing: e))")
        let multibyte = error("{\"é\": [1, @]}")
        #expect(multibyte?.column == 11, "colunas contam caracteres, não bytes: \(String(describing: multibyte))")
    }

    @Test func depthLimit() {
        let ok = String(repeating: "[", count: 256) + String(repeating: "]", count: 256)
        #expect(error(ok) == nil)
        let tooDeep = String(repeating: "[", count: 257) + String(repeating: "]", count: 257)
        #expect(error(tooDeep)?.message.contains("aninhamento") == true)
        #expect(error(String(repeating: "[", count: 100_000)) != nil)     // não estoura a pilha
    }

    @Test func stringEscapesDecode() throws {
        #expect(try JSONParser.parse(#""a\"b\\c\/d\b\f\n\r\t\u00e9\u00E9""#) == .string("a\"b\\c/d\u{08}\u{0C}\n\r\t\u{e9}\u{e9}"))
        #expect(try JSONParser.parse(#""\ud83d\ude00""#) == .string("😀"))
        #expect(try JSONParser.parse(#""\u0000""#) == .string("\u{0}"))
    }
}

@Suite struct JSONWriterTests {
    private func write(_ text: String, _ policy: InlinePolicy = .width(80)) throws -> String {
        String(decoding: JSONWriter.write(try JSONParser.parse(text), policy: policy), as: UTF8.self)
    }

    @Test func layoutIsTwoSpacesLFWithFinalNewlineAndNoTrailingSpaces() throws {
        let long = String(repeating: "x", count: 70)
        let out = try write(#"{"a": {"s1": "\#(long)", "s2": "\#(long)"}, "b": [1, 2]}"#)
        #expect(out == "{\n  \"a\": {\n    \"s1\": \"\(long)\",\n    \"s2\": \"\(long)\"\n  },\n  \"b\": [1, 2]\n}\n")
        #expect(!out.contains("\r") && out.hasSuffix("}\n") && !out.hasSuffix("\n\n"))
        #expect(!out.split(separator: "\n").contains { $0.hasSuffix(" ") })
    }

    @Test func widthPolicyInlinesAtExactlyTheLimit() throws {
        // `{"k": "…"}` tem 9 caracteres além do conteúdo: 71 → 80 cabe, 72 → 81 não cabe.
        let fits = String(repeating: "x", count: 71), over = String(repeating: "x", count: 72)
        #expect(try write(#"{"k": "\#(fits)"}"#) == "{\"k\": \"\(fits)\"}\n")
        #expect(try write(#"{"k": "\#(over)"}"#) == "{\n  \"k\": \"\(over)\"\n}\n")
    }

    @Test func emptyContainersAreAlwaysInline() throws {
        #expect(try write("{\"a\": [], \"b\": {}}", .never) == "{\n  \"a\": [],\n  \"b\": {}\n}\n")
    }

    @Test func hintedPolicyInlinesByFieldNameOnlyRegardlessOfLength() throws {
        let doc = #"{"position": [1, 2], "other": [1, 2], "color": [0.1, 0.2, 0.3, 1]}"#
        #expect(try write(doc, .hinted(["position", "color"])) ==
                "{\n  \"position\": [1, 2],\n  \"other\": [\n    1,\n    2\n  ],\n  \"color\": [0.1, 0.2, 0.3, 1]\n}\n")
    }

    @Test func hybridInlinesHintedOrSmallScalarContainersButNotSmallNestedOnes() throws {
        let doc = #"{"a": [1, 2], "b": {"c": [1]}}"#
        #expect(try write(doc, .hybrid([], width: 80)) == "{\n  \"a\": [1, 2],\n  \"b\": {\n    \"c\": [1]\n  }\n}\n")
    }

    @Test func numbersAreRewrittenCanonicallyAndStringsToNFC() throws {
        #expect(try write("[1.0, -0, 1E+2, 0.10, 1e-5]") == "[1, 0, 100, 0.1, 1e-5]\n")
        let out = try write("{\"cafe\u{0301}\": \"cafe\u{0301}\"}")
        #expect(out == "{\"caf\u{00E9}\": \"caf\u{00E9}\"}\n")
        #expect(out.utf8.contains(0xC3) && !out.unicodeScalars.contains("\u{0301}"))
    }

    @Test func stringEscapesAreMinimalAndFixed() {
        #expect(JSONWriter.quote("a\"b\\c/d\u{08}\u{0C}\n\r\t") == #""a\"b\\c/d\b\f\n\r\t""#)
        #expect(JSONWriter.quote("\u{0}\u{1}\u{1F}\u{7F}") == "\"\\u0000\\u0001\\u001f\u{7F}\"")
        #expect(JSONWriter.quote("\u{2028}😀é") == "\"\u{2028}😀é\"")
    }

    @Test func typedFloatsAreWrittenWithoutDoubleGarbage() {
        let doc = JSONValue.array([.float(0.1), .float(Float(3.1415927)), .double(0.1), .int(7), .float(-0.0)])
        #expect(String(decoding: JSONWriter.write(doc), as: UTF8.self) == "[0.1, 3.1415927, 0.1, 7, 0]\n")
    }
}

@Suite struct JSONRoundTripTests {
    private func randomString(_ rng: inout RNG) -> String {
        let pool: [Character] = ["a", "Z", "0", " ", "\"", "\\", "/", "\n", "\t", "é", "e\u{0301}", "日", "😀", "\u{1}", "\u{7F}",
                                 "\u{2028}", "ß", "ñ", "_", "-", "."]
        return String((0..<rng.int(12)).map { _ in pool[rng.int(pool.count)] })
    }

    private func randomValue(_ rng: inout RNG, depth: Int) -> JSONValue {
        switch rng.int(depth > 3 ? 6 : 8) {
        case 0: return .null
        case 1: return .bool(rng.int(2) == 0)
        case 2: return .int(Int64(rng.int(2_000_001)) - 1_000_000)
        case 3:
            var f = Float(bitPattern: UInt32(truncatingIfNeeded: rng.next()))
            if !f.isFinite { f = 1.5 }
            return .float(f)
        case 4: return .double(Double(rng.int(1_000_000)) / Double(1 + rng.int(1000)))
        case 5: return .string(randomString(&rng))
        case 6: return .array((0..<rng.int(6)).map { _ in randomValue(&rng, depth: depth + 1) })
        default:
            var o = JSONObject()
            for i in 0..<rng.int(6) { o["k\(i)" + randomString(&rng).prefix(3)] = randomValue(&rng, depth: depth + 1) }
            return .object(o)
        }
    }

    @Test(arguments: [InlinePolicy.never, .width(80), .width(20), .hinted(["k0", "k1"]), .hybrid(["k2"], width: 40)])
    func writeParseWriteIsByteIdentical(policy: InlinePolicy) throws {
        var rng = RNG(21)
        for _ in 0..<400 {
            let value = randomValue(&rng, depth: 0)
            let first = JSONWriter.write(value, policy: policy)
            let parsed = try JSONParser.parse(first)
            let second = JSONWriter.write(parsed, policy: policy)
            #expect(first == second, "\(String(decoding: first, as: UTF8.self))")
            #expect(try JSONParser.parse(second) == parsed)
        }
    }

    @Test func numbersKeepTheirTypedValueThroughAFile() throws {
        var rng = RNG(22)
        for _ in 0..<5_000 {
            let f = Float(bitPattern: UInt32(truncatingIfNeeded: rng.next()))
            guard f.isFinite else { continue }
            let d = Double(bitPattern: rng.next())
            guard d.isFinite else { continue }
            let doc = JSONValue.array([.float(f), .double(d)])
            guard case .array(let items) = try JSONParser.parse(JSONWriter.write(doc)),
                  case .number(let nf) = items[0], case .number(let nd) = items[1] else { Issue.record("forma"); return }
            #expect(nf.float == f || f == 0, "\(f)")
            #expect(nd.double == d || d == 0, "\(d)")
        }
    }

    @Test func parsedDocumentOfDifferentFormattingConvergesToTheCanonicalBytes() throws {
        let messy = "  {\n\"b\" :  [ 1.0,2 ,   -0 ],\r\n \"a\":{\"x\":1E2}\n}  "
        let canonical = "{\"b\": [1, 2, 0], \"a\": {\"x\": 100}}\n"
        #expect(String(decoding: JSONWriter.write(try JSONParser.parse(messy)), as: UTF8.self) == canonical)
        #expect(JSONWriter.write(try JSONParser.parse(canonical)) == Array(canonical.utf8))
    }

    @Test func stringsSurviveEveryScalarValue() throws {
        // Todos os escalares Unicode (exceto substitutos) fazem ida e volta, módulo NFC.
        var scalars = String.UnicodeScalarView()
        for v in 0..<0x110000 where !(0xD800..<0xE000).contains(v) { scalars.append(UnicodeScalar(UInt32(v))!) }
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let end = scalars.index(index, offsetBy: 5_000, limitedBy: scalars.endIndex) ?? scalars.endIndex
            let s = String(scalars[index..<end])
            let bytes = JSONWriter.write(.string(s))
            guard case .string(let back) = try JSONParser.parse(bytes) else { Issue.record("forma"); return }
            #expect(back.unicodeScalars.elementsEqual(s.precomposedStringWithCanonicalMapping.unicodeScalars))
            index = end
        }
    }
}

@Suite struct NumberFastPathTests {
    @Test func fastPathAgreesWithTheDoubleRoundTripForTextsUpTo15Digits() {
        var rng = RNG(31)
        for _ in 0..<200_000 {
            let digits = 1 + rng.int(15)
            var mantissa = String(1 + rng.int(9))
            for _ in 1..<digits { mantissa += String(rng.int(10)) }
            let exponent = rng.int(60) - 30
            let sign = rng.int(2) == 0 ? "" : "-"
            let withPoint = rng.int(2) == 0 && digits > 1
                ? mantissa.prefix(1) + "." + mantissa.dropFirst() : Substring(mantissa)
            let text = "\(sign)\(withPoint)e\(exponent)"
            let reference = Double(text).map { NumberFormat.canonical($0) } ?? ""
            #expect(NumberFormat.canonical(text: text) == reference, "\(text)")
        }
    }

    @Test func longerTextsStillGoThroughDouble() {
        #expect(NumberFormat.canonical(text: "0.10000000149011612") == "0.10000000149011612")
        #expect(NumberFormat.canonical(text: "0.30000000000000004") == "0.30000000000000004")
        #expect(NumberFormat.canonical(text: "0.299999999999999999") == "0.3")        // 18 dígitos: o double é 0.3
    }

    @Test func countBasedInlineDoesNotDependOnStringLength() throws {
        let policy = InlinePolicy.hybridCount([], maxScalars: 4)
        func out(_ name: String) -> String {
            let inner = JSONObject([("name", .string(name)), ("n", .int(1))])
            return String(decoding: JSONWriter.write(.object(JSONObject([("c", .object(inner))])), policy: policy), as: UTF8.self)
        }
        #expect(out("a").split(separator: "\n").count == out(String(repeating: "a", count: 500)).split(separator: "\n").count)
    }
}
