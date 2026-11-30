// Copyright © 2026 Luan Aiezza.

import ForgeMath

/// Empacotador de atlas (3.4c): MaxRects com a heurística "melhor lado curto" (BSSF), determinístico.
/// Cada item reserva `padding` pixels em volta (o "gutter" da decisão do S1: 1 px evita sangramento ao
/// amostrar com filtro linear); o retângulo devolvido é o do **conteúdo**, sem o padding.
public struct AtlasPacker: Sendable {
    public struct Item: Equatable, Sendable {
        public var name: String
        public var width: Int
        public var height: Int
        public init(name: String, width: Int, height: Int) { self.name = name; self.width = width; self.height = height }
    }

    public struct Placement: Equatable, Sendable {
        public var name: String
        public var x: Int, y: Int, width: Int, height: Int
    }

    public struct Result: Equatable, Sendable {
        public var width: Int
        public var height: Int
        public var placements: [Placement]
        /// Fração da área do atlas ocupada pelo conteúdo.
        public var occupancy: Double { Double(placements.reduce(0) { $0 + $1.width * $1.height }) / Double(max(1, width * height)) }
    }

    public enum PackError: Error, Equatable {
        case empty, invalidSize(name: String), duplicateName(String), tooLarge(name: String, maxSize: Int), doesNotFit(maxSize: Int)
    }

    public var padding = 1
    public var maxSize = 4096
    public var powerOfTwo = true
    public init(padding: Int = 1, maxSize: Int = 4096, powerOfTwo: Bool = true) { self.padding = padding; self.maxSize = maxSize; self.powerOfTwo = powerOfTwo }

    public func pack(_ items: [Item]) throws -> Result {
        guard !items.isEmpty else { throw PackError.empty }
        var names: Set<String> = []
        for i in items {
            guard i.width > 0, i.height > 0 else { throw PackError.invalidSize(name: i.name) }
            guard names.insert(i.name).inserted else { throw PackError.duplicateName(i.name) }
            guard i.width + 2 * padding <= maxSize, i.height + 2 * padding <= maxSize else { throw PackError.tooLarge(name: i.name, maxSize: maxSize) }
        }
        // maior primeiro (altura, largura, nome): ordem estável, resultado determinístico
        let order = items.sorted { a, b in
            if a.height != b.height { return a.height > b.height }
            if a.width != b.width { return a.width > b.width }
            return a.name < b.name
        }
        let area = order.reduce(0) { $0 + ($1.width + 2 * padding) * ($1.height + 2 * padding) }
        let widest = order.map { $0.width + 2 * padding }.max()!, tallest = order.map { $0.height + 2 * padding }.max()!
        // tamanhos candidatos, do menor para o maior (quadrados, depois retangulares 2:1)
        var candidates: [(Int, Int)] = []
        var side = 1
        while side <= maxSize { if side >= 1 { candidates.append((side, side)); if side * 2 <= maxSize { candidates.append((side * 2, side)); candidates.append((side, side * 2)) } }; side *= 2 }
        if !powerOfTwo { candidates = [] }
        if powerOfTwo {
            candidates = candidates.filter { $0.0 * $0.1 >= area && $0.0 >= widest && $0.1 >= tallest }.sorted { ($0.0 * $0.1, $0.0) < ($1.0 * $1.1, $1.0) }
            for (w, h) in candidates { if let p = place(order, in: w, h) { return Result(width: w, height: h, placements: p) } }
            throw PackError.doesNotFit(maxSize: maxSize)
        }
        // tamanho livre: tenta várias larguras e fica com a de menor área (empate: a mais quadrada)
        var best: Result?
        let upper = min(maxSize, max(widest, Int(Double(area).squareRoot().rounded(.up)) * 2))
        var w = widest
        let step = max(1, (upper - widest) / 48)
        while w <= upper {
            if let p = place(order, in: w, maxSize) {
                let usedW = p.map { $0.x + $0.width }.max()! + padding, usedH = p.map { $0.y + $0.height }.max()! + padding
                let cand = Result(width: usedW, height: usedH, placements: p)
                if best == nil || (cand.width * cand.height, abs(cand.width - cand.height)) < (best!.width * best!.height, abs(best!.width - best!.height)) { best = cand }
            }
            w += step
        }
        if let best { return best }
        throw PackError.doesNotFit(maxSize: maxSize)
    }

    // MARK: MaxRects

    // swiftlint:disable:next type_name
    private struct R { var x: Int, y: Int, w: Int, h: Int }

    private func place(_ items: [Item], in width: Int, _ height: Int) -> [Placement]? {
        var free = [R(x: 0, y: 0, w: width, h: height)]
        var out: [Placement] = []
        out.reserveCapacity(items.count)
        for item in items {
            let w = item.width + 2 * padding, h = item.height + 2 * padding
            // BSSF: menor sobra no lado curto; desempate por menor sobra no lado longo, depois y, depois x
            var best: (score: (Int, Int, Int, Int), r: R)?
            for f in free where w <= f.w && h <= f.h {
                let score = (min(f.w - w, f.h - h), max(f.w - w, f.h - h), f.y, f.x)
                if best == nil || score < best!.score { best = (score, R(x: f.x, y: f.y, w: w, h: h)) }
            }
            guard let chosen = best?.r else { return nil }
            out.append(Placement(name: item.name, x: chosen.x + padding, y: chosen.y + padding, width: item.width, height: item.height))
            // divide os livres que se sobrepõem ao ocupado
            var next: [R] = []
            for f in free {
                guard chosen.x < f.x + f.w, chosen.x + chosen.w > f.x, chosen.y < f.y + f.h, chosen.y + chosen.h > f.y else { next.append(f); continue }
                if chosen.x > f.x { next.append(R(x: f.x, y: f.y, w: chosen.x - f.x, h: f.h)) }
                if chosen.x + chosen.w < f.x + f.w { next.append(R(x: chosen.x + chosen.w, y: f.y, w: f.x + f.w - (chosen.x + chosen.w), h: f.h)) }
                if chosen.y > f.y { next.append(R(x: f.x, y: f.y, w: f.w, h: chosen.y - f.y)) }
                if chosen.y + chosen.h < f.y + f.h { next.append(R(x: f.x, y: chosen.y + chosen.h, w: f.w, h: f.y + f.h - (chosen.y + chosen.h))) }
            }
            // remove retângulos contidos em outros
            var pruned: [R] = []
            for (i, a) in next.enumerated() {
                let contained = next.enumerated().contains { j, b in
                    j != i && a.x >= b.x && a.y >= b.y && a.x + a.w <= b.x + b.w && a.y + a.h <= b.y + b.h && (a.x != b.x || a.y != b.y || a.w != b.w || a.h != b.h || j < i)
                }
                if !contained { pruned.append(a) }
            }
            free = pruned
        }
        return out
    }
}
