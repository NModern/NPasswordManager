import SwiftUI
import UniformTypeIdentifiers
import KdbxKit

/// Drag payloads for folders are `"group:<uuid>"`; entries use a bare UUID string. The prefix
/// keeps the two from being mistaken for each other by the various `.dropDestination`s.
let groupDragPrefix = "group:"

struct GroupOutlineTree: View {
    let root: Group
    let onNewSubgroup: (Group) -> Void
    let onRename: (Group) -> Void
    let onDelete: (Group) -> Void
    let onDropEntry: (UUID, Group) -> Void
    let onDropGroup: (UUID, Group, AppState.GroupDropPosition) -> Void
    let onToggleExpanded: (Group, Bool) -> Void

    var body: some View {
        GroupTreeNode(
            group: root,
            isRoot: true,
            onNewSubgroup: onNewSubgroup,
            onRename: onRename,
            onDelete: onDelete,
            onDropEntry: onDropEntry,
            onDropGroup: onDropGroup,
            onToggleExpanded: onToggleExpanded
        )
    }
}

/// Replaces what used to be a single `OutlineGroup` call: `OutlineGroup`'s convenience
/// initializer has no way to read or drive a per-node expansion state, so this hand-rolls the
/// same recursive tree on `DisclosureGroup`, which does take a bindable `isExpanded`, so a
/// group's open/closed state round-trips through the vault's real `IsExpanded` field (see
/// `AppState.setGroupExpanded`).
private struct GroupTreeNode: View {
    let group: Group
    let isRoot: Bool
    let onNewSubgroup: (Group) -> Void
    let onRename: (Group) -> Void
    let onDelete: (Group) -> Void
    let onDropEntry: (UUID, Group) -> Void
    let onDropGroup: (UUID, Group, AppState.GroupDropPosition) -> Void
    let onToggleExpanded: (Group, Bool) -> Void

    @EnvironmentObject private var appState: AppState
    @State private var rowHeight: CGFloat = 30

    /// Where a dragged folder would land on this row if released right now, if it's the one hovered.
    private var dropPosition: AppState.GroupDropPosition? {
        guard let feedback = appState.groupDropFeedback, feedback.groupID == group.id else { return nil }
        return feedback.position
    }

    private var dropPositionBinding: Binding<AppState.GroupDropPosition?> {
        Binding(
            get: { dropPosition },
            set: { newValue in
                if let newValue {
                    guard !appState.isDropFeedbackSuppressed else { return }
                    appState.groupDropFeedback = .init(groupID: group.id, position: newValue, updatedAt: Date())
                } else if appState.groupDropFeedback?.groupID == group.id {
                    // Only clear our own: another row's `dropEntered` can arrive before this
                    // row's `dropExited`, and must not be wiped out by it.
                    appState.groupDropFeedback = nil
                }
            }
        )
    }

    var body: some View {
        if group.groups.isEmpty {
            label
        } else {
            DisclosureGroup(isExpanded: Binding(
                get: { group.isExpanded },
                set: { onToggleExpanded(group, $0) }
            )) {
                ForEach(group.groups, id: \.id) { sub in
                    GroupTreeNode(
                        group: sub,
                        isRoot: false,
                        onNewSubgroup: onNewSubgroup,
                        onRename: onRename,
                        onDelete: onDelete,
                        onDropEntry: onDropEntry,
                        onDropGroup: onDropGroup,
                        onToggleExpanded: onToggleExpanded
                    )
                }
            } label: {
                label
            }
        }
    }

