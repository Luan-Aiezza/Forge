// Copyright © 2026 Luan Aiezza.

#if canImport(UIKit)
import GameController
import UIKit

/// Caminho iOS/tvOS/visionOS do S5: **só compila aqui** (sem dispositivo). Teclado físico chega por `pressesBegan`
/// (`UIPress.key?.keyCode` é o uso HID, a mesma numeração de `PhysicalKey`), toque por `touchesBegan`.
@MainActor
public final class InputHostView: UIView {
    public let buffer: InputBuffer
    public init(buffer: InputBuffer) {
        self.buffer = buffer
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
    }

    public required init?(coder: NSCoder) { fatalError("sem storyboard") }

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
            let p = touch.location(in: self)           // pontos, origem no canto superior esquerdo, Y para baixo
            buffer.push(.mouseButton(button: 0, pressed: pressed, x: Double(p.x), y: Double(p.y)))
        }
    }
}

/// Em iOS/tvOS o sistema usa o controle para navegar a interface (B = voltar, Menu = sair). Um
/// `GCEventViewController` com `controllerUserInteractionEnabled = false` devolve esses botões ao jogo, ao custo de o
/// jogo não poder mais usá-los para sair (UIX-04). Verificado apenas por compilação.
public final class GameEventViewController: GCEventViewController {
    public override func viewDidLoad() {
        super.viewDidLoad()
        controllerUserInteractionEnabled = false
    }
}
#endif
