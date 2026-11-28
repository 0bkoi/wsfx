import Foundation

/// When the key press reached the machine: the start time of the oldest shell or
/// `lockf` above this process. `exec` keeps a process's start time, so this is the
/// script Rift spawned, even after it queued behind earlier presses.
public func pressTime() -> Date? {
    func info(_ pid: pid_t) -> (parent: pid_t, name: String, started: Date)? {
        var proc = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &proc, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: proc.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let t = proc.kp_proc.p_starttime
        return (proc.kp_eproc.e_ppid, name, Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1e6))
    }
    guard let own = info(getpid()) else { return nil }
    var started = own.started, pid = own.parent
    while pid > 1, let p = info(pid), ["sh", "bash", "dash", "lockf"].contains(p.name) {
        started = min(started, p.started)
        pid = p.parent
    }
    return started
}
