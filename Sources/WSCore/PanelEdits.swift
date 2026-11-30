import Foundation

/// The panel's writes. It writes only what was touched, so settings changed elsewhere, or
/// outside a control's range, stay as they are; and it can put back what it replaced.
public struct PanelEdits {
    private let url: URL
    /// What the file held before the first write of each key; nil if the key was absent.
    private var before: [String: Any?] = [:]

    public init(url: URL = PeekSettings.url) { self.url = url }

    /// False if the file is not a JSON object and was left alone.
    public mutating func save(_ key: String, value: Any) throws -> Bool {
        let old = PeekSettings.stored(at: url)[key]
        guard try PeekSettings.save([key: value], to: url) else { return false }
        if before.index(forKey: key) == nil { before.updateValue(old, forKey: key) }
        return true
    }

    public mutating func undo() throws -> Bool {
        let changes = before.compactMapValues { $0 }
        let added = Set(before.keys).subtracting(changes.keys)
        guard try PeekSettings.save(changes, removing: added, to: url) else { return false }
        before = [:]
        return true
    }
}
