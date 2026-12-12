//
//  MousecapeHelperApp.swift
//  MousecapeHelper
//
//  Created by Claude Code on 2026-03-06.
//

import SwiftUI
import ServiceManagement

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

// MARK: - IPC Preparation / Recovery

/// Shared IPC preparation for Helper-initiated applies. A cold capability probe is
/// run on a background task so it never blocks the menu bar or an appearance
/// switch on the main thread.
@MainActor
enum HelperIPCPreparation {
    private static var lastRecoveryAttempt: TimeInterval?

    static func prepareIfNeeded(for capePath: String) async {
        let cachedStatus = MCIPCachedRegistrationStatus()
        if let cachedStatus {
            // Verified and permanent failures need no preparation. Transient
            // failures may be retried, but only for capes that need the result.
            if cachedStatus.hasPrefix("verified-") { return }
            if cachedStatus != "connection-unavailable" && cachedStatus != "readback-failed" {
                return
            }
        }

        // The plist can be large; keep the inspection off the main thread too.
        let hasLongAnimation = await Task.detached(priority: .utility) {
            MCCapeContainsLongAnimationAtPath(capePath)
        }.value
        guard hasLongAnimation else { return }

        if cachedStatus == nil {
            await runPreparation(forceRecheck: false)
            return
        }

        // A menu/appearance apply is a user-visible action, so it may also recover
        // a transient probe failure. Throttle it so repeated applies do not probe
        // WindowServer every time; unsupported-interface is permanent.
        // Wall-clock time is intentional: systemUptime pauses during sleep, which
        // would suppress the first recovery attempt after waking from a long sleep.
        let now = Date().timeIntervalSinceReferenceDate
        if let lastRecoveryAttempt = lastRecoveryAttempt, now - lastRecoveryAttempt < 30 {
            return
        }
        lastRecoveryAttempt = now
        debugLog("IPC recovery probe | previous_status=\(cachedStatus ?? "unknown") trigger=apply")
        await runPreparation(forceRecheck: true)
    }

    private static func runPreparation(forceRecheck: Bool) async {
        await Task.detached(priority: .utility) {
            if forceRecheck {
                MCIPCRegistrationStatus(true)
            } else {
                MCIPCPrepareForLongAnimations()
            }
        }.value
    }

    /// Reapply the currently selected cape after a successful capability retry.
    /// Only long-animation capes need this; short capes are unaffected by the
    /// 24-frame compatibility path.
    static func reapplyCurrentCapeIfNeeded(reason: String) {
        guard MCIPCachedRegistrationStatus()?.hasPrefix("verified-") == true else { return }
        guard let path = appliedCapePathForUser(NSUserName()),
              MCCapeContainsLongAnimationAtPath(path) else { return }

        let success = path.withCString { ApplyCapeAtPathReapply($0) }
        debugLog("IPC recovery reapply | reason=\(reason) file=\(path) status=\(success ? "success" : "failed")")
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
    private var lastConfiguration: Configuration?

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
                    switcher.applyMatchingCape(reason: "preferences changed", preferencesOnly: true)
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
        applyMatchingCape(reason: "system appearance changed")
    }

    func cancelPendingApply() {
        applyToken += 1
    }

