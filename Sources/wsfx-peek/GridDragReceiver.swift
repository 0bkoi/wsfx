import AppKit
import Darwin
import WSCore

/// One local datagram per touch sample. The main queue owns all the UI state.
/// Only start this after claimResident(), so relaunch can safely replace a stale socket.
final class GridDragReceiver {
    private let source: DispatchSourceRead
    private let receive: (GridDrag) -> Void

    init?(receive: @escaping (GridDrag) -> Void) {
        let path = NSHomeDirectory() + "/.rift/command-swipe.sock"
        var address = sockaddr_un()
        let bytes = path.utf8CString
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes.map { UInt8(bitPattern: $0) }) }
        let fd = socket(AF_UNIX, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        var info = stat()
        if lstat(path, &info) == 0 {
            guard info.st_mode & Darwin.S_IFMT == Darwin.S_IFSOCK, info.st_uid == getuid(), unlink(path) == 0 else {
                close(fd)
                return nil
            }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(path, 0o600) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            close(fd)
            return nil
        }
        self.receive = receive
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.drain(fd) }
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    private func drain(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 128)
        for _ in 0..<32 {
            let n = recv(fd, &buffer, buffer.count, 0)
            guard n >= 0 else { break }
            if n < buffer.count, let sample = GridDrag(String(decoding: buffer.prefix(n), as: UTF8.self)) {
                receive(sample)
            }
        }
    }

    deinit { source.cancel() }
}
