import SwiftUI
import UniformTypeIdentifiers
import KdbxKit

extension View {
    /// Makes a row/cell a drop target for reordering entries, with a live insertion line:
    /// hovering the top half of the row shows a line above it (drop lands before it), the
    /// bottom half a line below it (drop lands after it).
    ///
    /// `appState` is passed explicitly rather than read from the environment: Table cells don't
    /// reliably inherit environment objects, and a missing one crashes at render time.
    func entryReorderDrop(for entry: Entry, appState: AppState) -> some View {
        modifier(EntryReorderDrop(appState: appState, entry: entry))
    }
}

private struct EntryReorderDrop: ViewModifier {
    @ObservedObject var appState: AppState
    let entry: Entry
    @State private var rowHeight: CGFloat = 24

    /// Reordering only makes sense inside one real folder: not during a search, and not in the
    /// combined subfolder view, where the shown entries belong to different folders.
    private var isEnabled: Bool {
        appState.editableGroup != nil && !appState.isShowingSubfolderEntries
    }

    private var feedback: AppState.EntryDropFeedback? {
        guard let f = appState.entryDropFeedback, f.entryID == entry.id else { return nil }
        return f
    }

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { rowHeight = proxy.size.height }
                        .onChange(of: proxy.size.height) { rowHeight = proxy.size.height }
                }
            )
            .overlay(alignment: .top) { line(visible: feedback?.after == false) }
            .overlay(alignment: .bottom) { line(visible: feedback?.after == true) }
            .onDrop(of: [.plainText], delegate: EntryRowDropDelegate(
                isEnabled: isEnabled,
                rowHeight: rowHeight,
                setFeedback: { after in
                    if let after {
                        guard !appState.isDropFeedbackSuppressed else { return }
                        appState.entryDropFeedback = .init(entryID: entry.id, after: after, updatedAt: Date())
                    } else if appState.entryDropFeedback?.entryID == entry.id {
                        // Only clear our own: another row's `dropEntered` can arrive before this
                        // row's `dropExited`, and must not be wiped out by it.
                        appState.entryDropFeedback = nil
                    }
                },
                onFinished: { appState.endDropFeedback() },
                onDrop: { draggedID, after in
                    appState.dropEntry(draggedID, relativeTo: entry.id, after: after)
                }
            ))
    }

    @ViewBuilder
    private func line(visible: Bool) -> some View {
        if visible {
            Capsule().fill(Color.accentColor).frame(height: 3)
        }
    }
}

private struct EntryRowDropDelegate: DropDelegate {
    let isEnabled: Bool
    let rowHeight: CGFloat
    let setFeedback: (Bool?) -> Void
    let onFinished: () -> Void
    let onDrop: @MainActor (UUID, Bool) -> Void

    private func isAfter(y: CGFloat) -> Bool { y > rowHeight / 2 }

    func validateDrop(info: DropInfo) -> Bool {
        isEnabled && info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) {
        setFeedback(isAfter(y: info.location.y))
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        setFeedback(isAfter(y: info.location.y))
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        setFeedback(nil)
    }

    func performDrop(info: DropInfo) -> Bool {
        let after = isAfter(y: info.location.y)
        onFinished()
        let providers = info.itemProviders(for: [.plainText])
        let onDrop = onDrop
        for provider in providers {
            _ = provider.loadObject(ofClass: String.self) { item, _ in
                // Folder drags are "group:<uuid>"; only bare entry UUIDs are handled here.
                guard let item, let uuid = UUID(uuidString: item) else { return }
                Task { @MainActor in onDrop(uuid, after) }
            }
        }
        return !providers.isEmpty
    }
}
