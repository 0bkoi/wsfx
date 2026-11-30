// The window managers expose synchronous command-line clients. Call this off the main
// queue. A stopped manager, a full pipe, or a descendant retaining stdout must not
// hold the dispatcher indefinitely.
import Foundation
import Darwin

struct BackendCommand {
    let executable: String
    var timeout: TimeInterval = 2

    func run(_ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do { try process.run() } catch { return nil }

        let deadline = DispatchTime.now() + timeout
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        let fd = pipe.fileHandleForReading.fileDescriptor
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 32 * 1024)
        var output = Data()
        while DispatchTime.now() < deadline {
            let now = DispatchTime.now().uptimeNanoseconds
            let remaining = (deadline.uptimeNanoseconds - min(now, deadline.uptimeNanoseconds)) / 1_000_000
            let ready = poll(&descriptor, 1, Int32(min(remaining + 1, UInt64(Int32.max))))
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { return nil }
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { return nil }
            if count == 0 {
                guard exited.wait(timeout: deadline) == .success, process.terminationStatus == 0 else { return nil }
                return output
            }
            guard output.count + count <= 8 * 1024 * 1024 else { return nil }
            output.append(contentsOf: buffer.prefix(count))
        }
        return nil
    }
}
