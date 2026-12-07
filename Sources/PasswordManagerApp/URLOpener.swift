import AppKit

/// Opens an entry's URL in the default browser. Only web addresses are opened: entry URLs come
/// from imported files and other apps, and KeePass-style `cmd://` or `file://` values would
/// otherwise let a stored entry launch programs or documents. A bare `example.com` is treated
/// as `https://example.com`.
enum URLOpener {
    static func url(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://"), let scheme = trimmed.range(of: #"^[A-Za-z][A-Za-z0-9+.\-]*:"#, options: .regularExpression) {
            // "mailto:x", "javascript:x" and the like have a scheme but no "//", so they'd get
            // "https://" glued on front. Only "host:8080/path" (a port) is a real bare address.
            let rest = trimmed[scheme.upperBound...]
            if rest.range(of: #"^\d+([/?#]|$)"#, options: .regularExpression) == nil { return nil }
        }
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    @discardableResult
    @MainActor
    static func open(_ raw: String) -> Bool {
        guard let url = url(from: raw) else { return false }
        NSWorkspace.shared.open(url)
        return true
    }
}