    private var label: some View {
        Label(group.name, systemImage: isRoot ? "tray.full" : (group.id == appState.recycleBinID ? "trash" : "folder"))
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { rowHeight = proxy.size.height }
                        .onChange(of: proxy.size.height) { rowHeight = proxy.size.height }
                }
            )
            .overlay(alignment: .top) { insertionLine(for: .before) }
            .overlay(alignment: .bottom) { insertionLine(for: .after) }
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(dropPosition == .inside ? Color.accentColor.opacity(0.3) : Color.clear)
            )
            .tag(group.id)
            .modifier(DraggableIfNotRoot(isRoot: isRoot, payload: groupDragPrefix + group.id.uuidString))
            .contextMenu {
                if group.id == appState.recycleBinID {
                    Button("Empty Recycle Bin…", role: .destructive) { appState.requestEmptyRecycleBin() }
                } else {
                    Button("New Subgroup") { onNewSubgroup(group) }
                    Button("Edit…") { onRename(group) }
                    if appState.canDuplicate(group) {
                        Button("Duplicate") { appState.duplicateGroup(group) }
                    }
                    if !isRoot && appState.isInRecycleBin(group) {
                        Button("Restore") { appState.restore(group) }
                    }
                    if !isRoot {
                        Divider()
                        Button("Move Up") { appState.reorderGroup(group, .up) }
                        Button("Move Down") { appState.reorderGroup(group, .down) }
                    }
                    if !group.groups.isEmpty {
                        Divider()
                        Button("Sort Subgroups A–Z") { appState.sortSubgroups(of: group, recursive: false) }
                        Button("Expand All Below") { appState.setExpandedRecursively(group, true) }
                        Button("Collapse All Below") { appState.setExpandedRecursively(group, false) }
                    }
                    if !isRoot {
                        Divider()
                        Button(appState.isInRecycleBin(group) ? "Delete Permanently…" : "Delete", role: .destructive) { onDelete(group) }
                    }
                }
            }
            .onDrop(of: [.plainText], delegate: GroupRowDropDelegate(
                isRoot: isRoot,
                rowHeight: rowHeight,
                position: dropPositionBinding,
                onFinished: { appState.endDropFeedback() },
                onGroup: { draggedID, position in onDropGroup(draggedID, group, position) },
                onEntry: { entryID in onDropEntry(entryID, group) }
            ))
    }

    @ViewBuilder
    private func insertionLine(for position: AppState.GroupDropPosition) -> some View {
        if dropPosition == position {
            Capsule().fill(Color.accentColor).frame(height: 3)
        }
    }
}

/// The root folder can't be moved, so it gets no drag source (which also keeps plain
/// click-to-select working on it).
private struct DraggableIfNotRoot: ViewModifier {
    let isRoot: Bool
    let payload: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if isRoot {
            content
        } else {
            content.draggable(payload)
        }
    }
}

/// Tracks the pointer during a drag so the row can show where the drop would land, and resolves
/// the drop. Top 30% of the row = insert before, bottom 30% = insert after, middle = nest inside;
/// the root has no siblings, so it only ever nests. Entries dragged here always move into the
/// folder, whatever the position.
private struct GroupRowDropDelegate: DropDelegate {
    let isRoot: Bool
    let rowHeight: CGFloat
    @Binding var position: AppState.GroupDropPosition?
    let onFinished: () -> Void
    let onGroup: @MainActor (UUID, AppState.GroupDropPosition) -> Void
    let onEntry: @MainActor (UUID) -> Void

    private func resolve(y: CGFloat) -> AppState.GroupDropPosition {
        guard !isRoot else { return .inside }
        if y < rowHeight * 0.3 { return .before }
        if y > rowHeight * 0.7 { return .after }
        return .inside
    }

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) {
        position = resolve(y: info.location.y)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        position = resolve(y: info.location.y)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        position = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        let landing = resolve(y: info.location.y)
        onFinished()
        let providers = info.itemProviders(for: [.plainText])
        let onGroup = onGroup
        let onEntry = onEntry
        for provider in providers {
            _ = provider.loadObject(ofClass: String.self) { item, _ in
                guard let item else { return }
                Task { @MainActor in
                    if item.hasPrefix(groupDragPrefix),
                       let uuid = UUID(uuidString: String(item.dropFirst(groupDragPrefix.count))) {
                        onGroup(uuid, landing)
                    } else if let uuid = UUID(uuidString: item) {
                        onEntry(uuid)
                    }
                }
            }
        }
        return !providers.isEmpty
    }
}
