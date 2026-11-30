// Copyright © 2026 Luan Aiezza.

@_exported import ForgeCore

/// Generates `RegisteredComponent` conformance: name, version, aliases and one `Field` per stored `var`.
@attached(extension, conformances: RegisteredComponent, names: named(componentName), named(componentVersion), named(componentAliases), named(fields))
public macro Component(_ name: String, version: Int = 1, aliases: [String] = []) =
    #externalMacro(module: "ForgeSceneMacros", type: "ComponentMacro")

/// Field hints: `@Prop(min: 0, max: 1, step: 0.01, usage: .readOnly, animatable: true)`.
@attached(peer)
public macro Prop(min: Double? = nil, max: Double? = nil, step: Double? = nil, multiline: Bool = false,
                  assetKind: String? = nil, usage: FieldUsage = .persisted, animatable: Bool = false, angle: Bool = false) =
    #externalMacro(module: "ForgeSceneMacros", type: "PropMacro")
