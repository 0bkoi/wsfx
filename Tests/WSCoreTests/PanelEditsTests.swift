import Foundation
import Testing
@testable import WSCore

/// A settings file in a directory of its own, holding `json` if given.
private func settingsFile(_ json: String? = nil) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    let url = dir.appendingPathComponent("peek.json")
    if let json { try Data(json.utf8).write(to: url) }
    return url
}

private func object(_ url: URL) throws -> NSDictionary {
    try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary)
}

@Test func panelWritesOnlyTheKeyTouched() throws {
    // A duration below the slider's range, and a wallpaper set while the panel is open.
    let url = try settingsFile(#"{"slide":{"durationMs":0},"wallpaper":{"image":"/a.jpg"}}"#)
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    var edits = PanelEdits(url: url)
    #expect(try PeekSettings.save(["wallpaperImage": "/b.jpg"], to: url))
    #expect(try edits.save("peekEnabled", value: 0))
    #expect(try object(url) == ["slide": ["durationMs": 0], "wallpaper": ["image": "/b.jpg"],
                                "overview": ["enabled": 0]])
}

@Test func panelUndoPutsBackOnlyWhatThePanelReplaced() throws {
    let url = try settingsFile(#"{"slide":{"durationMs":0},"mine":7}"#)
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    var edits = PanelEdits(url: url)
    #expect(try edits.save("windowSlideMs", value: 250))
    #expect(try edits.save("windowSlideMs", value: 300))
    #expect(try edits.save("peekEnabled", value: 0))
    #expect(try PeekSettings.save(["wallpaperImage": "/b.jpg"], to: url))
    #expect(try edits.undo())
    // The replaced value returns, the added one goes, the other writer's stays.
    #expect(try object(url) == ["slide": ["durationMs": 0], "wallpaper": ["image": "/b.jpg"], "mine": 7])
}

@Test func panelLeavesAFileThatIsNotJSONAlone() throws {
    let url = try settingsFile()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    var edits = PanelEdits(url: url)
    #expect(try edits.save("peekEnabled", value: 0))
    let saved = try Data(contentsOf: url)
    try Data("{".utf8).write(to: url)
    #expect(try !edits.undo())
    #expect(try String(contentsOf: url, encoding: .utf8) == "{")
    // Once repaired, the undo still knows what to do.
    try saved.write(to: url)
    #expect(try edits.undo())
    #expect(try object(url) == [:])
}
