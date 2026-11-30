// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeMath
@testable import ForgeScene

@Suite struct SmoothPathTests {
    @Test func catmullRomPassesThroughTheControlPoints() {
        let l = PointList([SIMD2(0, 0), SIMD2(100, 0), SIMD2(100, 100), SIMD2(0, 100)])
        let s = l.smoothed(subdivisions: 10)
        #expect(s.count == 3 * 10 + 1 && s.points.first == SIMD2(0, 0) && s.points.last == SIMD2(0, 100))
        for p in l.points { #expect(s.points.contains { ($0 - p).length < 1e-3 }, "passes through \(p)") }
        #expect(s.length() > l.length() * 0.8 && s.length() < l.length() * 1.2)
        let corner = s.points[10]   // the corner (100, 0) is smoothed nearby: intermediate points leave the straight polygon
        #expect(corner == SIMD2(100, 0) && s.points[8].y != 0 || s.points[12].y > 0)
        #expect(PointList([SIMD2(0, 0), SIMD2(1, 1)]).smoothed() == PointList([SIMD2(0, 0), SIMD2(1, 1)]))
        #expect(l.smoothed(subdivisions: 8, closed: true).count == 4 * 8)
    }
}
