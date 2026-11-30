// Copyright © 2026 Luan Aiezza.

#if canImport(UIKit)
import GameController
import UIKit

/// iOS/tvOS/visionOS path: **only compiled here** (no device). Physical keyboard arrives via `pressesBegan`
/// (`UIPress.key?.keyCode` is the HID usage, the same numbering as `PhysicalKey`), touch via `touchesBegan`.
@MainActor
public final class InputHostView: UIView {
    public let buffer: InputBuffer
    public init(buffer: InputBuffer) {
        self.buffer = buffer
        super.init(frame: .zero)
        #if !os(tvOS)
        isMultipleTouchEnabled = true
        #endif
    }

    public required init?(coder: NSCoder) { fatalError("no storyboard") }

    public override var canBecomeFirstResponder: Bool { true }

    public override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) { handle(presses, pressed: true) }
    public override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) { handle(presses, pressed: false) }
    public override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { handle(presses, pressed: false) }

    private func handle(_ presses: Set<UIPress>, pressed: Bool) {
        for press in presses {
            guard let key = press.key else { continue }
            buffer.push(.key(physical: PhysicalKey(UInt16(key.keyCode.rawValue)), pressed: pressed, echo: false, modifiers: []))
        }
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { forward(touches, pressed: true) }
    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { forward(touches, pressed: false) }
    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { forward(touches, pressed: false) }

    private func forward(_ touches: Set<UITouch>, pressed: Bool) {
        for touch in touches {
            let p = touch.location(in: self)           // points, origin at top-left, Y down
            buffer.push(.mouseButton(button: 0, pressed: pressed, x: Double(p.x), y: Double(p.y)))
        }
    }
}

/// On iOS/tvOS the system uses the controller to navigate the UI (B = back, Menu = exit). A
/// `GCEventViewController` with `controllerUserInteractionEnabled = false` hands those buttons back to the game, at the cost of the
/// game no longer being able to use them to exit. Only verified by compilation.
public final class GameEventViewController: GCEventViewController {
    public override func viewDidLoad() {
        super.viewDidLoad()
        controllerUserInteractionEnabled = false
    }
}
#endif
