import Foundation
import Testing
@testable import WSCore

private func withCLI(_ source: String, _ body: (URL, URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let cli = dir.appendingPathComponent("cli")
    try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + source).write(to: cli, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    try body(dir, cli)
}

@Test func backendCommandDrainsLargeRepliesAndRejectsFailedOrHungCommands() throws {
    try withCLI("""
        case "$1" in
            large) head -c 262144 /dev/zero ;;
            failed) echo '[]'; exit 1 ;;
            hung) trap '' TERM; exec /bin/sleep 5 ;;
        esac
        """) { _, cli in
        let command = BackendCommand(executable: cli.path)
        #expect(command.run(["large"])?.count == 262144)
        #expect(command.run(["failed"]) == nil)
        let start = ProcessInfo.processInfo.systemUptime
        let bounded = BackendCommand(executable: cli.path, timeout: 0.3)
        #expect(bounded.run(["hung"]) == nil)
        #expect(ProcessInfo.processInfo.systemUptime - start < 2)
        #expect(command.run(["large"])?.count == 262144)
    }
}

@Test func riftCommandsReachTheCLIAsWritten() throws {
    try withCLI(#"""
        if [ "$1" = "query" ]; then
          echo '[{"index":0,"is_active":true,"windows":[]}]'
        else printf '%s\n' "$@" > args; fi
        """#) { dir, cli in
        let backend = RiftBackend(executable: cli.path)
        #expect(backend.activeIndex() == 0)
        #expect(backend.workspaces().count == 1)
        #expect(backend.switchWorkspace(to: 1, carrying: 23))
        let args = try String(contentsOf: dir.appendingPathComponent("args"), encoding: .utf8)
        #expect(args == "execute\nworkspace\nmove-window\n--follow\n1\n23\n")
    }
}

@Test func riftSubscriptionRunsThroughTheShell() throws {
    try withCLI(#"""
        if [ "$2" = "list-cli" ]; then echo '{}'
        else printf '%s\n' "$@" > args.tmp; mv args.tmp args; fi
        """#) { dir, cli in
        // Not the real notification name: a running wsfx-peek would hear it.
        let backend = RiftBackend(notification: "io.github.0bkoi.wsfx.test", executable: cli.path)
        backend.subscribe {}
        let url = dir.appendingPathComponent("args")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: url.path) && Date() < deadline { usleep(10_000) }
        let args = try String(contentsOf: url, encoding: .utf8)
        #expect(args.hasSuffix("--command\n/bin/sh\n--args\n-c\n--args\nnotifyutil -p io.github.0bkoi.wsfx.test\n"))
        // The observer is never removed, so the backend has to outlive the test.
        _ = Unmanaged.passRetained(backend)
    }
}
