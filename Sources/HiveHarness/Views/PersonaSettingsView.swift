import SwiftUI
import HiveHarnessCore

/// 人格管理:内置人格不可删除,可覆盖并恢复默认;自定义人格可增删。
struct PersonaSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var editing: Persona?
    @State private var isNew = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.t("人格", "Personas")).font(.headline)
                Text("\(state.availablePersonas.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("新建人格", "New persona")) {
                    isNew = true
                    editing = makeNewPersona()
                }
            }
            .padding(12)
            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(state.availablePersonas) { persona in
                        row(persona)
                    }
                }
                .padding(12)
            }
        }
        .sheet(item: $editing) { persona in
            PersonaEditorView(persona: persona, isNew: isNew) { saved in
                state.savePersona(saved)
                editing = nil
            }
        }
    }

    private func row(_ persona: Persona) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: persona.isBuiltin ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.plus")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(L10n.builtinDisplayText(persona.meta.name))
                        .font(.callout.weight(.medium))
                    if persona.isBuiltin {
                        Text(L10n.t("内置", "Built-in"))
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.blue.opacity(0.12), in: Capsule())
                        if state.personaIsCustomized(persona.id) {
                            Text(L10n.t("已自定义", "Customized"))
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.orange.opacity(0.15), in: Capsule())
                        }
                    } else {
                        Text(L10n.t("自定义", "Custom"))
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.green.opacity(0.12), in: Capsule())
                    }
                }
                Text(L10n.builtinDisplayText(persona.meta.description.isEmpty ? persona.character.personality : persona.meta.description))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text("id: \(persona.id)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button(L10n.t("编辑", "Edit")) {
                isNew = false
                editing = persona
            }
            if persona.isBuiltin, state.personaIsCustomized(persona.id) {
                Button(L10n.t("恢复默认", "Restore default")) {
                    state.resetPersona(persona.id)
                }
            }
            if !persona.isBuiltin {
                Button(L10n.t("删除", "Delete"), role: .destructive) {
                    state.deletePersona(persona.id)
                }
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
    }

    private func makeNewPersona() -> Persona {
        var persona = Persona(
            meta: .init(name: L10n.t("新人格", "New persona"), description: L10n.t("自定义人格", "Custom persona"), author: "User"),
            character: .init(name: L10n.t("新人格", "New persona"), personality: "", catchphrases: ""),
            behaviorRules: [],
            replyStyle: L10n.t("清晰、自然,符合该人格的设定。", "Clear, natural, and consistent with this persona."),
            planStyle: L10n.t("先判断用户意图,再决定回答方式。", "First infer the user’s intent, then decide how to respond."),
            systemPromptTemplate: L10n.t("你是{name}。{personality}。请以该人格的身份帮助用户完成任务。", "You are {name}. {personality}. Help the user complete their task in this persona’s voice.")
        )
        persona.id = PersonaStore.makeCustomID()
        return persona
    }
}

private struct PersonaEditorView: View {
    let persona: Persona
    let isNew: Bool
    let onSave: (Persona) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var description: String
    @State private var characterName: String
    @State private var personality: String
    @State private var catchphrases: String
    @State private var template: String
    @State private var rulesText: String
    @State private var replyStyle: String
    @State private var planStyle: String

    init(persona: Persona, isNew: Bool, onSave: @escaping (Persona) -> Void) {
        self.persona = persona
        self.isNew = isNew
        self.onSave = onSave
        _name = State(initialValue: L10n.builtinDisplayText(persona.meta.name))
        _description = State(initialValue: L10n.builtinDisplayText(persona.meta.description))
        _characterName = State(initialValue: L10n.builtinDisplayText(persona.character.name))
        _personality = State(initialValue: persona.character.personality)
        _catchphrases = State(initialValue: persona.character.catchphrases)
        _template = State(initialValue: persona.systemPromptTemplate)
        _rulesText = State(initialValue: persona.behaviorRules.joined(separator: "\n"))
        _replyStyle = State(initialValue: persona.replyStyle)
        _planStyle = State(initialValue: persona.planStyle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(isNew ? L10n.t("新建人格", "New persona") : L10n.t("编辑人格", "Edit persona")).font(.headline)
                Spacer()
                Text(persona.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                Button(L10n.t("关闭", "Close")) { dismiss() }
            }
            Form {
                TextField(L10n.t("显示名称", "Display name"), text: $name)
                TextField(L10n.t("描述", "Description"), text: $description)
                TextField(L10n.t("角色名", "Role name"), text: $characterName)
                TextField(L10n.t("性格", "Personality"), text: $personality)
                TextField(L10n.t("口头禅(可空,逗号分隔)", "Catchphrases (optional, comma-separated)"), text: $catchphrases)
                LabeledContent(L10n.t("系统提示词", "System prompt")) {
                    TextEditor(text: $template)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 120)
                }
                LabeledContent(L10n.t("行为规则(每行一条)", "Behavior rules (one per line)")) {
                    TextEditor(text: $rulesText)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 80)
                }
                TextField(L10n.t("回复风格", "Reply style"), text: $replyStyle)
                TextField(L10n.t("行为规划", "Planning style"), text: $planStyle)
            }
            HStack {
                if persona.isBuiltin {
                    Text(L10n.t("内置人格不可删除;保存后会覆盖默认内容,可随时恢复默认。", "Built-in personas cannot be deleted; saving overwrites the default content, and you can restore the default at any time."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("取消", "Cancel")) { dismiss() }
                Button(L10n.t("保存", "Save")) {
                    var updated = persona
                    updated.meta.name = name
                    updated.meta.description = description
                    updated.character.name = characterName
                    updated.character.personality = personality
                    updated.character.catchphrases = catchphrases
                    updated.systemPromptTemplate = template
                    updated.behaviorRules = rulesText
                        .split(separator: "\n")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    updated.replyStyle = replyStyle
                    updated.planStyle = planStyle
                    onSave(updated)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 720, height: 660)
    }
}
