// Copyright © 2026 Luan Aiezza.

/// Resultado de avançar o relógio em um quadro de render.
public struct FrameTime: Sendable, Equatable {
    /// Delta para os sistemas `update`: o tempo do quadro já descontado do que foi descartado.
    public var processStep: Double
    /// Delta sem o desconto do descarte; é o que o render recebe (como em `Main::iteration`).
    public var rawProcessStep: Double
    /// Quantidade de passos fixos a executar neste quadro.
    public var physicsSteps: Int
    /// Fração do próximo passo fixo já decorrida, em `[0, 1)`; usada para interpolar o render.
    public var interpolationFraction: Double
    /// Passos descartados por exceder `maxPhysicsStepsPerFrame`. O tempo correspondente é perdido
    /// de propósito, para que um engasgo longo não gere uma espiral de recuperação.
    public var discardedSteps: Int
}

/// Converte o tempo real de cada quadro em passos fixos de simulação.
///
/// É um port de `MainTimerSync::advance_core` e `advance_checked` do Godot
/// (`main/main_timer_sync.cpp`, 4.8-dev): um histórico dos últimos 12 quadros mantém o número de
/// passos por quadro **constante** quando o tempo oscila (uma tela de 144 Hz com física a 60 Hz
/// não alterna 1, 2, 1, 2 passos). Ver `Docs/ECS.md`, "O quadro do Forge".
///
/// **Diferença em relação ao Godot:** o `DeltaSmoother` (que estima a taxa de atualização da tela a
/// partir de intervalos de relógio) não foi portado. No Apple o `CADisplayLink` já entrega os
/// timestamps do vsync; a necessidade de um suavizador será decidida no spike S2.
public struct FixedStepClock: Sendable {
    /// Quantos quadros de histórico o regularizador usa. O valor 12 é o que faz um monitor de
    /// 144 Hz se comportar bem com física a 60 Hz (comentário em `main_timer_sync.h`).
    private static let controlSteps = 12

    public var physicsTicksPerSecond: Int
    /// Limite de passos por quadro; o excedente é descartado. Padrão do Godot: 8.
    public var maxPhysicsStepsPerFrame: Int
    /// Fração de um passo que o relógio pode "ultrapassar" antes de mudar o número de passos
    /// em relação ao padrão recente. Padrão do Godot: 0,5.
    public var jitterFix: Double
    /// Modo determinístico (equivale a `--fixed-fps` do Godot): ignora o tempo real, cada quadro
    /// dura `1 / fixedFramesPerSecond` e nada é descartado. `nil` usa o tempo real.
    public var fixedFramesPerSecond: Int?

    private var timeAccum = 0.0
    private var timeDeficit = 0.0
    private var accumulatedPhysicsSteps: [Int]
    private var typicalPhysicsSteps: [Int]

    public init(
        physicsTicksPerSecond: Int = 60,
        maxPhysicsStepsPerFrame: Int = 8,
        jitterFix: Double = 0.5,
        fixedFramesPerSecond: Int? = nil
    ) {
        precondition(physicsTicksPerSecond > 0, "physicsTicksPerSecond deve ser positivo")
        precondition(maxPhysicsStepsPerFrame > 0, "maxPhysicsStepsPerFrame deve ser positivo")
        precondition(fixedFramesPerSecond.map { $0 > 0 } ?? true, "fixedFramesPerSecond deve ser positivo")
        self.physicsTicksPerSecond = physicsTicksPerSecond
        self.maxPhysicsStepsPerFrame = maxPhysicsStepsPerFrame
        self.jitterFix = jitterFix
        self.fixedFramesPerSecond = fixedFramesPerSecond
        accumulatedPhysicsSteps = Array(0..<Self.controlSteps)
        typicalPhysicsSteps = Array(0..<Self.controlSteps)
    }

    /// Duração de um passo fixo, em segundos.
    public var physicsStep: Double { 1.0 / Double(physicsTicksPerSecond) }

    /// Avança o relógio com o tempo real decorrido desde o quadro anterior.
    ///
    /// Valores não finitos ou negativos viram 0; atrasos acima de 1 hora são limitados a 1 hora
    /// (o `Int` de passos não pode estourar).
    public mutating func advance(realDelta: Double) -> FrameTime {
        var processStep = realDelta.isFinite ? min(max(realDelta, 0), 3600) : 0
        if let fps = fixedFramesPerSecond { processStep = 1.0 / Double(fps) }

        let step = physicsStep
        var result = advanceChecked(physicsStep: step, processStep: processStep)
        let raw = result.processStep

        var discarded = 0
        if fixedFramesPerSecond == nil, result.physicsSteps > maxPhysicsStepsPerFrame {
            discarded = result.physicsSteps - maxPhysicsStepsPerFrame
            result.processStep -= Double(discarded) * step
            result.physicsSteps = maxPhysicsStepsPerFrame
        }
        return FrameTime(
            processStep: result.processStep,
            rawProcessStep: raw,
            physicsSteps: result.physicsSteps,
            interpolationFraction: result.interpolationFraction,
            discardedSteps: discarded
        )
    }

    // MARK: - Port de MainTimerSync

    private struct Raw {
        var processStep: Double
        var physicsSteps: Int
        var interpolationFraction: Double
    }

    private static func clamp(_ value: inout Double, _ lower: Double, _ upper: Double) {
        if value < lower {
            value = lower
        } else if value > upper {
            value = upper
        }
    }

    private struct AverageSteps {
        var min: Double
        var max: Double
        var consistentFrames: Int
    }

