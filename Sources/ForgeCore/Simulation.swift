// Copyright © 2026 Luan Aiezza.

/// Executa o contrato do quadro (ADR 0015, `Docs/ECS.md`): relógio de passo fixo, fases, estágios,
/// pausa, pontos de flush e o passo do servidor de física.
///
/// Os testes usam `step(frames:)`, que **não depende de tempo real** nem de display link.
/// Onde estamos no quadro (para carimbar eventos de entrada).
public enum FramePoint: Sendable, Equatable {
    /// Início de um passo fixo, depois de `physicsFrames += 1`.
    case beforeFixedStep(physicsFrame: UInt64, completedProcessFrames: UInt64)
    /// Início do `update`, depois de `processFrames += 1` e de todos os passos fixos do quadro.
    case beforeUpdate(completedPhysicsFrames: UInt64, processFrame: UInt64)
}

public struct Simulation {
    public var world = World()
    public var fixedSchedule = Schedule()
    public var updateSchedule = Schedule()
    public var clock: FixedStepClock

    /// Multiplica o `dt` entregue aos sistemas. **Não** altera a taxa de passos fixos (como no Godot).
    public var timeScale: Double = 1
    /// Pausa: sistemas `pausable` param e o servidor de física fica inativo para todos.
    public var isPaused = false

    /// Início de cada passo fixo, antes dos sistemas: descarregar input, `prev := curr` dos
    /// transforms movidos, entregar os contatos do passo anterior.
    public var onFixedPrepare: ((inout World) -> Void)?
    /// Pontos do quadro com os contadores **já atualizados** (o gancho não lê a `Simulation`, que está em uso exclusivo):
    /// é onde a entrada é descarregada (ADR 0015, emenda do S5).
    public var onFramePoint: ((FramePoint) -> Void)?
    /// O passo do servidor de física. Roda **depois** do código do jogo e só quando não pausado.
    public var physicsStep: ((inout World, Double) -> Void)?
    /// Troca de cena pendente: roda entre os sistemas `main` e `late` da fase `update`.
    public var onSceneChange: ((inout World) -> Void)?

    public private(set) var physicsFrames: UInt64 = 0
    public private(set) var processFrames: UInt64 = 0
    /// Fração do próximo passo fixo já decorrida, para o render interpolar.
    public private(set) var interpolationFraction = 0.0
    /// Delta sem desconto de descarte, o que o render recebe.
    public private(set) var renderStep = 0.0

    public init(clock: FixedStepClock = FixedStepClock()) {
        self.clock = clock
    }

    /// Avança um quadro de render com o tempo real decorrido (display link). Devolve o que o
    /// relógio decidiu.
    @discardableResult
    public mutating func advance(realDelta: Double) -> FrameTime {
        let frame = clock.advance(realDelta: realDelta)
        run(physicsSteps: frame.physicsSteps, processStep: frame.processStep)
        interpolationFraction = frame.interpolationFraction
        renderStep = frame.rawProcessStep
        return frame
    }

    /// Avança exatamente `frames` quadros, cada um com 1 passo fixo e 1 `update` de duração
    /// `1 / physicsTicksPerSecond`. Determinístico: é o que os testes usam.
    public mutating func step(frames: Int) {
        precondition(frames >= 0, "frames não pode ser negativo")
        let dt = clock.physicsStep
        for _ in 0..<frames {
            run(physicsSteps: 1, processStep: dt)
            interpolationFraction = 0
            renderStep = dt
        }
    }

    // MARK: - Quadro

    private mutating func run(physicsSteps: Int, processStep: Double) {
        let fixedDt = clock.physicsStep
        for _ in 0..<physicsSteps { runFixedStep(dt: fixedDt) }
        runUpdate(dt: processStep)
    }

    private mutating func runFixedStep(dt: Double) {
        physicsFrames += 1
        onFramePoint?(.beforeFixedStep(physicsFrame: physicsFrames, completedProcessFrames: processFrames))
        onFixedPrepare?(&world)

        var context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .fixedUpdate, stage: .main,
            isPaused: isPaused, frame: physicsFrames)
        fixedSchedule.run(stage: .main, &world, &context)
        context.commands.applyOperations(to: &world)

        context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .fixedUpdate, stage: .late,
            isPaused: isPaused, frame: physicsFrames, commands: context.commands)
        fixedSchedule.run(stage: .late, &world, &context)
        context.commands.applyOperations(to: &world)
        context.commands.applyDestroys(to: &world)

        // A física simula depois do código do jogo; pausar a desliga para todos.
        if !isPaused { physicsStep?(&world, dt * timeScale) }
    }

    private mutating func runUpdate(dt: Double) {
        processFrames += 1
        onFramePoint?(.beforeUpdate(completedPhysicsFrames: physicsFrames, processFrame: processFrames))
        var context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .update, stage: .main,
            isPaused: isPaused, frame: processFrames)
        updateSchedule.run(stage: .main, &world, &context)
        context.commands.applyOperations(to: &world)

        onSceneChange?(&world)

        context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .update, stage: .late,
            isPaused: isPaused, frame: processFrames, commands: context.commands)
        updateSchedule.run(stage: .late, &world, &context)
        context.commands.applyOperations(to: &world)
        context.commands.applyDestroys(to: &world)
    }
}

private extension SystemContext {
    init(
        dt: Double, unscaledDt: Double, phase: FramePhase, stage: SystemStage,
        isPaused: Bool, frame: UInt64, commands: Commands
    ) {
        self.init(dt: dt, unscaledDt: unscaledDt, phase: phase, stage: stage, isPaused: isPaused, frame: frame)
        self.commands = commands
    }
}
