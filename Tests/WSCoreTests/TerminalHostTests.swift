import Testing
@testable import WSCore
@Test func terminalHostMatchesOnlyExplicitAliases() {
    let table = "Arch 76C2FF arch arch-local"
    #expect(TerminalHost.color("me@ARCH:~", aliases: table) == 0x76C2FF)
    #expect(TerminalHost.color("[arch-local] ssh", aliases: table) == 0x76C2FF)
    #expect(TerminalHost.color("vim arch", aliases: table) == nil)
    #expect(TerminalHost.color("me@arch-other:~", aliases: table) == nil)
}