    private func applyMatchingCape(reason: String, preferencesOnly: Bool = false) {
        let configuration = readConfiguration()
        let configurationChanged = configuration != lastConfiguration
        lastConfiguration = configuration
        // Reset posts the same Darwin notification as a binding change. Leave
        // the default cursor in place until the appearance or binding changes.
        if preferencesOnly, !configurationChanged, readString(forKey: "MCAppliedCursor") == nil {
            cancelPendingApply()
            return
        }
        guard configuration.isEnabled else {
            debugLog("Appearance cape switcher skipped (\(reason)): disabled")
            return
        }

        guard let target = resolvedTarget(from: configuration, for: currentAppearanceSlot) else {
            debugLog("Appearance cape switcher skipped (\(reason)): no configured cape is available")
            return
        }

        let currentIdentifier = readString(forKey: "MCAppliedCursor")
        guard currentIdentifier != target.identifier else {
            debugLog("Appearance cape switcher skipped (\(reason)): \(target.identifier) is already applied")
            return
        }

        applyToken += 1
        let token = applyToken
        Task { @MainActor [weak self] in
            guard let self else { return }
            await HelperIPCPreparation.prepareIfNeeded(for: target.path)

            // A newer appearance/preferences event supersedes this task.
            guard self.applyToken == token else { return }

            // The appearance or the selected cape may have changed while the
            // background preparation was running; only apply the still-current target.
            let latestConfiguration = self.readConfiguration()
            guard latestConfiguration.isEnabled,
                  let latestTarget = self.resolvedTarget(from: latestConfiguration, for: self.currentAppearanceSlot),
                  latestTarget.identifier == target.identifier,
                  self.readString(forKey: "MCAppliedCursor") != latestTarget.identifier else {
                return
            }

            // A different cape needs fresh mode (reset + backup), matching the
            // main app's identifier-based dispatch. Reapply is reserved for the
            // same cape (Helper startup/session replay).
            let success = latestTarget.path.withCString { ApplyCapeAtPath($0) }
            debugLog("Appearance cape switcher applied \(latestTarget.identifier) (\(reason)): \(success ? "success" : "failed")")
        }
    }

    private func resolvedTarget(from configuration: Configuration, for slot: AppearanceSlot) -> (identifier: String, path: String)? {
        let primaryIdentifier = slot == .dark ? configuration.darkIdentifier : configuration.lightIdentifier
        if let target = targetCape(for: primaryIdentifier) {
            return target
        }

        let fallbackIdentifier = slot == .dark ? configuration.lightIdentifier : configuration.darkIdentifier
        return targetCape(for: fallbackIdentifier)
    }

    private func targetCape(for identifier: String?) -> (identifier: String, path: String)? {
        guard let identifier = identifier,
              !identifier.isEmpty,
              !identifier.contains("/"),
              !identifier.contains(".."),
              let capesDirectory = capesDirectory
        else { return nil }

        let capeURL = capesDirectory
            .appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension("cape")
            .standardizedFileURL
        let directoryPath = capesDirectory.standardizedFileURL.path

        guard capeURL.path.hasPrefix(directoryPath + "/"),
              FileManager.default.fileExists(atPath: capeURL.path)
        else { return nil }

        return (identifier, capeURL.path)
    }

    private var currentAppearanceSlot: AppearanceSlot {
        if UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" {
            return .dark
        }

        return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }

    private var capesDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Mousecape", isDirectory: true)
            .appendingPathComponent("capes", isDirectory: true)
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

@main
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

        // Prewarm the high-frame-rate capability detection before the initial theme
        // apply when the saved cape actually needs it. Menu and appearance applies
        // prepare on demand in the background via HelperIPCPreparation.
        let capabilityPrewarm = Task.detached(priority: .utility) {
            if let cached = MCIPCachedRegistrationStatus() { return cached }
            guard let savedCape = appliedCapePathForUser(NSUserName()),
                  MCCapeContainsLongAnimationAtPath(savedCape) else {
                return "not-needed"
            }
            return MCIPCRegistrationStatus(false)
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

        Task { @MainActor [weak self] in
            let capability = await capabilityPrewarm.value
            guard let self else { return }
            debugLog("Helper IPC capability | status=\(capability)")

            // Start session monitoring (this also applies the saved theme at startup)
            // only after the capability result is cached.
            self.sessionMonitorStatus = String(cString: startSessionMonitor())
            debugLog("Helper startup | session_monitor=\(self.sessionMonitorStatus)")

            AppearanceCapeSwitcher.shared.start()

            // WindowServer may not be reachable yet on an early login, and a
            // readback check can also fail transiently. Retry recoverable failures
            // in the background, then reapply the current cape so this session is
            // not stuck on the 24-frame compatibility copy.
            if capability == "connection-unavailable" || capability == "readback-failed" {
                Task.detached(priority: .utility) {
                    for _ in 0..<3 {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        let retry = MCIPCRegistrationStatus(true)
                        if retry.hasPrefix("verified-") {
                            await MainActor.run {
                                HelperIPCPreparation.reapplyCurrentCapeIfNeeded(reason: "ipc-retry-success")
                            }
                            break
                        }
                        if retry != "connection-unavailable" && retry != "readback-failed" {
                            break
                        }
                    }
                }
            }
        }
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
