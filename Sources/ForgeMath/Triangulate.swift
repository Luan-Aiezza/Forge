// Copyright © 2026 Luan Aiezza.

/// Triangulação de polígono simples por **ear clipping**, porta fiel de `core/math/triangulate.cpp`
/// (incluindo o modo relaxado que aceita triângulos de área zero como último recurso).
public enum Triangulate {
    /// Área com sinal (positiva = anti-horário com Y para cima).
    public static func area(_ c: [Vector2]) -> Float {
        var a: Float = 0
        var p = c.count - 1
        for q in 0..<c.count { a += c[p].cross(c[q]); p = q }
        return a * 0.5
    }

    static func isInsideTriangle(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ p: Vector2, includeEdges: Bool) -> Bool {
        let ax = c.x - b.x, ay = c.y - b.y, bx = a.x - c.x, by = a.y - c.y, cx = b.x - a.x, cy = b.y - a.y
        let apx = p.x - a.x, apy = p.y - a.y, bpx = p.x - b.x, bpy = p.y - b.y, cpx = p.x - c.x, cpy = p.y - c.y
        let aCrossBp = ax * bpy - ay * bpx, cCrossAp = cx * apy - cy * apx, bCrossCp = bx * cpy - by * cpx
        // (o nome do parâmetro no Godot é invertido em relação ao comportamento: `true` exige > 0)
        return includeEdges ? (aCrossBp > 0 && bCrossCp > 0 && cCrossAp > 0) : (aCrossBp >= 0 && bCrossCp >= 0 && cCrossAp >= 0)
    }

    // swiftlint:disable:next function_parameter_count
    static func snip(_ contour: [Vector2], _ u: Int, _ v: Int, _ w: Int, _ n: Int, _ vals: [Int], relaxed: Bool) -> Bool {
        let a = contour[vals[u]], b = contour[vals[v]], c = contour[vals[w]]
        let threshold = relaxed ? -FMath.epsilon : FMath.epsilon
        if threshold > ((b.x - a.x) * (c.y - a.y)) - ((b.y - a.y) * (c.x - a.x)) { return false }
        for p in 0..<n where p != u && p != v && p != w {
            if isInsideTriangle(a, b, c, contour[vals[p]], includeEdges: relaxed) { return false }
        }
        return true
    }

    /// Índices dos triângulos (3 por triângulo), todos com a mesma orientação; `nil` se o polígono é inválido
    /// (menos de 3 pontos ou não simples).
    public static func triangulate(_ contour: [Vector2]) -> [Int]? {
        let n = contour.count
        guard n >= 3 else { return nil }
        var vs: [Int] = area(contour) > 0 ? Array(0..<n) : (0..<n).map { n - 1 - $0 }
        var result: [Int] = []
        var relaxed = false
        var nv = n
        var count = 2 * nv
        var v = nv - 1
        while nv > 2 {
            if count <= 0 {
                if relaxed { return nil }
                count = 2 * nv
                relaxed = true
            }
            count -= 1
            var u = v
            if nv <= u { u = 0 }
            v = u + 1
            if nv <= v { v = 0 }
            var w = v + 1
            if nv <= w { w = 0 }
            if snip(contour, u, v, w, nv, vs, relaxed: relaxed) {
                result += [vs[u], vs[v], vs[w]]
                vs.remove(at: v)
                nv -= 1
                count = 2 * nv
            }
        }
        return result
    }
}
