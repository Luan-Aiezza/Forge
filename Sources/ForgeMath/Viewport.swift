// Copyright © 2026 Luan Aiezza.

import Foundation

/// How content is fitted to the window, port of `Window::_update_viewport_size`.
public struct StretchPolicy: Equatable, Sendable {
    public enum Mode: String, Sendable { case disabled, canvasItems, viewport }
    public enum Aspect: String, Sendable { case ignore, keep, keepWidth, keepHeight, expand }
    public enum Scale: String, Sendable { case fractional, integer }

    public var mode: Mode = .disabled
    public var aspect: Aspect = .keep
    public var scale: Scale = .fractional
    /// Project size (the resolution the game was designed for).
    public var baseSize: Vector2 = .zero
    public var scaleFactor: Float = 1

    public init(mode: Mode = .disabled, aspect: Aspect = .keep, scale: Scale = .fractional, baseSize: Vector2 = .zero, scaleFactor: Float = 1) {
        self.mode = mode; self.aspect = aspect; self.scale = scale; self.baseSize = baseSize; self.scaleFactor = scaleFactor
    }

    public struct Result: Equatable, Sendable {
        /// Size of the rendering viewport (in target pixels).
        public var viewportSize: Vector2
        /// Visible world size in game pixels (what game code sees as the "screen").
        public var logicalSize: Vector2
        /// Where the viewport is placed in the window (black bars outside it).
        public var screenRect: Rect2
        /// Window to game space (for mouse/touch input).
        public var windowTransform: Transform2D
    }

    public func compute(windowSize size: Vector2) -> Result {
        var factor = scaleFactor
        if scale == .integer { factor = max(floorf(factor), 1) }   // integer factor, otherwise pixels shimmer
        let full = Rect2(position: .zero, size: size)
        if mode == .disabled || baseSize.x == 0 || baseSize.y == 0 {
            return Result(viewportSize: size, logicalSize: size / factor, screenRect: full, windowTransform: .identity)
        }
        let desired = baseSize
        var viewport = desired, screen = size
        let viewportAspect = desired.x / desired.y, videoAspect = size.x / size.y
        if aspect == .ignore || FMath.isEqualApprox(viewportAspect, videoAspect) {
            viewport = desired; screen = size
        } else if viewportAspect < videoAspect {            // the screen is wider
            if aspect == .keepHeight || aspect == .expand {
                viewport = Vector2(desired.y * videoAspect, desired.y); screen = size
            } else {                                         // pillarbox
                viewport = desired; screen = Vector2(size.y * viewportAspect, size.y)
            }
        } else {                                             // the screen is taller
            if aspect == .keepWidth || aspect == .expand {
                viewport = Vector2(desired.x, desired.x / videoAspect); screen = size
            } else {                                         // letterbox
                viewport = desired; screen = Vector2(size.x, size.x / viewportAspect)
            }
        }
        screen = Vector2(floorf(screen.x), floorf(screen.y))
        viewport = Vector2(floorf(viewport.x), floorf(viewport.y))
        if scale == .integer {
            let k = max(min(floorf(screen.x / viewport.x), floorf(screen.y / viewport.y)), 1)
            screen = viewport * k
        }
        var margin = Vector2.zero
        if screen.x < size.x { margin.x = ((size.x - screen.x) / 2).rounded() }
        if screen.y < size.y { margin.y = ((size.y - screen.y) / 2).rounded() }
        var wt = Transform2D()
        wt = wt.translatedLocal(margin)
        let rect = Rect2(position: margin, size: screen)
        switch mode {
        case .canvasItems:
            return Result(viewportSize: screen, logicalSize: viewport / factor, screenRect: rect, windowTransform: wt)
        case .viewport:
            let final = Vector2(floorf(viewport.x / factor), floorf(viewport.y / factor))
            if final.x != 0, final.y != 0 { wt *= Transform2D().scaled(screen / final) }
            return Result(viewportSize: final, logicalSize: final, screenRect: rect, windowTransform: wt)
        case .disabled:
            return Result(viewportSize: size, logicalSize: size / factor, screenRect: full, windowTransform: .identity)
        }
    }
}

/// 2D camera: `center` is the world point shown at the viewport center; `zoom` 2 magnifies 2x;
/// `rotation` rotates the **world** opposite to the camera (like Godot's `Camera2D`).
public struct Camera2DView: Equatable, Sendable {
    public var center: Vector2
    public var zoom: Vector2
    public var rotation: Float
    public var viewportSize: Vector2

    public init(center: Vector2 = .zero, zoom: Vector2 = Vector2(1, 1), rotation: Float = 0, viewportSize: Vector2) {
        self.center = center; self.zoom = zoom; self.rotation = rotation; self.viewportSize = viewportSize
    }

    /// Screen to world.
    public var screenToWorld: Transform2D {
        Transform2D(rotation: rotation, scale: Vector2(1 / zoom.x, 1 / zoom.y), skew: 0, position: center) * Transform2D().translated(-viewportSize * 0.5)
    }
    /// World to screen.
    public var worldToScreen: Transform2D { screenToWorld.affineInverse }

    /// Visible world rectangle (bounding box, even with rotation).
    public var visibleWorldRect: Rect2 { screenToWorld.xform(Rect2(position: .zero, size: viewportSize)) }
}
