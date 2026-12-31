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
    private static let consoleRetryLimit = 3
    private let consoleRetryDelay: Duration
    private var consoleRetry: Task<Void, Never>?
    private var consoleGeneration: UInt = 0
    private var consoleBackupPending: Check?
    private var pendingScaleTrigger: String?
    private var scaleRetriesRemaining = 0
    private let scaleRetryDelay: Duration
    private var scaleRetry: Task<Void, Never>?

    init(consoleRetryDelay: Duration = .seconds(2), scaleRetryDelay: Duration = .seconds(3)) {
        self.consoleRetryDelay = consoleRetryDelay
        self.scaleRetryDelay = scaleRetryDelay
    }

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
                 trigger: String? = nil,
                 isCurrent: @escaping Check = { true },
                 completion: @escaping (CursorResult) -> Void = { _ in }) {
        guard shutdown == nil else { return }
        switch operation {
        case .select, .reset:
            cancelConsoleRetry()
            selectionGeneration &+= 1
            // An explicit user choice supersedes a queued appearance change.
            pendingAppearanceCheck = nil
        case .console:
            cancelConsoleRetry()
            pendingScaleTrigger = trigger ?? operation.scaleTrigger
            consoleBackupPending = isCurrent
            let generation = consoleGeneration
            enqueueConsole(operation, retries: Self.consoleRetryLimit, isCurrent: { [weak self] in
                self?.consoleGeneration == generation && self?.waitingForBackup() == true
            }, completion: completion)
            return
        case .replay:
            // A successful console worker already replays the latest selection.
            // Check again at the pipe in case a switch arrived during a probe.
            pendingScaleTrigger = trigger ?? operation.scaleTrigger
            guard !waitingForBackup() else {
                // Missing backups block registration, not scale recovery.
                scheduleDrain()
                completion(.skipped)
                return
            }
            if pending.last?.operation == .replay { completion(.skipped); return }
            submit(operation, isCurrent: { [weak self] in
                self?.waitingForBackup() == false && isCurrent()
            }, completion: completion)
            return
        default:
            break
        }
        submit(operation, isCurrent: isCurrent, completion: completion)
    }

    private func cancelConsoleRetry() {
        consoleGeneration &+= 1
        consoleRetry?.cancel()
        consoleRetry = nil
        consoleBackupPending = nil
    }

    private func waitingForBackup() -> Bool {
        guard let consoleBackupPending else { return false }
        if consoleBackupPending() { return true }
        cancelConsoleRetry()
        return false
    }

    private func enqueueConsole(_ operation: CursorOperation, retries: Int, isCurrent: @escaping Check,
                                completion: @escaping (CursorResult) -> Void) {
        submit(operation, isCurrent: isCurrent) { [weak self] result in
            defer { completion(result) }
            guard let self, isCurrent(), self.shutdown == nil else { return }
            guard result == .retryBackup else {
                self.consoleBackupPending = nil
                return
            }
            // A choice made in the main app does not increment the Helper's
            // generation. Invalidate the retry and its replay gate together.
            if retries == Self.consoleRetryLimit, let pending = self.consoleBackupPending {
                let selection = MCWorkerSelection()
                let token = MCExplicitResetToken()
                self.consoleBackupPending = {
                    pending() && MCWorkerSelection() == selection && MCExplicitResetToken() == token
                }
            }
            // Fail closed even after exhausting retries. A new console event
            // or an explicit choice starts a new generation.
            guard retries > 0 else { return }
            let delay = self.consoleRetryDelay
            self.consoleRetry = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: delay) } catch { return }
                guard let self, isCurrent(), self.shutdown == nil else { return }
                self.enqueueConsole(operation, retries: retries - 1, isCurrent: isCurrent, completion: { _ in })
            }
        }
    }

    private func submit(_ operation: CursorOperation, isCurrent: @escaping Check,
                        completion: @escaping (CursorResult) -> Void) {
        pending.append(Job(operation: operation, isCurrent: isCurrent, completion: completion))
        scheduleDrain()
    }

    private func scheduleDrain() {
        guard !running else { return }
        running = true
        Self.onMainRunLoop { self.startNext() }
    }

    // Run on the same serial queue after waitUntilExit, before declaring it
    // idle. A display burst can span both an active and a pending replay.
    // Only the trigger is queued. The bridge synchronizes preferences now.
    private func restoreScaleIfNeeded() {
        guard let trigger = pendingScaleTrigger else { return }
        pendingScaleTrigger = nil
        let status = MCWorkerRestoreCursorScale(trigger)
        if status == .restored || status == .inactiveUser {
            scaleRetry?.cancel()
            scaleRetry = nil
            scaleRetriesRemaining = 0
            return
        }

        // Keep an already-armed startup timer intact so rapid failing display
        // bursts cannot cancel it or exhaust the retry budget before it fires.
        guard shutdown == nil, scaleRetry == nil, scaleRetriesRemaining > 0 else { return }
        scaleRetriesRemaining -= 1
        let delay = scaleRetryDelay
        scaleRetry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !Task.isCancelled, self.shutdown == nil else { return }
            self.scaleRetry = nil
            self.pendingScaleTrigger = self.pendingScaleTrigger ?? "scale-retry"
            self.scheduleDrain()
        }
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
            let isCurrent = job.isCurrent()
            // Startup still owns the initial scale if a selection superseded
            // its theme. A stale IPC or backup retry owns no new work.
            if job.operation.isStartup { scaleRetriesRemaining = 3 }
            if isCurrent || job.operation.isStartup {
                pendingScaleTrigger = pendingScaleTrigger ?? job.operation.scaleTrigger
            }
            guard isCurrent else {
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
        restoreScaleIfNeeded()
        running = false
        let check = pendingAppearanceCheck
        pendingAppearanceCheck = nil
        if let shutdown { shutdown() } else { check?() }
    }

    /// Allow an already-committed operation to restore the pointer and
    /// synchronize preferences before the login item terminates.
    func finishIfBusy(_ completion: @escaping () -> Void) -> Bool {
        cancelConsoleRetry()
        scaleRetry?.cancel()
        scaleRetry = nil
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
