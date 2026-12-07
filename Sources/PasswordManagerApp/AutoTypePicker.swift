import SwiftUI
import AppKit
import KdbxKit

struct AutoTypeChoice: Identifiable {
    let id = UUID()
    let entry: Entry
    let sequence: String
    let detail: String
}

/// A small floating window for choosing which entry to type. It's a non-activating panel that can
/// still take keyboard input, so the app you're typing *into* never loses focus while you pick.
@MainActor
final class AutoTypePicker {
    private var panel: NSPanel?

    func show(
        windowTitle: String,
        initial: [AutoTypeChoice],
        search: @escaping (String) -> [AutoTypeChoice],
        onChoose: @escaping (AutoTypeChoice) -> Void
    ) {
        close()
        let view = AutoTypePickerView(
            windowTitle: windowTitle,
            initial: initial,
            search: search,
            onChoose: { [weak self] choice in
                self?.close()
                onChoose(choice)
            },
            onCancel: { [weak self] in self?.close() }
        )
        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 360),
            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Auto-Type"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: view)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct AutoTypePickerView: View {
    let windowTitle: String
    let initial: [AutoTypeChoice]
    let search: (String) -> [AutoTypeChoice]
    let onChoose: (AutoTypeChoice) -> Void
    let onCancel: () -> Void

    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    private var results: [AutoTypeChoice] {
        query.isEmpty && !initial.isEmpty ? initial : search(query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(initial.isEmpty && query.isEmpty ? "No entry matches \"\(windowTitle)\". Search for one:" : "Type into \"\(windowTitle)\"")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            TextField("Search entries", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { choose(selection) }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.escape) { onCancel(); return .handled }
                .onChange(of: query) { selection = 0 }

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, choice in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(choice.entry.title.isEmpty ? "(untitled)" : choice.entry.title)
                                if !choice.detail.isEmpty {
                                    Text(choice.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(index == selection ? Color.accentColor.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { choose(index) }
                        .onTapGesture { selection = index }
                    }
                }
            }

            Text("Up/Down to pick, Return to type, Esc to cancel")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 440, height: 360)
        .onAppear { focused = true }
    }

    private func move(_ delta: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(selection + delta, 0), results.count - 1)
    }

    private func choose(_ index: Int) {
        let list = results
        guard list.indices.contains(index) else { return }
        onChoose(list[index])
    }
}
