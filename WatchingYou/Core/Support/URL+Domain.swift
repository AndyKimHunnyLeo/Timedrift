import Foundation

enum URLDomain {
    /// Returns the host portion of `urlString`, stripped of a leading `www.`
    /// and lowercased. Returns nil for non-http(s) schemes (chrome://,
    /// about:, file:, etc.), empty input, or unparseable URLs.
    static func normalized(from urlString: String) -> String? {
        guard !urlString.isEmpty else { return nil }
        guard let components = URLComponents(string: urlString) else { return nil }
        let scheme = (components.scheme ?? "").lowercased()
        guard scheme == "http" || scheme == "https" else { return nil }
        guard let host = components.host, !host.isEmpty else { return nil }
        let lower = host.lowercased()
        return lower.hasPrefix("www.") ? String(lower.dropFirst(4)) : lower
    }
}
