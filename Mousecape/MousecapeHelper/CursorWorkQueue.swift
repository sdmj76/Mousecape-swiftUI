//
//  CursorWorkQueue.swift
//  MousecapeHelper
//

import AppKit
import Darwin

/// A fresh apply owns reset, backup and registration as one operation. Do not
/// start another worker (including a reset) until the previous one has exited.
@MainActor
final class CursorWorkQueue {
    static let shared = CursorWorkQueue()

    typealias Check = @MainActor @Sendable () -> Bool
    private struct Job {
        let operation: CursorOperation
        let isCurrent: Check
        let completion: (CursorResult) -> Void
    }

    private var pending: [Job] = []
    private var running = false
    private(set) var selectionGeneration: UInt = 0
    private var pendingAppearanceCheck: (() -> Void)?
    private var shutdown: (() -> Void)?

    // An apply can be past its cancellation point but still publishing the
    // previous selection. Resolve the latest appearance after it finishes.
    func checkAppearanceWhenIdle(_ check: @escaping () -> Void) {
        guard shutdown == nil else { return }
        if running {
            pendingAppearanceCheck = check
        } else {
            check()
        }
    }

    func enqueue(_ operation: CursorOperation,
                 isCurrent: @escaping Check = { true },
                 completion: @escaping (CursorResult) -> Void = { _ in }) {
        guard shutdown == nil else { return }
        switch operation {
        case .select, .reset:
            selectionGeneration &+= 1
            // An explicit user choice supersedes a queued appearance change.
            pendingAppearanceCheck = nil
        default:
            break
        }
        // Display reconfigurations can produce many callbacks. One trailing
        // replay is enough, and will resolve the latest saved selection.
        if operation == .replay, pending.last?.operation == .replay { return }
        pending.append(Job(operation: operation, isCurrent: isCurrent, completion: completion))
        guard !running else { return }
        running = true
        Self.onMainRunLoop { self.startNext() }
    }

    // terminateLater runs a nested AppKit event loop. It may be inside an
    // existing main-queue task, so a new task or main.sync can deadlock there.
    private nonisolated static func onMainRunLoop(_ action: @escaping @MainActor @Sendable () -> Void) {
        RunLoop.main.perform(inModes: [.default, .modalPanel, .eventTracking]) {
            MainActor.assumeIsolated { action() }
        }
    }

    private func startNext() {
        while !pending.isEmpty {
            let job = pending.removeFirst()
            guard job.isCurrent() else {
                job.completion(.skipped)
                continue
            }
            start(job.operation, isCurrent: job.isCurrent) { result in
                debugLog("Cursor worker | operation=\(job.operation) result=\(result)")
                job.completion(result)
                self.startNext()
            }
            return
        }
        running = false
        let check = pendingAppearanceCheck
        pendingAppearanceCheck = nil
        if let shutdown { shutdown() } else { check?() }
    }

    /// Allow an already-committed operation to restore the pointer and
    /// synchronize preferences before the login item terminates.
    func finishIfBusy(_ completion: @escaping () -> Void) -> Bool {
        guard running else { return false }
        shutdown = completion
        pending.removeAll()
        return true
    }

    private func start(_ operation: CursorOperation, isCurrent: @escaping Check,
                       completion: @escaping @MainActor @Sendable (CursorResult) -> Void) {
        guard let executable = Bundle.main.executableURL,
              let encoded = try? JSONEncoder().encode(operation) else {
            completion(.failed)
            return
        }
        let arguments = [CursorWorker.argument, String(decoding: encoded, as: UTF8.self)]
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let ready = Pipe()
            let permission = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = ready
            process.standardInput = permission
            let writer = permission.fileHandleForWriting
            // A worker may exit before the parent can reply.
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            do {
                try process.run()
            } catch {
                MCLoggerWriteString("Cursor worker launch failed: \(error)")
                Self.onMainRunLoop { completion(.failed) }
                return
            }
            if (try? ready.fileHandleForReading.read(upToCount: 1)) == Data([1]) {
                Self.onMainRunLoop {
                    defer { try? writer.close() }
                    guard self.shutdown == nil, isCurrent() else { return }
                    try? writer.write(contentsOf: Data([1]))
                }
            } else {
                try? writer.close()
            }
            process.waitUntilExit()
            let status = process.terminationReason == .exit ? CursorResult(rawValue: process.terminationStatus) : nil
            Self.onMainRunLoop { completion(status ?? .failed) }
        }
    }
}
