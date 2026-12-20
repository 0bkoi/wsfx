import Foundation

/// Names shared by the key press client and the resident process that acts on it.
public enum SwitchRequest {
    /// Client → resident: `object` is a token, `userInfo` has `direction` or `workspace`
    /// (zero-based), `move` (take the focused window along), `waited` (ms since the key press) and `expires` (system uptime).
    public static let press = "io.github.0bkoi.wsfx.press"
    /// Resident → client, same token: the press is taken care of.
    public static let accepted = "io.github.0bkoi.wsfx.accepted"
    /// How long a press stays valid while the resident process is busy.
    public static let patience = 2.0

    private static let lockPath = NSTemporaryDirectory() + "wsfx-resident.lock"

    /// Held by the resident process for as long as it lives; the system drops it if it dies.
    /// False if another resident holds it.
    public static func claimResident() -> Bool {
        let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return false }
        return true
    }

    public static func residentIsRunning() -> Bool {
        let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return flock(fd, LOCK_SH | LOCK_NB) != 0
    }
}
