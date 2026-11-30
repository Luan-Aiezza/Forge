// Copyright © 2026 Luan Aiezza.

@_exported import ForgeCore

/// Gera a conformidade a `RegisteredComponent`: nome, versão, aliases e um `Field` por `var` armazenada.
@attached(extension, conformances: RegisteredComponent, names: named(componentName), named(componentVersion), named(componentAliases), named(fields))
public macro Component(_ name: String, version: Int = 1, aliases: [String] = []) =
    #externalMacro(module: "ForgeSceneMacros", type: "ComponentMacro")

/// Dicas de um campo: `@Prop(min: 0, max: 1, step: 0.01, usage: .readOnly, animatable: true)`.
@attached(peer)
public macro Prop(min: Double? = nil, max: Double? = nil, step: Double? = nil, multiline: Bool = false,
                  assetKind: String? = nil, usage: FieldUsage = .persisted, animatable: Bool = false, angle: Bool = false) =
    #externalMacro(module: "ForgeSceneMacros", type: "PropMacro")
