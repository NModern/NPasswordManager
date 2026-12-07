import SwiftUI
import KdbxKit

struct GroupSidebarView: View {
    @EnvironmentObject var appState: AppState


    var body: some View {
        List(selection: $appState.selectedGroupID) {
            if let root = appState.rootGroup {
                GroupOutlineTree(
                    root: root,
                    onNewSubgroup: { appState.addGroupAndEdit(in: $0) },
                    onRename: { appState.editGroup($0) },
                    onDelete: { appState.requestDelete($0) },
                    onDropEntry: { entryID, targetGroup in
                        if let entry = appState.entry(withID: entryID) {
                            appState.moveEntry(entry, to: targetGroup)
                        }
                    },
                    onDropGroup: { draggedID, target, position in
                        appState.moveGroup(draggedID, relativeTo: target, position: position)
                    },
                    onToggleExpanded: { group, expanded in
                        appState.setGroupExpanded(group, expanded)
                    }
                )
            }
        }
        .listStyle(.sidebar)
        .onReceive(Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()) { _ in
            // macOS doesn't reliably report a drag ending (cancelled, or finished elsewhere), and
            // `dropUpdated` keeps refreshing the feedback while a drag is genuinely hovering, so
            // a stale value means the indicator would otherwise stay stuck on screen.
            if let feedback = appState.groupDropFeedback,
               Date().timeIntervalSince(feedback.updatedAt) > 0.6 {
                appState.groupDropFeedback = nil
            }
        }
        .searchable(text: $appState.searchText, placement: .sidebar, prompt: "Search entries")
    }
}
