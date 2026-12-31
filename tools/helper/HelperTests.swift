// Offline dependencies for the production Swift Helper. Each worker is a
// separate process, so use the test home as the shared preferences/registry.
import AppKit

private enum Fixture {
    static let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"]!, isDirectory: true)
    static let state = home.appendingPathComponent("state.json")

    struct ScaleAttempt: Codable, Equatable {
        let trigger: String
        let target: Double
        let finishedWorkers: Int
    }

    struct State: Codable {
        var selection: String? = "test.long"
        var resetToken: String?
        var firstLogin = false
        var backupPresent = true
        var backupSucceeds = true
        var backupCreatesMarker = true
        var applySucceeds = true
        var resetClearsSelection = true
        var ipc = "verified-system"
        var changeDuringProbe = false
        var exitDuringProbe = false
        var pauseDuringApply = false
        var pauseDuringReset = false
        var savedScale = 1.5
        var scaleFailures = 0
        var scaleInactiveUser = false
        var finishedWorkers = 0
        var scaleAttempts: [ScaleAttempt] = []
        var events: [String] = []
    }

    static var current: State {
        get { try! JSONDecoder().decode(State.self, from: Data(contentsOf: state)) }
        set { try! JSONEncoder().encode(newValue).write(to: state, options: .atomic) }
    }