    /// Melhor estimativa do número médio de passos por quadro e por quantos quadros ela é consistente.
    private func averagePhysicsSteps() -> AverageSteps {
        var lower = Double(typicalPhysicsSteps[0])
        var upper = lower + 1
        for i in 1..<Self.controlSteps {
            let typicalLower = Double(typicalPhysicsSteps[i])
            let currentMin = typicalLower / Double(i + 1)
            if currentMin > upper { return AverageSteps(min: lower, max: upper, consistentFrames: i) }
            if currentMin > lower { lower = currentMin }
            let currentMax = (typicalLower + 1) / Double(i + 1)
            if currentMax < lower { return AverageSteps(min: lower, max: upper, consistentFrames: i) }
            if currentMax < upper { upper = currentMax }
        }
        return AverageSteps(min: lower, max: upper, consistentFrames: Self.controlSteps)
    }

    private struct TypicalBounds {
        var min: Int
        var max: Int
        /// O histórico é inconsistente e os valores típicos devem ser refeitos.
        var needsUpdate: Bool
    }

    /// Limites de passos "típicos" para este quadro, dado o histórico.
    private func typicalBounds() -> TypicalBounds {
        var minTypical = typicalPhysicsSteps[0]
        var maxTypical = minTypical + 1
        for i in 0..<(Self.controlSteps - 1) {
            let stepsLeftToMatchTypical = typicalPhysicsSteps[i + 1] - accumulatedPhysicsSteps[i]
            if stepsLeftToMatchTypical > maxTypical || stepsLeftToMatchTypical + 1 < minTypical {
                return TypicalBounds(min: minTypical, max: maxTypical, needsUpdate: true)
            }
            if stepsLeftToMatchTypical > minTypical { minTypical = stepsLeftToMatchTypical }
            if stepsLeftToMatchTypical + 1 < maxTypical { maxTypical = stepsLeftToMatchTypical + 1 }
        }
        return TypicalBounds(min: minTypical, max: maxTypical, needsUpdate: false)
    }

    private mutating func advanceCore(physicsStep: Double, processStep: Double) -> (processStep: Double, steps: Int) {
        let ticks = Double(physicsTicksPerSecond)
        timeAccum += processStep
        var steps = Int((timeAccum * ticks).rounded(.down))

        let bounds = typicalBounds()
        var updateTypical = bounds.needsUpdate

        // Mantém o número de passos consistente com os quadros anteriores.
        if steps < bounds.min {
            let maxPossible = Int((timeAccum * ticks + jitterFix).rounded(.down))
            if maxPossible < bounds.min {
                steps = maxPossible
                updateTypical = true
            } else {
                steps = bounds.min
            }
        } else if steps > bounds.max {
            let minPossible = Int((timeAccum * ticks - jitterFix).rounded(.down))
            if minPossible > bounds.max {
                steps = minPossible
                updateTypical = true
            } else {
                steps = bounds.max
            }
        }
        steps = max(steps, 0)

        timeAccum -= Double(steps) * physicsStep
        recordSteps(steps, updateTypical: updateTypical)
        return (processStep, steps)
    }

    private mutating func recordSteps(_ steps: Int, updateTypical: Bool) {
        for i in stride(from: Self.controlSteps - 2, through: 0, by: -1) {
            accumulatedPhysicsSteps[i + 1] = accumulatedPhysicsSteps[i] + steps
        }
        accumulatedPhysicsSteps[0] = steps

        guard updateTypical else { return }
        for i in stride(from: Self.controlSteps - 1, through: 0, by: -1) {
            if typicalPhysicsSteps[i] > accumulatedPhysicsSteps[i] {
                typicalPhysicsSteps[i] = accumulatedPhysicsSteps[i]
            } else if typicalPhysicsSteps[i] < accumulatedPhysicsSteps[i] - 1 {
                typicalPhysicsSteps[i] = accumulatedPhysicsSteps[i] - 1
            }
        }
    }

    private mutating func advanceChecked(physicsStep: Double, processStep input: Double) -> Raw {
        var processStep = input
        // O Godot calcula este mínimo em `float`; replicado para dar o mesmo resultado.
        var minOutputStep = Float(processStep / 8)
        minOutputStep = max(minOutputStep, 1e-6)

        // Compensa o déficit do quadro anterior.
        processStep += timeDeficit

        let core = advanceCore(physicsStep: physicsStep, processStep: processStep)
        var outStep = core.processStep
        var outSteps = core.steps

        // As correções abaixo alteram `outStep`; guardar a diferença fixa para sincronizar `timeAccum`.
        let processMinusAccum = outStep - timeAccum

        // 1ª (menos importante): manter o passo consistente com a média recente de passos.
        let average = averagePhysicsSteps()
        if average.consistentFrames > 3 {
            Self.clamp(&outStep, average.min * physicsStep, average.max * physicsStep)
        }
        // 2ª: |déficit| < jitterFix · passo.
        let maxClockDeviation = jitterFix * physicsStep
        Self.clamp(&outStep, processStep - maxClockDeviation, processStep + maxClockDeviation)
        // 3ª: `timeAccum` entre 0 e um passo.
        Self.clamp(&outStep, processMinusAccum, processMinusAccum + physicsStep)

        if outStep < Double(minOutputStep) { outStep = Double(minOutputStep) }

        timeAccum = outStep - processMinusAccum
        if timeAccum > physicsStep {
            let extra = Int((timeAccum * Double(physicsTicksPerSecond)).rounded(.down))
            timeAccum -= Double(extra) * physicsStep
            outSteps += extra
        }

        timeDeficit = processStep - outStep
        return Raw(processStep: outStep, physicsSteps: outSteps, interpolationFraction: timeAccum / physicsStep)
    }
}
