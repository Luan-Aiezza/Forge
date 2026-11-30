// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// A node-and-wire editor surface (`GraphEdit`): the `graphNode` children are the boxes, `connections` lists the wires. Drag a node by its title
/// to move it; drag from an output port (right edge) to an input port (left edge) of another node to connect them. The box `size` is centered
/// on the entity and node positions are relative to its center.
@Component("graphEdit")
public struct GraphEdit: Equatable {
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(480, 320)
    @Prop(min: 4) public var gridSize: Float = 24
    /// One wire per line: `fromNode:outputPort>toNode:inputPort`, where nodes are numbered by the order of the `graphNode` children (from 0).
    @Prop(multiline: true) public var connections: String = ""
    public var backColor: SIMD4<Float> = SIMD4(0.08, 0.09, 0.11, 1)
    public var gridColor: SIMD4<Float> = SIMD4(0.15, 0.16, 0.2, 1)
    public var wireColor: SIMD4<Float> = SIMD4(0.95, 0.8, 0.3, 1)
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    /// Child index being dragged (−1 none), the output port being wired (`node:port`, empty none) and where its wire currently ends.
    @Prop(usage: .readOnly) public var dragNode: Int = -1
    @Prop(usage: .readOnly) public var linkFrom: String = ""
    @Prop(usage: .readOnly) public var linkEnd: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var dragGrab: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var changed = false
    public init() {}

    /// Parsed wires; malformed lines are ignored.
    public var wires: [(from: Int, fromPort: Int, to: Int, toPort: Int)] {
        connections.split(separator: "\n").compactMap { line in
            let sides = line.split(separator: ">")
            guard sides.count == 2 else { return nil }
            let a = sides[0].split(separator: ":"), b = sides[1].split(separator: ":")
            guard a.count == 2, b.count == 2, let f = Int(a[0].trimmingCharacters(in: .whitespaces)), let fp = Int(a[1].trimmingCharacters(in: .whitespaces)),
                  let t = Int(b[0].trimmingCharacters(in: .whitespaces)), let tp = Int(b[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            return (f, fp, t, tp)
        }
    }
}

/// A box in a `graphEdit` (`GraphNode`): title bar plus a body with `inputs` ports on the left and `outputs` on the right. Put other controls
/// as its children to fill the body.
@Component("graphNode")
public struct GraphNode: Equatable {
    public var title: String = "Node"
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(140, 80)
    @Prop(min: 0, max: 16, step: 1) public var inputs: Int = 1
    @Prop(min: 0, max: 16, step: 1) public var outputs: Int = 1
    @Prop(min: 8) public var titleHeight: Float = 24
    @Prop(min: 1, step: 1) public var fontSize: Float = 14
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    public var titleColor: SIMD4<Float> = SIMD4(0.22, 0.28, 0.45, 1)
    public var bodyColor: SIMD4<Float> = SIMD4(0.14, 0.15, 0.19, 1)
    public var textColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}

    /// Center of port `index` (`output` selects the right edge) relative to the node center.
    public func port(_ index: Int, output: Bool) -> SIMD2<Float> {
        let count = max(output ? outputs : inputs, 1)
        let bodyTop = -size.y / 2 + titleHeight, bodyHeight = size.y - titleHeight
        return SIMD2(output ? size.x / 2 : -size.x / 2, bodyTop + (Float(index) + 0.5) * bodyHeight / Float(count))
    }
}