    static func writeCape(_ id: String, _ name: String, _ count: Int, xml: Bool = false) throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: count,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let image = rep.representation(using: .png, properties: [:])!
        let cape: [String: Any] = [
            "Identifier": id, "CapeName": name,
            "Cursors": ["arrow": ["FrameCount": count, "Representations": [image], "PointsWide": 2,
                                  "PointsHigh": 1, "HotSpotX": 0, "HotSpotY": 0, "FrameDuration": 0.04],
                        "old": ["Representations": [image]]]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: cape, format: xml ? .xml : .binary, options: 0)
        try data.write(to: CapeMetadata.url(for: id)!, options: .atomic)
    }

    static func checkCatalog() async throws {
        let directory = CapeMetadata.directory!
        // Fail closed if this OS ignores the temporary home directory.
        let root = home.resolvingSymlinksInPath().path + "/"
        precondition(directory.resolvingSymlinksInPath().path.hasPrefix(root))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        precondition(CapeMetadata.url(for: "") == nil && CapeMetadata.url(for: "../outside") == nil)
        try writeCape("test.short", "  Alpha 🐭 \n", 24, xml: true)
        try writeCape("test.long", "Beta", 25)
        try writeCape("test.unnamed", "\t ", 512)
        try writeCape(".hidden", "Hidden", 206)
        try Data("bad".utf8).write(to: directory.appendingPathComponent("test.broken.cape"))
        try Data().write(to: directory.appendingPathComponent("ignored.json"))

        for (id, images) in [("empty", [Data]()), ("invalid", [Data([1, 2, 3])])] {
            let data = try PropertyListSerialization.data(fromPropertyList: [
                "CapeName": id, "Cursors": ["arrow": ["FrameCount": 1, "Representations": images, "PointsWide": 2,
                                                        "PointsHigh": 1, "HotSpotX": 0, "HotSpotY": 0, "FrameDuration": 0.04]]
            ], format: .binary, options: 0)
            try data.write(to: CapeMetadata.url(for: id)!)
        }
        precondition(CapeMetadata.preferredIdentifier(["empty", "test.short"]) == "test.short")
        precondition(CapeMetadata.preferredIdentifier(["invalid", "empty"]) == nil)
        let catalog = CapeCatalog()
        let first = await catalog.loadInstalledCapes()
        precondition(first.map(\.name) == ["Alpha 🐭", "Beta", "unnamed"])
        let cached = await catalog.loadInstalledCapes()
        precondition(first == cached)
        for (id, expected) in [("short", false), ("long", true), ("unnamed", true)] {
            let data = try Data(contentsOf: CapeMetadata.url(for: "test." + id)!)
            let actual = try CapeMetadata.containsLongAnimation(in: data)
            precondition(actual == expected)
        }
        try writeCape("test.long", "Changed name", 206)
        try FileManager.default.removeItem(at: CapeMetadata.url(for: "test.broken")!)
        let refreshed = await catalog.loadInstalledCapes()
        precondition(refreshed.map(\.name) == ["Alpha 🐭", "Changed name", "unnamed"])
        print("PASS metadata, XML, binary, 24/25/206/512, fallback, cache and removal")
    }

    static func perform(_ op: CursorOperation, trigger: String? = nil, on queue: CursorWorkQueue? = nil,
                        check: @escaping CursorWorkQueue.Check = { true }) async -> CursorResult {
        await withCheckedContinuation { continuation in
            (queue ?? CursorWorkQueue.shared).enqueue(op, trigger: trigger, isCurrent: check) { continuation.resume(returning: $0) }
        }
    }

    static func waitForIdle(_ queue: CursorWorkQueue) async {
        await withCheckedContinuation { done in queue.checkAppearanceWhenIdle { done.resume() } }
    }

    static func checkScaleOrdering() async throws {
        let queue = CursorWorkQueue()
        current = State(pauseDuringApply: true)
        queue.enqueue(.replay, trigger: "display-change")
        while current.events.last != "reapply" { try await Task.sleep(for: .milliseconds(10)) }
        for _ in 0..<20 { queue.enqueue(.replay, trigger: "display-change") }
        precondition(current.scaleAttempts.isEmpty)
        current.savedScale = 2.25
        current.pauseDuringApply = false
        await waitForIdle(queue)
        precondition(current.events == ["probe", "reapply", "probe", "reapply"])
        precondition(current.scaleAttempts == [ScaleAttempt(trigger: "display-change", target: 2.25, finishedWorkers: 2)])

        // Display events arrive during a fresh apply and again while reset owns
        // the pointer. The last replay has no theme and exits without applying.
        current = State(pauseDuringApply: true, pauseDuringReset: true)
        queue.enqueue(.select(identifier: "test.short"))
        while current.events.last != "fresh" { try await Task.sleep(for: .milliseconds(10)) }
        queue.enqueue(.replay, trigger: "display-change")
        queue.enqueue(.reset)
        precondition(current.scaleAttempts.isEmpty)
        current.pauseDuringApply = false
        while current.events.last != "reset" { try await Task.sleep(for: .milliseconds(10)) }
        queue.enqueue(.replay, trigger: "system-wake")
        precondition(current.scaleAttempts.isEmpty)
        current.savedScale = 3.5
        current.pauseDuringReset = false
        await waitForIdle(queue)
        precondition(current.events == ["fresh", "reapply", "reset"] && current.selection == nil)
        precondition(current.scaleAttempts == [ScaleAttempt(trigger: "system-wake", target: 3.5, finishedWorkers: 4)])
        print("PASS one latest scale after display bursts, fresh apply, reset and empty wake replay")
    }

    static func checkScaleRecovery() async throws {
        let queue = CursorWorkQueue(scaleRetryDelay: .milliseconds(40))
        let empty = CursorOperation.startup(identifier: nil, resetToken: nil)
        current = State(selection: nil, firstLogin: true, scaleFailures: 1)
        let skipped = await perform(empty, on: queue)
        precondition(skipped == .skipped && current.events == ["handled"])
        current.savedScale = 2.75
        while current.scaleAttempts.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        precondition(current.scaleAttempts == [
            ScaleAttempt(trigger: "helper-startup", target: 1.5, finishedWorkers: 1),
            ScaleAttempt(trigger: "scale-retry", target: 2.75, finishedWorkers: 1)
        ])

        current = State(selection: nil, scaleFailures: 10)
        _ = await perform(empty, on: queue)
        while current.scaleAttempts.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(100))
        precondition(current.scaleAttempts.count == 4 && current.finishedWorkers == 1)

        // Rapid failing display events during the retry window must not
        // cancel the armed startup timer or exhaust its retry budget.
        let slowQueue = CursorWorkQueue(scaleRetryDelay: .milliseconds(80))
        current = State(selection: nil, scaleFailures: 4)
        _ = await perform(empty, on: slowQueue)
        for _ in 0..<3 {
            _ = await perform(.replay, on: slowQueue)
        }
        precondition(current.scaleAttempts.count == 4)
        current.savedScale = 2.25
        while current.scaleAttempts.count < 5 { try await Task.sleep(for: .milliseconds(10)) }
        precondition(current.scaleAttempts.last == ScaleAttempt(trigger: "scale-retry", target: 2.25, finishedWorkers: 4))

        // An inactive console user skips without burning startup retries.
        current = State(selection: nil, scaleInactiveUser: true)
        _ = await perform(empty, on: queue)
        try await Task.sleep(for: .milliseconds(100))
        precondition(current.scaleAttempts.count == 1)

        // Superseding a queued console switch before dequeue must still restore scale.
        current = State(pauseDuringApply: true)
        queue.enqueue(.select(identifier: "test.short"))
        while current.events.last != "fresh" { try await Task.sleep(for: .milliseconds(10)) }
        queue.enqueue(.console(user: NSUserName()), trigger: "console-user-change")
        queue.enqueue(.reset)
        current.savedScale = 2.0
        current.pauseDuringApply = false
        await waitForIdle(queue)
        precondition(current.scaleAttempts == [ScaleAttempt(trigger: "console-user-change", target: 2.0, finishedWorkers: 2)])

        // A scale-only retry that becomes due during another operation must
        // wait for the worker and merge with any queued replay.
        current = State(selection: nil, pauseDuringReset: true, scaleFailures: 1)
        _ = await perform(empty, on: queue)
        queue.enqueue(.reset)
        while current.events.last != "reset" { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(100))
        precondition(current.scaleAttempts.count == 1)
        queue.enqueue(.replay)
        current.savedScale = 1.75
        current.pauseDuringReset = false
        await waitForIdle(queue)
        precondition(current.scaleAttempts.count == 2)
        precondition(current.scaleAttempts.last == ScaleAttempt(trigger: "replay", target: 1.75, finishedWorkers: 3))
        print("PASS bounded startup scale recovery without a theme, burst preservation and retry during reset")
    }

    static func checkConsoleRetries() async throws {
        let queue = CursorWorkQueue(consoleRetryDelay: .milliseconds(30))
        let console = CursorOperation.console(user: NSUserName())
        // Arrow already exists but a different cursor failed. A wake arriving
        // before the next attempt must never register an unprotected cursor.
        current = State(backupSucceeds: false)
        let partial = await perform(console, on: queue)
        let wake = await perform(.replay, trigger: "system-wake", on: queue)
        await waitForIdle(queue)
        precondition(partial == .retryBackup && wake == .skipped && current.events == ["probe", "backup"])
        precondition(current.scaleAttempts.map(\.trigger).contains("system-wake"))
        current.backupSucceeds = true
        while !current.events.contains("reapply") { try await Task.sleep(for: .milliseconds(10)) }
        await waitForIdle(queue)
        precondition(current.events == ["probe", "backup", "probe", "backup", "reapply"])
        precondition(current.scaleAttempts.last == ScaleAttempt(trigger: "console-user-change", target: 1.5, finishedWorkers: 2))
        let resumed = await perform(.replay, on: queue)
        precondition(resumed == .success)

        current = State(backupSucceeds: false)
        _ = await perform(console, on: queue)
        while current.events.filter({ $0 == "backup" }).count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        await waitForIdle(queue)
        try await Task.sleep(for: .milliseconds(100))
        let exhausted = await perform(.replay, on: queue)
        precondition(exhausted == .skipped && current.events == Array(repeating: ["probe", "backup"], count: 4).flatMap { $0 })

        for next in [CursorOperation.console(user: "next"), .select(identifier: "test.short"), .reset] {
            current = State(backupSucceeds: false)
            _ = await perform(console, on: queue)
            current.backupSucceeds = true
            _ = await perform(next, on: queue)
            let events = current.events
            try await Task.sleep(for: .milliseconds(100))
            precondition(current.events == events && events.filter { $0 == "backup" }.count == (next == .console(user: "next") ? 2 : 1))
        }
        current = State(backupSucceeds: false)
        _ = await perform(console, on: queue)
        current.selection = "test.short" // explicit selection in the main app
        try await Task.sleep(for: .milliseconds(100))
        let newSelection = await perform(.replay, on: queue)
        precondition(newSelection == .success && current.events == ["probe", "backup", "reapply"])
        print("PASS partial console backup, replay gate, bounded retries and superseding choices")
    }

    static func expect(_ op: CursorOperation, _ state: State, _ result: CursorResult, _ events: [String]) async {
        current = state
        let actual = await perform(op)
        precondition(actual == result && current.events == events, "\(op): \(actual), \(current.events)")
        switch op {
        case .startup, .replay, .console, .retry:
            precondition(current.scaleAttempts.count == 1 && current.scaleAttempts[0].target == state.savedScale)
            precondition(current.scaleAttempts[0].finishedWorkers == (state.exitDuringProbe ? 0 : 1))
        case .select, .appearance, .reset:
            precondition(current.scaleAttempts.isEmpty)
        }
    }

    // AppKit waits for the terminateLater reply in a modal run loop. The
    // main-actor task that requested termination cannot return in the meantime.
    static func finishInModalLoop(_ queue: CursorWorkQueue) {
        var finished = false
        precondition(queue.finishIfBusy { finished = true })
        precondition(!finished)
        current.pauseDuringApply = false
        let deadline = Date().addingTimeInterval(5)
        let timer = Timer(timeInterval: 0.02, repeats: true) { _ in }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        while !finished && Date() < deadline {
            RunLoop.main.run(mode: .modalPanel, before: deadline)
        }
        precondition(finished, "Worker did not finish in the modal run loop")
    }

    static func run() async throws {
        try await checkCatalog()
        try await checkScaleOrdering()
        try await checkScaleRecovery()
        let startLong = CursorOperation.startup(identifier: "test.long", resetToken: nil)
        await expect(startLong, State(firstLogin: true), .success, ["probe", "fresh", "handled"])
        await expect(startLong, State(), .success, ["probe", "reapply"])
        await expect(.startup(identifier: nil, resetToken: nil), State(selection: nil, firstLogin: true), .skipped, ["handled"])
        await expect(.replay, State(selection: nil), .skipped, [])
        await expect(.console(user: NSUserName()), State(selection: nil), .skipped, [])
        await expect(startLong, State(firstLogin: true, backupPresent: false), .success, ["probe", "fresh"])
        await expect(startLong, State(firstLogin: true, applySucceeds: false), .failed, ["probe", "fresh"])
        await expect(.startup(identifier: "missing", resetToken: nil), State(selection: "missing"), .failed, [])
        // Cross-process selection change before startup runs must skip rather than clobber the new target.
        await expect(startLong, State(selection: "test.short", firstLogin: true), .skipped, [])
        await expect(.console(user: NSUserName()), State(firstLogin: true), .success,
                     ["probe", "backup", "handled", "reapply"])
        await expect(.console(user: NSUserName()), State(firstLogin: true, backupSucceeds: false), .retryBackup,
                     ["probe", "backup"])
        await expect(.console(user: NSUserName()), State(), .success, ["probe", "backup", "reapply"])
        await expect(.console(user: NSUserName()), State(backupPresent: false), .success,
                     ["probe", "backup", "handled", "reapply"])
        // backupAllCursors returning YES without an Arrow backup must abort reapply.
        await expect(.console(user: NSUserName()), State(backupPresent: false, backupSucceeds: true, backupCreatesMarker: false), .retryBackup,
                     ["probe", "backup"])
        print("PASS first login, same-session restart, no selection, failed backup/apply and console switch")

        await expect(.select(identifier: "test.short"), State(), .success, ["fresh"])
        try await checkConsoleRetries()
        await expect(.select(identifier: "test.long"), State(), .success, ["probe", "reapply"])
        await expect(.appearance(identifier: "test.short"), State(), .success, ["fresh"])
        await expect(.appearance(identifier: "test.long"), State(), .skipped, ["probe"])
        await expect(.reset, State(), .success, ["reset"])
        await expect(.replay, State(changeDuringProbe: true), .skipped, ["probe"])
        // An abrupt worker exit must close the pipe and unblock the next job.
        await expect(.replay, State(exitDuringProbe: true), .failed, ["probe"])
        await expect(startLong, State(ipc: "connection-unavailable"), .retryIPC, ["probe", "reapply"])
        await expect(startLong, State(applySucceeds: false, ipc: "connection-unavailable"), .retryIPC,
                     ["probe", "reapply"])
        let retry = startLong.recovery(after: .retryIPC)!
        await expect(retry, State(selection: nil), .skipped, [])
        await expect(startLong, State(firstLogin: true, ipc: "readback-failed"),
                     .retryIPC, ["probe", "fresh", "handled"])
        await expect(retry, State(selection: nil, firstLogin: true), .skipped, [])
        await expect(startLong, State(firstLogin: true, applySucceeds: false, resetClearsSelection: false, ipc: "readback-failed"),
                     .retryIPC, ["probe", "fresh"])
        precondition(current.selection == "test.long")
        await expect(retry, State(ipc: "readback-failed"), .retryIPC, ["probe"])
        await expect(retry, State(ipc: "unsupported-interface"), .skipped, ["probe"])
        await expect(retry, State(selection: "test.short"), .skipped, [])
        let afterReset = startLong.recovery(after: .retryIPCAfterReset)!
        await expect(afterReset, State(selection: nil, resetToken: "user", firstLogin: true), .skipped, [])
        await expect(afterReset, State(selection: "test.short"), .skipped, [])
        await expect(startLong, State(firstLogin: true, applySucceeds: false, ipc: "readback-failed", scaleFailures: 1),
                     .retryIPCAfterReset, ["probe", "fresh"])
        precondition(current.selection == nil)
        current.ipc = "verified-native"
        current.applySucceeds = true
        current.savedScale = 2.5
        let recovered = await perform(afterReset)
        precondition(recovered == .success && current.selection == "test.long")
        precondition(current.events == ["probe", "fresh", "probe", "fresh", "handled"])
        precondition(current.scaleAttempts == [
            ScaleAttempt(trigger: "helper-startup", target: 1.5, finishedWorkers: 1),
            ScaleAttempt(trigger: "startup-retry", target: 2.5, finishedWorkers: 2)
        ])
        let generation = CursorWorkQueue.shared.selectionGeneration
        _ = await perform(.reset)
        precondition(generation != CursorWorkQueue.shared.selectionGeneration)
        let stale = await perform(retry)
        precondition(stale == .skipped && current.selection == nil)
        await expect(retry, State(firstLogin: true), .success, ["probe", "fresh", "handled"])
        await expect(retry, State(), .success, ["probe", "reapply"])
        print("PASS menu, appearance, reset, stale selection and transient IPC recovery")

        current = State()
        var checks = 0
        let cancelled = await perform(.select(identifier: "test.long")) {
            checks += 1
            return checks == 1
        }
        precondition(cancelled == .skipped && checks == 2 && current.events == ["probe"])
        current = State()
        for _ in 0..<20 { CursorWorkQueue.shared.enqueue(.replay) }
        let last = await perform(.reset)
        precondition(last == .success && current.events == ["probe", "reapply", "reset"])
        precondition(current.scaleAttempts == [ScaleAttempt(trigger: "replay", target: 1.5, finishedWorkers: 2)])
        print("PASS worker permission, cancellation, replay coalescing and serial reset")

        let queue = CursorWorkQueue()
        var checksRun: [String] = []
        queue.checkAppearanceWhenIdle { checksRun.append("idle") }
        current = State()
        await withCheckedContinuation { done in
            queue.enqueue(.replay)
            queue.checkAppearanceWhenIdle { checksRun.append("obsolete") }
            queue.checkAppearanceWhenIdle {
                precondition(current.events.last == "reapply")
                checksRun.append("latest")
                done.resume()
            }
        }
        await withCheckedContinuation { done in
            queue.enqueue(.replay)
            queue.checkAppearanceWhenIdle { checksRun.append("superseded") }
            queue.enqueue(.reset, completion: { _ in done.resume() })
        }
        precondition(checksRun == ["idle", "latest"] && current.events.last == "reset")
        print("PASS latest appearance after registration and manual reset precedence")

        // Once registration starts, quitting must wait for that worker and
        // discard queued work. Use a file barrier instead of a timing assumption.
        current = State(pauseDuringApply: true)
        precondition(!queue.finishIfBusy { preconditionFailure("idle queue") })
        var result: CursorResult?
        queue.enqueue(.replay, completion: { result = $0 })
        queue.enqueue(.reset)
        while current.events.last != "reapply" {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        precondition(result == nil)
        finishInModalLoop(queue)
        precondition(result == .success && current.events == ["probe", "reapply"])
        precondition(current.scaleAttempts == [ScaleAttempt(trigger: "replay", target: 1.5, finishedWorkers: 1)])
        print("PASS early worker exit, queue recovery and modal termination during apply")
    }
}

