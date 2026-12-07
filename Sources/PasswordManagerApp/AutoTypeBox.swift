import SwiftUI
import KdbxKit

/// Per-entry Auto-Type settings: on/off, the keystroke sequence, and window rules that pick the
/// entry (and optionally a different sequence) for a given window title.
struct AutoTypeBox: View {
    @EnvironmentObject var appState: AppState
    let entry: Entry

    @State private var isExpanded = false

    var body: some View {
        GroupBox {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Allow Auto-Type for this entry", isOn: enabledBinding)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keystrokes").font(.caption).foregroundStyle(.secondary)
                        TextField(inheritedSequence, text: sequenceBinding)
                            .font(.system(.body, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                        problemText(for: entry.autoType.defaultSequence)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Window rules").font(.caption).foregroundStyle(.secondary)
                        if entry.autoType.associations.isEmpty {
                            Text("None. Without a rule, the global shortcut matches by the entry's title or website.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(entry.autoType.associations) { association in
                            associationRow(association.id)
                        }
                        Button {
                            entry.autoType.associations.append(AutoTypeAssociation(window: "*"))
                            appState.touch()
                        } label: { Label("Add Window Rule", systemImage: "plus") }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                    }

                    Text("""
                        Sequence keys: {USERNAME} {PASSWORD} {URL} {TITLE} {NOTES} {S:Field name} \
                        {TAB} {ENTER} {SPACE} {BACKSPACE} {DELETE} {UP} {DOWN} {LEFT} {RIGHT} {HOME} {END} \
                        {PGUP} {PGDN} {ESC} {F1}…{F16}; {TAB 3} repeats; {DELAY 500} waits (ms); \
                        {CLEARFIELD} clears the field. + is Shift, ^ is Control, % is Option, ~ is Enter; \
                        {+} {^} {%} {~} {(} {)} {{} {}} type those characters. Window rules use * as a wildcard, \
                        or //regular expression//.
                        """)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            } label: {
                HStack {
                    Text(summary)
                    Spacer()
                    Button {
                        appState.performAutoType(for: entry)
                    } label: { Label("Auto-Type", systemImage: "keyboard") }
                        .disabled(!isEnabledEverywhere)
                        .help("Switch to the app you were using and type this entry")
                }
            }
            .padding(4)
        } label: {
            Text("Auto-Type")
        }
    }

    // MARK: Derived state

    private var isEnabledEverywhere: Bool { appState.database?.autoTypeEnabled(for: entry) ?? false }

    /// Shown as the field's placeholder: what gets typed when this entry has no sequence of its own.
    private var inheritedSequence: String {
        appState.database?.autoTypeSequence(for: entry) ?? AutoTypeSequence.defaultTemplate
    }

    private var summary: String {
        if !entry.autoType.enabled { return "Off for this entry" }
        if !isEnabledEverywhere { return "Off (its folder disables Auto-Type)" }
        return entry.autoType.defaultSequence.isEmpty ? "Default keystrokes" : "Custom keystrokes"
    }

    // MARK: Bindings

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { entry.autoType.enabled },
            set: { entry.autoType.enabled = $0; appState.touch() }
        )
    }

    private var sequenceBinding: Binding<String> {
        Binding(
            get: { entry.autoType.defaultSequence },
            set: { entry.autoType.defaultSequence = $0; appState.touch() }
        )
    }

    @ViewBuilder
    private func associationRow(_ id: UUID) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                TextField("Window title", text: associationBinding(id, \.window))
                    .textFieldStyle(.roundedBorder)
                TextField("Keystrokes (optional)", text: associationBinding(id, \.sequence))
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                Button {
                    entry.autoType.associations.removeAll { $0.id == id }
                    appState.touch()
                } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
            }
            problemText(for: entry.autoType.associations.first(where: { $0.id == id })?.sequence ?? "")
        }
    }

    private func associationBinding(_ id: UUID, _ keyPath: WritableKeyPath<AutoTypeAssociation, String>) -> Binding<String> {
        Binding(
            get: { entry.autoType.associations.first(where: { $0.id == id })?[keyPath: keyPath] ?? "" },
            set: { newValue in
                guard let index = entry.autoType.associations.firstIndex(where: { $0.id == id }) else { return }
                entry.autoType.associations[index][keyPath: keyPath] = newValue
                appState.touch()
            }
        )
    }

    @ViewBuilder
    private func problemText(for sequence: String) -> some View {
        if !sequence.isEmpty, let problem = Self.problem(in: sequence) {
            Text(problem).font(.caption).foregroundStyle(.red)
        }
    }

    private static func problem(in sequence: String) -> String? {
        do {
            _ = try AutoTypeSequence.parse(sequence)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
