import Foundation
@testable import KdbxKit

/// When invoked as `SelfCheck --export-interop <path> <password>`, writes a sample database to
/// `path` instead of running the self-check suite, so it can be cross-checked against KeePassXC.
@MainActor func runInteropExportIfRequested() -> Bool {
    let args = CommandLine.arguments

    if args.count == 4, args[1] == "--export-interop" {
        let path = args[2]
        let password = args[3]

        let db = KdbxDatabase.newDatabase(name: "Interop Test Vault")
        let personal = Group(name: "Personal")
        let entry = Entry.newBlank()
        entry.title = "GitHub"
        entry.username = "octocat"
        entry.password = "s3cr3t!Pass#123"
        entry.url = "https://github.com"
        entry.notes = "Created by PasswordManagerApp for KeePassXC interop testing."
        personal.entries.append(entry)
        db.rootGroup.groups.append(personal)

        do {
            try db.save(to: URL(fileURLWithPath: path), password: password)
            print("Wrote interop test database to \(path)")
        } catch {
            print("FAILED to write interop test database: \(error)")
            exit(1)
        }
        return true
    }

    if args.count == 4, args[1] == "--import-interop" {
        let path = args[2]
        let password = args[3]
        do {
            let db = try KdbxDatabase.open(url: URL(fileURLWithPath: path), password: password)
            print("Opened '\(db.databaseName)' written by another tool.")
            func dump(_ group: Group, indent: String) {
                print("\(indent)[Group] \(group.name)")
                for e in group.entries {
                    print("\(indent)  [Entry] title=\(e.title) user=\(e.username) password=\(e.password) url=\(e.url) notes=\(e.notes)")
                }
                for g in group.groups {
                    dump(g, indent: indent + "  ")
                }
            }
            dump(db.rootGroup, indent: "")
        } catch {
            print("FAILED to open database: \(error)")
            exit(1)
        }
        return true
    }

    return false
}
