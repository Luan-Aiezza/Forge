// Copyright © 2026 Luan Aiezza.

import SwiftCompilerPlugin
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

struct MacroError: Error, CustomStringConvertible { let description: String }

/// `@Component("sprite", version: 2, aliases: ["image"])` em um `struct`: gera a conformidade a
/// `RegisteredComponent` com um `Field` por propriedade armazenada `var`.
public struct ComponentMacro: ExtensionMacro {
    public static func expansion(
        of node: AttributeSyntax, attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol, conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        guard let structDecl = declaration.as(StructDeclSyntax.self) else {
            throw MacroError(description: "@Component só se aplica a struct")
        }
        guard let args = node.arguments?.as(LabeledExprListSyntax.self), let first = args.first,
              first.label == nil, first.expression.is(StringLiteralExprSyntax.self) else {
            throw MacroError(description: "@Component precisa do nome do componente como primeiro argumento (string literal)")
        }
        let typeName = type.trimmedDescription
        let access = structDecl.modifiers.contains { $0.name.text == "public" || $0.name.text == "open" } ? "public " : ""
        var extras = ""
        for arg in args.dropFirst() {
            switch arg.label?.text {
            case "version": extras += "\(access)static var componentVersion: Int { \(arg.expression.trimmedDescription) }\n"
            case "aliases": extras += "\(access)static var componentAliases: [String] { \(arg.expression.trimmedDescription) }\n"
            default: throw MacroError(description: "argumento desconhecido em @Component: \(arg.label?.text ?? "_")")
            }
        }

        var fields: [String] = []
        for member in structDecl.memberBlock.members {
            guard let v = member.decl.as(VariableDeclSyntax.self), v.bindingSpecifier.text == "var",
                  !v.modifiers.contains(where: { $0.name.text == "static" || $0.name.text == "class" }) else { continue }
            for binding in v.bindings {
                // só armazenadas: sem corpo de acessor (computada) e com padrão simples
                if let acc = binding.accessorBlock, case .getter = acc.accessors { continue }
                if let acc = binding.accessorBlock, case .accessors(let list) = acc.accessors,
                   list.contains(where: { ["get", "set", "_modify", "unsafeAddress"].contains($0.accessorSpecifier.text) }) { continue }
                guard let id = binding.pattern.as(IdentifierPatternSyntax.self) else { continue }
                let name = id.identifier.text
                var options = ""
                for attr in v.attributes {
                    guard case .attribute(let a) = attr, a.attributeName.trimmedDescription == "Prop" else { continue }
                    if let list = a.arguments?.as(LabeledExprListSyntax.self) { options = list.trimmedDescription }
                }
                fields.append("Field(\"\(name)\", \\\(typeName).\(name), options: FieldOptions(\(options)))")
            }
        }
        if fields.isEmpty { throw MacroError(description: "@Component sem nenhuma propriedade `var` armazenada") }

        let name = first.expression.trimmedDescription
        let src = """
        extension \(typeName): RegisteredComponent {
            \(access)static var componentName: String { \(name) }
            \(extras)\(access)static var fields: [Field<\(typeName)>] {
                [
                    \(fields.joined(separator: ",\n        "))
                ]
            }
        }
        """
        return [try ExtensionDeclSyntax("\(raw: src)")]
    }
}

/// `@Prop(min: 0, max: 1, animatable: true)`: só marca; o `ComponentMacro` lê os argumentos.
public struct PropMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] { [] }
}

@main struct ForgeRegistryPlugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [ComponentMacro.self, PropMacro.self]
}
