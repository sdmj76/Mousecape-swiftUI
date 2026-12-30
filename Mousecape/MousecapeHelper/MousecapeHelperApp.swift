//
//  MousecapeHelperApp.swift
//  MousecapeHelper
//
//  Created by Claude Code on 2026-03-06.
//

import SwiftUI

// MARK: - Menu Bar Visibility State

/// Shared state for menu bar icon visibility, controlled by main app via CFPreferences + DistributedNotification
@Observable
@MainActor
class MenuBarState {
    static let shared = MenuBarState()
    var isVisible: Bool = true

    init() {
        isVisible = Self.readFromPreferences()
    }

    func updateFromPreferences() {
        isVisible = Self.readFromPreferences()
    }

    private static func readFromPreferences() -> Bool {
        // Synchronize to flush latest values from disk
        CFPreferencesSynchronize(
            "com.sdmj76.Mousecape" as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        let value = CFPreferencesCopyValue(
            "launchHelperWithApp" as CFString,
            "com.sdmj76.Mousecape" as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        let result = (value as? NSNumber)?.boolValue ?? true
        debugLog("Menu bar visibility read: \(result)")
        return result
    }
}

// MARK: - Automatic Appearance Cape Switching

@MainActor
final class AppearanceCapeSwitcher: NSObject {
    static let shared = AppearanceCapeSwitcher()

    private enum AppearanceSlot {
        case light
        case dark
    }

    private struct Configuration: Equatable {
        let isEnabled: Bool
        let lightIdentifier: String?
        let darkIdentifier: String?
    }

    private let domain = "com.sdmj76.Mousecape" as CFString
    private let preferencesChangedNotification = "com.sdmj76.Mousecape.preferencesChanged" as CFString
    private var isStarted = false
    private var cfObserverContext: UnsafeMutableRawPointer?
    private var applyToken = 0

    private override init() {
        super.init()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        cfObserverContext = Unmanaged.passUnretained(self).toOpaque()

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemAppearanceChanged),
            name: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil
        )

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            cfObserverContext,
            { _, observer, _, _, _ in
                guard let observer = observer else { return }
                let switcher = Unmanaged<AppearanceCapeSwitcher>.fromOpaque(observer).takeUnretainedValue()
                Task { @MainActor in
                    // The writer owns the apply. A reset during a fresh
                    // apply also posts this notification.
                    switcher.cancelPendingApply()
                }
            },
            preferencesChangedNotification,
            nil,
            .deliverImmediately
        )

        debugLog("Appearance cape switcher started")
        applyMatchingCape(reason: "startup")
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        if let context = cfObserverContext {
            CFNotificationCenterRemoveObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                context,
                CFNotificationName(preferencesChangedNotification),
                nil
            )
        }
    }

    @objc private func systemAppearanceChanged() {
        cancelPendingApply()
        CursorWorkQueue.shared.checkAppearanceWhenIdle { [weak self] in
            self?.applyMatchingCape(reason: "system appearance changed")
        }
    }

    func cancelPendingApply() {
        applyToken += 1
    }

    private func applyMatchingCape(reason: String) {
        let configuration = readConfiguration()
        guard configuration.isEnabled else {
            debugLog("Appearance cape switcher skipped (\(reason)): disabled")
            return
        }

        let slot = currentAppearanceSlot
        let choices = slot == .dark
            ? [configuration.darkIdentifier, configuration.lightIdentifier]
            : [configuration.lightIdentifier, configuration.darkIdentifier]
        applyToken += 1
        let token = applyToken
        Task { [weak self] in
            let candidate = await Task.detached { CapeMetadata.preferredIdentifier(choices) }.value
            guard let self, self.applyToken == token, let target = candidate else { return }
            CursorWorkQueue.shared.enqueue(.appearance(identifier: target), isCurrent: { [weak self] in
                guard let self, self.applyToken == token else { return false }
                return self.readConfiguration() == configuration && self.currentAppearanceSlot == slot &&
                    self.readString(forKey: "MCAppliedCursor") != target
            }) { result in
                debugLog("Appearance cape switcher | target=\(target) reason=\(reason) result=\(result)")
            }
        }
    }

    private var currentAppearanceSlot: AppearanceSlot {
        if UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" {
            return .dark
        }

        return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }

    private func readConfiguration() -> Configuration {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return Configuration(
            isEnabled: readBool(forKey: "MCAutoAppearanceCapeEnabled"),
            lightIdentifier: readString(forKey: "MCLightAppearanceCape"),
            darkIdentifier: readString(forKey: "MCDarkAppearanceCape")
        )
    }

    private func readString(forKey key: String) -> String? {
        CFPreferencesCopyValue(
            key as CFString,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        ) as? String
    }

    private func readBool(forKey key: String) -> Bool {
        let value = CFPreferencesCopyValue(
            key as CFString,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )

        if let boolValue = value as? Bool {
            return boolValue
        }
        return (value as? NSNumber)?.boolValue ?? false
    }
}

// MARK: - App

