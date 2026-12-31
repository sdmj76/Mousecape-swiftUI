//
//  CursorWorker.swift
//  MousecapeHelper
//

import SwiftUI
import Darwin

/// Private operations for the Helper's own executable. Never accept a path
/// from the command line. Resolve the selection inside the worker at execution.
nonisolated enum CursorOperation: Codable, Equatable, Sendable {
    case startup(identifier: String?, resetToken: String?)
    case replay
    case console(user: String)
    case retry(identifier: String, resetToken: String?, allowEmpty: Bool = false)
    case select(identifier: String)
    case appearance(identifier: String)
    case reset

    var isStartup: Bool {
        if case .startup = self { return true }
        return false
    }

    var isRetry: Bool {
        if case .retry = self { return true }
        return false
    }

    // The parent restores the scale after the worker exits, including when
    // there was no theme to apply. Menu operations alone preserve session scale.
    var scaleTrigger: String? {
        switch self {
        case .startup: return "helper-startup"
        case .retry: return "startup-retry"
        case .console: return "console-user-change"
        case .replay: return "replay"
        case .select, .appearance, .reset: return nil
        }
    }

    @MainActor func stillCurrent(_ selection: String?) -> Bool {
        switch self {
        case .startup(let identifier, let token):
            return selection == identifier && MCExplicitResetToken() == token
        case .retry(let identifier, let token, let allowEmpty):
            return (selection == identifier || (allowEmpty && selection == nil)) && MCExplicitResetToken() == token
        default:
            return true
        }
    }

    func recovery(after result: CursorResult) -> CursorOperation? {
        guard case .startup(let identifier?, let token) = self,
              result == .retryIPC || result == .retryIPCAfterReset else { return nil }
        return .retry(identifier: identifier, resetToken: token, allowEmpty: result == .retryIPCAfterReset)
    }
}

nonisolated enum CursorResult: Int32, Sendable {
    case success
    case failed
    case skipped
    case retryIPC
    case retryIPCAfterReset
    case retryBackup
}

@main
enum HelperEntryPoint {
    static func main() {
        let args = CommandLine.arguments
        if args.dropFirst().first == CursorWorker.argument {
            // No SwiftUI scene, single-instance check, observers for session
            // changes or login-item startup in a worker.
            guard args.count == 3,
                  let operation = try? JSONDecoder().decode(CursorOperation.self, from: Data(args[2].utf8))
            else { exit(EXIT_FAILURE) }
            let result = autoreleasepool {
                MCLoggerStart()
                defer { MCLoggerClose() }
                return CursorWorker.perform(operation)
            }
            exit(result.rawValue)
        }
        MousecapeHelperApp.main()
    }
}

enum CursorWorker {
    static let argument = "--mousecape-cursor-worker"

    /// Only the small control exchange goes through the pipes. The worker
    /// performs all plist inspection, image processing and registration.
    private static func mayCommit() -> Bool {
        do {
            try FileHandle.standardOutput.write(contentsOf: Data([1]))
            return try FileHandle.standardInput.read(upToCount: 1) == Data([1])
        } catch {
            return false
        }
    }

    private static func capeURL(for operation: CursorOperation) -> URL? {
        switch operation {
        case .select(let identifier), .appearance(let identifier):
            return CapeMetadata.url(for: identifier)
        case .console(let user):
            return appliedCapePathForUser(user).map { URL(fileURLWithPath: $0) }
        case .retry(let identifier, _, _):
            return CapeMetadata.url(for: identifier)
        case .startup(let identifier, _):
            return identifier.flatMap(CapeMetadata.url(for:))
        case .replay:
            return appliedCapePathForUser(NSUserName()).map { URL(fileURLWithPath: $0) }
        case .reset:
            return nil
        }
    }

    static func perform(_ operation: CursorOperation) -> CursorResult {
        let selection = MCWorkerSelection()
        if operation == .reset {
            guard mayCommit() else { return .skipped }
            resetAllCursors()
            MCWorkerSyncSelection()
            return MCWorkerSelection() == nil ? .success : .failed
        }

        guard operation.stillCurrent(selection) else { return .skipped }
        let firstLogin = (operation.isStartup || operation.isRetry) && MCLoginSessionNeedsSetup()
        guard let url = capeURL(for: operation) else {
            // Even an empty first login must not cause a later restart to reset
            // a theme the user has since applied.
            if operation.isStartup && firstLogin && mayCommit() && operation.stillCurrent(MCWorkerSelection()) {
                MCMarkLoginSessionHandled()
            }
            return .skipped
        }
        let file = url.resolvingSymlinksInPath().standardizedFileURL
        guard file.pathExtension == "cape", FileManager.default.isReadableFile(atPath: file.path),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe)
        else { return .failed }

        // If a legacy plist cannot be decoded as typed metadata, err on the
        // side of probing. The existing ObjC reader owns actual registration.
        let needsIPC = (try? CapeMetadata.containsLongAnimation(in: data)) ?? true
        let status = needsIPC ? MCWorkerPrepareIPC() : "not-needed"
        let transient = status == "connection-unavailable" || status == "readback-failed"
        if operation.isRetry && !status.hasPrefix("verified-") {
            return transient ? .retryIPC : .skipped
        }

        // A menu/reset, appearance change or another application can supersede
        // the target while the live probe is running.
        guard mayCommit(), MCWorkerSelection() == selection, operation.stillCurrent(selection) else { return .skipped }

        let reapply: Bool
        switch operation {
        case .select(let identifier):
            reapply = selection == identifier
        case .appearance(let identifier):
            guard selection != identifier else { return .skipped }
            reapply = false
        case .startup, .retry:
            // A failed startup may have left this session without backups.
            // A verified retry must then run the full setup before applying.
            reapply = !firstLogin
        case .console:
            // Arrow can survive a partial backup. The per-cursor pass skips
            // existing originals and must succeed on every attempt.
            let needsSetup = MCLoginSessionNeedsSetup() || !MCSystemBackupExists()
            guard backupAllCursors(), MCSystemBackupExists() else { return .retryBackup }
            if needsSetup { MCMarkLoginSessionHandled() }
            guard MCWorkerSelection() == selection else { return .skipped }
            reapply = true
        case .replay:
            reapply = true
        case .reset:
            return .failed
        }

        var didReset = false
        let success = MCWorkerApplyCape(data, reapply, &didReset)
        MCWorkerSyncSelection()
        if firstLogin && success && MCSystemBackupExists() {
            MCMarkLoginSessionHandled()
        }
        debugLog("Worker apply | operation=\(operation) ipc=\(status) mode=\(reapply ? "reapply" : "fresh") success=\(success)")
        // With no WindowServer connection even the 24-frame copy may fail.
        if operation.isStartup && transient {
            if !success && !reapply && didReset && MCWorkerSelection() == nil {
                return .retryIPCAfterReset
            }
            return .retryIPC
        }
        return success ? .success : .failed
    }
}
