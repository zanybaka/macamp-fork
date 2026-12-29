import AppKit
import AVFoundation
import MacAmp

let home = NSHomeDirectory()

func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    precondition(result == KERN_SUCCESS)
    return Double(info.phys_footprint) / 1048576
}

func cpu() -> Double {
    var usage = rusage()
    precondition(getrusage(RUSAGE_SELF, &usage) == 0)
    return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
        + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
}

func report(_ phase: String, _ body: () -> Void) {
    let start = ProcessInfo.processInfo.systemUptime, before = cpu()
    body()
    let seconds = ProcessInfo.processInfo.systemUptime - start
    let used = cpu() - before
    print(phase, String(format: "%.3fs %.3fmsCPU %.3f%% %.2fMiB", seconds, used * 1000, 100 * used / seconds, footprint()))
    fflush(stdout)
}

// Deterministic noise exercises the analyzer. The test output unit is muted.
func fixture() throws -> URL {
    let url = URL(fileURLWithPath: home).appendingPathComponent("Synthetic stereo test signal with a long scrolling title.wav")
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    var settings = format.settings
    settings[AVLinearPCMIsNonInterleaved] = false
    let file = try AVAudioFile(forWriting: url, settings: settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
    buffer.frameLength = 44100
    var seed: UInt32 = 17
    for channel in 0..<2 {
        for i in 0..<44100 {
            seed = 1664525 &* seed &+ 1013904223
            buffer.floatChannelData![channel][i] = Float(Int32(bitPattern: seed)) / 1e11
        }
    }
    for _ in 0..<90 { try file.write(from: buffer) }
    return url
}

func wait(_ seconds: Double) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

@MainActor func measure() throws {
    let url = try fixture()
    let player = PlayerCoordinator.shared
    player.start()
    precondition(player.skinManager.currentSkin != nil)
    let windows = [player.mainWindow!, player.eqWindow!, player.plWindow!]
    for window in windows {
        window.ignoresMouseEvents = true
        window.level = .floating
        window.orderFrontRegardless()
    }
    let engine = player.audioEngine
    let playbackOnly = CommandLine.arguments.contains("--playback")
    wait(1)
    if !playbackOnly { report("idle") { wait(4) } }
    let track = TrackItem.entry(url: url, duration: 90)
    player.playlist.add(track: track)
    player.loadAndPlay(track: track)
    wait(4)
    player.updateActivityState()
    let time = engine.currentTime
    precondition(engine.isAnalysisTapInstalled && player.mainView.marquee.isScrollTimerRunning)
    let visibleSeconds = playbackOnly ? 25.0 : 12.0
    report("visible") { wait(visibleSeconds) }
    precondition(engine.currentTime - time > visibleSeconds - 1 && engine.isAnalysisTapInstalled)
    windows.forEach { $0.orderOut(nil) }
    player.updateActivityState()
    wait(1)
    precondition(!engine.isAnalysisTapInstalled)
    let hiddenSeconds = playbackOnly ? 15.0 : 8.0
    report("hidden") { wait(hiddenSeconds) }
    precondition(engine.currentTime - time > visibleSeconds + hiddenSeconds && engine.status == .playing)
    engine.stop()
    if playbackOnly { return }
    wait(1)
    try autoreleasepool {
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 3000, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)!
        memset(image.bitmapData!, 255, image.bytesPerRow * image.pixelsHigh)
        try image.representation(using: .jpeg, properties: [:])!.write(to: url.deletingLastPathComponent().appendingPathComponent("cover.jpg"))
    }
    player.persistence.state.albumArtEnabled = true
    player.handleToggleAlbumArt()
    player.albumArtWindow?.level = .floating
    player.albumArtWindow?.ignoresMouseEvents = true
    player.albumArtWindow?.orderFrontRegardless()
    wait(2)
    guard let art = player.albumArtWindow, art.isVisible, let view = art.contentView else { fatalError("Missing cover window") }
    // A visible window can still show the placeholder while the tags are loading.
    autoreleasepool {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let center = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB)
        precondition((center?.brightnessComponent ?? 0) > 0.98, "Missing test cover")
    }
    report("cover-open") { wait(1) }
    guard art.occlusionState.contains(.visible) else {
        print("Keep the artwork window visible for the entire run")
        exit(3)
    }
    player.handleToggleAlbumArt()
    precondition(!art.isVisible)
    report("cover-closed") { wait(1) }

    let list = PlaylistModel()
    list.isShuffle = true
    report("append-18980") {
        for _ in 0..<1460 {
            list.add(tracks: (0..<13).map { TrackItem(url: url, title: "Test \($0)", duration: 1) })
        }
    }
    let ids = list.tracks.map(\.id)
    report("tags-18980") {
        for id in ids { list.updateTrack(id: id, duration: 200) }
    }
    precondition(list.tracks.count == 18980 && list.tracks.allSatisfy { $0.duration == 200 })
    let db = LibraryDatabase(url: URL(fileURLWithPath: home).appendingPathComponent("bench.sqlite"))
    var items = (0..<10000).map { MediaLibraryItem(url: url, title: "Test", id: "track-\($0)") }
    func save() { precondition(db.saveLibrary(items: items, folders: [], views: [], playlists: [])) }
    save()
    report("save-10k") {
        for i in 0..<5 {
            items[i].title = "Edit"
            save()
        }
    }
    precondition(db.loadLibrary().items == items)
}

// Keep the app's complete optimized object set, including shared code emitted alongside its entry point.
@_cdecl("macampMeasure")
@MainActor public func macampMeasure() -> Int32 {
    guard ProcessInfo.processInfo.environment["MACAMP_TEST_HOME"] == home,
          PersistenceManager.shared.baseDir.path.hasPrefix(home + "/") else { return 2 }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    do { try measure(); return 0 }
    catch { print(error); return 1 }
}