struct MousecapeHelperApp: App {
    @NSApplicationDelegateAdaptor(HelperAppDelegate.self) var appDelegate
    @StateObject private var cursorState = CursorState()
    @State private var menuBarState = MenuBarState.shared

    var body: some Scene {
        @Bindable var state = menuBarState
        MenuBarExtra("Mousecape", image: "MenuBarIcon", isInserted: $state.isVisible) {
            MenuBarContentView()
                .environmentObject(cursorState)
                .onAppear {
                    // Refresh state when menu opens
                    cursorState.refresh()
                }
        }
        .onChange(of: menuBarState.isVisible) { _, _ in
            cursorState.refresh()
        }
    }
}

// MARK: - App Delegate

class HelperAppDelegate: NSObject, NSApplicationDelegate {
    private var sessionMonitorStatus = "not-started"

    func applicationDidFinishLaunching(_ notification: Notification) {
        MCLoggerStart()
        debugLog("MousecapeHelper started")

        // Single instance check — exit if another Helper is already running
        let myPID = ProcessInfo.processInfo.processIdentifier
        let myBundleID = Bundle.main.bundleIdentifier ?? "com.sdmj76.MousecapeHelper"
        let runningApps = NSWorkspace.shared.runningApplications
        let duplicate = runningApps.first { app in
            app.bundleIdentifier == myBundleID && app.processIdentifier != myPID
        }
        if let duplicate {
            debugLog("Helper startup | status=duplicate existing_pid=\(duplicate.processIdentifier)")
            NSApp.terminate(nil)
            return
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleDebugModeChanged),
            name: NSNotification.Name("com.sdmj76.Mousecape.debugModeChanged"),
            object: nil
        )

        // Listen for menu bar visibility changes from main app
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleMenuBarVisibilityChanged),
            name: NSNotification.Name("com.sdmj76.Mousecape.menuBarVisibilityChanged"),
            object: nil
        )

        sessionMonitorStatus = String(cString: startSessionMonitorWithReplay { @Sendable trigger, consoleUser in
            // CoreGraphics can deliver display callbacks off the main thread.
            Task { @MainActor in
                let operation = consoleUser.map { CursorOperation.console(user: $0) } ?? .replay
                debugLog("Session apply | trigger=\(trigger) stage=queued")
                let generation = CursorWorkQueue.shared.selectionGeneration
                CursorWorkQueue.shared.enqueue(operation, completion: { result in
                    if let consoleUser, result == .failed, !MCSystemBackupExists() {
                        Self.scheduleConsoleRetry(user: consoleUser, generation: generation, attempts: 3)
                    }
                })
            }
        })
        debugLog("Helper startup | session_monitor=\(sessionMonitorStatus)")

        let generation = CursorWorkQueue.shared.selectionGeneration
        let selection = MCWorkerSelection()
        let resetToken = MCExplicitResetToken()
        let startup = CursorOperation.startup(identifier: selection, resetToken: resetToken)
        CursorWorkQueue.shared.enqueue(startup, isCurrent: {
            CursorWorkQueue.shared.selectionGeneration == generation && startup.stillCurrent(MCWorkerSelection())
        }, completion: { [weak self] result in
            AppearanceCapeSwitcher.shared.start()
            if result == .retryIPC, let selection {
                self?.scheduleRecovery(.retry(identifier: selection, resetToken: resetToken), generation: generation, attempts: 3)
            }
        })
    }

    // Console switches can momentarily lack a readable system cursor for backup.
    private static func scheduleConsoleRetry(user: String, generation: UInt, attempts: Int) {
        guard attempts > 0 else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            CursorWorkQueue.shared.enqueue(.console(user: user), isCurrent: {
                CursorWorkQueue.shared.selectionGeneration == generation
            }, completion: { result in
                if result == .failed, !MCSystemBackupExists() {
                    Self.scheduleConsoleRetry(user: user, generation: generation, attempts: attempts - 1)
                }
            })
        }
    }

    // An early login may have no usable WindowServer connection. Each retry
    // probes in its own process and replays only after a verified result.
    private func scheduleRecovery(_ retry: CursorOperation, generation: UInt, attempts: Int) {
        guard attempts > 0 else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            CursorWorkQueue.shared.enqueue(retry, isCurrent: {
                CursorWorkQueue.shared.selectionGeneration == generation && retry.stillCurrent(MCWorkerSelection())
            }, completion: { result in
                if result == .retryIPC { self?.scheduleRecovery(retry, generation: generation, attempts: attempts - 1) }
            })
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let waiting = CursorWorkQueue.shared.finishIfBusy {
            sender.reply(toApplicationShouldTerminate: true)
        }
        return waiting ? .terminateLater : .terminateNow
    }

    @objc private func handleDebugModeChanged() {
        // The shared logger's observer updates its enabled state on the main queue.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            debugLog("Helper diagnostics | session_monitor=\(sessionMonitorStatus)")
        }
    }

    @objc private func handleMenuBarVisibilityChanged() {
        DispatchQueue.main.async {
            MenuBarState.shared.updateFromPreferences()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        debugLog("MousecapeHelper terminating")
        MCLoggerClose()
    }
}