enum MousecapeHelperApp {
    static func main() {
        DispatchQueue.global().asyncAfter(deadline: .now() + 45) { fatalError("Helper tests timed out") }
        Task { @MainActor in
            do {
                try await Fixture.run()
                exit(0)
            } catch {
                print("Helper test error: \(error)")
                exit(1)
            }
        }
        RunLoop.main.run()
    }
}

func MCExplicitResetToken() -> String? { Fixture.current.resetToken }
func MCWorkerSelection() -> String? { Fixture.current.selection }
func MCLoginSessionNeedsSetup() -> Bool { Fixture.current.firstLogin }
func MCMarkLoginSessionHandled() { Fixture.current.events.append("handled") }
func MCSystemBackupExists() -> Bool { Fixture.current.backupPresent }
func appliedCapePathForUser(_ user: String) -> String? {
    Fixture.current.selection.flatMap { CapeMetadata.url(for: $0)?.path }
}
func MCWorkerPrepareIPC() -> String {
    Fixture.current.events.append("probe")
    if Fixture.current.exitDuringProbe { _exit(23) }
    if Fixture.current.changeDuringProbe { Fixture.current.selection = "test.short" }
    return Fixture.current.ipc
}
func backupAllCursors() -> Bool {
    if Fixture.current.backupSucceeds && Fixture.current.backupCreatesMarker {
        Fixture.current.backupPresent = true
    }
    Fixture.current.events.append("backup")
    return Fixture.current.backupSucceeds
}
func resetAllCursors() {
    Fixture.current.selection = nil
    Fixture.current.resetToken = "user"
    Fixture.current.events.append("reset")
    for _ in 0..<500 {
        if !Fixture.current.pauseDuringReset { break }
        Thread.sleep(forTimeInterval: 0.01)
    }
}
func MCWorkerApplyCape(_ data: Data, _ reapply: Bool, _ didReset: inout Bool) -> Bool {
    Fixture.current.events.append(reapply ? "reapply" : "fresh")
    for _ in 0..<500 {
        if !Fixture.current.pauseDuringApply { break }
        Thread.sleep(forTimeInterval: 0.01)
    }
    didReset = !reapply && Fixture.current.resetClearsSelection
    if didReset { Fixture.current.selection = nil }
    if Fixture.current.applySucceeds {
        let plist = try! PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        Fixture.current.selection = plist["Identifier"] as? String
    }
    return Fixture.current.applySucceeds
}
enum MCScaleRestoreStatus: Int {
    case failed = 0
    case restored = 1
    case inactiveUser = 2
}

func MCWorkerSyncSelection() {}
func MCWorkerRestoreCursorScale(_ trigger: String) -> MCScaleRestoreStatus {
    var state = Fixture.current
    state.scaleAttempts.append(.init(trigger: trigger, target: state.savedScale, finishedWorkers: state.finishedWorkers))
    if state.scaleInactiveUser {
        Fixture.current = state
        return .inactiveUser
    }
    let success = state.scaleFailures == 0
    if !success { state.scaleFailures -= 1 }
    Fixture.current = state
    return success ? .restored : .failed
}
func MCLoggerStart() {}
func MCLoggerClose() { Fixture.current.finishedWorkers += 1 }
nonisolated func MCLoggerWriteString(_ message: String) {}
func debugLog(_ message: @autoclosure () -> String) {}
