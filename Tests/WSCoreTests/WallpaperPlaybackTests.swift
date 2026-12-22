import Testing
@testable import WSCore

@Test func aVisibleWallpaperPlaysUntilSomethingStopsIt() {
    #expect(WallpaperPlayback().plays)
    let reasons: [(inout WallpaperPlayback) -> Void] = [
        { $0.isVisible = false }, { $0.isScreenAsleep = true }, { $0.isLocked = true },
        { $0.isSwitchedOut = true }, { $0.isLowPower = true },
    ]
    for stop in reasons {
        var playback = WallpaperPlayback()
        stop(&playback)
        #expect(!playback.plays)
    }
}

@Test func batteryStopsPlaybackOnlyIfAskedTo() {
    var playback = WallpaperPlayback()
    playback.isOnBattery = true
    #expect(playback.plays)
    playback.pausesOnBattery = true
    #expect(!playback.plays)
    playback.isOnBattery = false
    #expect(playback.plays)
}

@Test func videosAreToldByExtension() {
    #expect(WallpaperPlayback.isVideo("/a/b.mp4"))
    #expect(WallpaperPlayback.isVideo("/a/b.MOV"))
    #expect(!WallpaperPlayback.isVideo("/a/b.png"))
    #expect(!WallpaperPlayback.isVideo("/a/mp4"))
}
