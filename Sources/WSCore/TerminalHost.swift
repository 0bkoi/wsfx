import Foundation

public enum TerminalHost {
    private static let aliases = (try? String(contentsOf: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/rift/hosts.txt"), encoding: .utf8)) ?? ""

    public static func color(_ title: String) -> UInt32? { color(title, aliases: aliases) }

    static func color(_ title: String, aliases: String) -> UInt32? {
        guard let token = title.split(whereSeparator: { $0.isWhitespace }).first else { return nil }
        let host: Substring
        if token.first == "[", token.last == "]" {
            host = token.dropFirst().dropLast()
        } else if let at = token.firstIndex(of: "@") {
            host = token[token.index(after: at)...].prefix { $0 != ":" }
        } else { return nil }
        for line in aliases.split(separator: "\n") {
            let fields = line.split(whereSeparator: { $0.isWhitespace })
            if fields.dropFirst(2).contains(where: { $0.lowercased() == host.lowercased() }) {
                return UInt32(fields[1], radix: 16)
            }
        }
        return nil
    }
}
