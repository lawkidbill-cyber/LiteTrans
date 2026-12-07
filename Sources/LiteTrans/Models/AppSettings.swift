import Foundation
import ServiceManagement

enum SelectionTriggerBehavior: String, CaseIterable, Codable, Identifiable {
    case showToolbar = "toolbar"
    case translateDirectly = "direct"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .showToolbar: return "弹出精简工具栏"
        case .translateDirectly: return "直接弹出译文卡片"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard
    private let servicesKey = "litetrans.services.v1"
    private let disabledAppsKey = "litetrans.disabledApps.v1"
    private let hotKeysKey = "litetrans.hotkeys.v1"
    private let launchAgentLabel = "com.litetrans.macos.autostart"

    var onHotKeysChanged: (() -> Void)?

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    @Published var routingMode: RoutingMode {
        didSet { defaults.set(routingMode.rawValue, forKey: "litetrans.routingMode") }
    }

    @Published var preferredTargetLanguage: Language {
        didSet { defaults.set(preferredTargetLanguage.rawValue, forKey: "litetrans.preferredTarget") }
    }

    @Published var secondaryTargetLanguage: Language {
        didSet { defaults.set(secondaryTargetLanguage.rawValue, forKey: "litetrans.secondaryTarget") }
    }

    @Published var autoPopupToolbar: Bool {
        didSet { defaults.set(autoPopupToolbar, forKey: "litetrans.autoPopupToolbar") }
    }

    @Published var selectionBehavior: SelectionTriggerBehavior {
        didSet { defaults.set(selectionBehavior.rawValue, forKey: "litetrans.selectionBehavior") }
    }

    @Published var useClipboardFallbackForSelection: Bool {
        didSet { defaults.set(useClipboardFallbackForSelection, forKey: "litetrans.clipboardFallback.v2") }
    }

    @Published var proxyURL: String {
        didSet { defaults.set(proxyURL, forKey: "litetrans.proxyURL") }
    }

    @Published var useOnlineTTS: Bool {
        didSet { defaults.set(useOnlineTTS, forKey: "litetrans.useOnlineTTS") }
    }

    @Published var requestTimeoutSeconds: Double {
        didSet { defaults.set(requestTimeoutSeconds, forKey: "litetrans.timeoutSeconds") }
    }

    @Published var services: [TranslationServiceConfig] {
        didSet { saveServices() }
    }

    @Published var disabledBundleIDs: [String] {
        didSet { defaults.set(disabledBundleIDs, forKey: disabledAppsKey) }
    }

    /// Custom global hotkey bindings keyed by `HotKeyAction.storageKey`. Missing key means disabled.
    @Published var hotKeyBindings: [String: HotKeyBinding] {
        didSet {
            saveHotKeys()
            onHotKeysChanged?()
        }
    }

    /// Ephemeral session-only disable (resets on app relaunch)
    @Published var disabledForCurrentSession: Bool = false

    /// Temporary timed pause until a future Date
    @Published var pausedUntil: Date? = nil

    var isAutoSelectionTemporarilyDisabled: Bool {
        if disabledForCurrentSession { return true }
        if let until = pausedUntil {
            if Date() < until {
                return true
            } else {
                pausedUntil = nil
            }
        }
        return false
    }

    var pauseStatusSummary: String? {
        if disabledForCurrentSession {
            return "本次运行已暂停划词"
        }
        if let until = pausedUntil, Date() < until {
            let mins = max(1, Int(ceil(until.timeIntervalSinceNow / 60)))
            return "自动划词暂停中（约剩 \(mins) 分钟）"
        }
        return nil
    }

    func pauseForMinutes(_ minutes: Int) {
        disabledForCurrentSession = false
        pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
    }

    func disableForThisSession() {
        pausedUntil = nil
        disabledForCurrentSession = true
    }

    func resumeAutoSelection() {
        disabledForCurrentSession = false
        pausedUntil = nil
    }

    @Published var launchAtLogin: Bool {
        didSet { updateLaunchAtLogin() }
    }

    private init() {
        self.routingMode = RoutingMode(rawValue: defaults.string(forKey: "litetrans.routingMode") ?? "") ?? .smart
        self.preferredTargetLanguage = Language(rawValue: defaults.string(forKey: "litetrans.preferredTarget") ?? "") ?? .zhHans
        self.secondaryTargetLanguage = Language(rawValue: defaults.string(forKey: "litetrans.secondaryTarget") ?? "") ?? .en
        self.autoPopupToolbar = defaults.object(forKey: "litetrans.autoPopupToolbar") as? Bool ?? true
        self.selectionBehavior = SelectionTriggerBehavior(rawValue: defaults.string(forKey: "litetrans.selectionBehavior") ?? "") ?? .showToolbar
        // Default ON so Chrome / Electron / PDF / browsers work out-of-the-box
        self.useClipboardFallbackForSelection = defaults.object(forKey: "litetrans.clipboardFallback.v2") as? Bool ?? true
        self.proxyURL = defaults.string(forKey: "litetrans.proxyURL") ?? ""
        self.useOnlineTTS = defaults.object(forKey: "litetrans.useOnlineTTS") as? Bool ?? true

        let storedTimeout = defaults.double(forKey: "litetrans.timeoutSeconds")
        self.requestTimeoutSeconds = storedTimeout > 1 ? storedTimeout : 8.0

        if let data = defaults.data(forKey: servicesKey),
           let decoded = try? JSONDecoder().decode([TranslationServiceConfig].self, from: data),
           !decoded.isEmpty {
            var merged = decoded
            for def in TranslationServiceConfig.defaultCatalog() where !merged.contains(where: { $0.id == def.id }) {
                merged.append(def)
            }
            self.services = merged
        } else {
            self.services = TranslationServiceConfig.defaultCatalog()
        }

        self.disabledBundleIDs = defaults.stringArray(forKey: disabledAppsKey) ?? []

        if let hkData = defaults.data(forKey: hotKeysKey),
           let decodedHK = try? JSONDecoder().decode([String: HotKeyBinding].self, from: hkData) {
            self.hotKeyBindings = decodedHK
        } else {
            self.hotKeyBindings = Self.defaultHotKeyMap()
        }

        let hasLaunchAgent = FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.litetrans.macos.autostart.plist").path)
        if #available(macOS 13.0, *) {
            self.launchAtLogin = hasLaunchAgent || SMAppService.mainApp.status == .enabled
        } else {
            self.launchAtLogin = hasLaunchAgent
        }
    }

    private func saveServices() {
        if let data = try? JSONEncoder().encode(services) {
            defaults.set(data, forKey: servicesKey)
        }
    }

    private func saveHotKeys() {
        if let data = try? JSONEncoder().encode(hotKeyBindings) {
            defaults.set(data, forKey: hotKeysKey)
        }
    }

    static func defaultHotKeyMap() -> [String: HotKeyBinding] {
        var map: [String: HotKeyBinding] = [:]
        for action in HotKeyAction.allCases {
            map[action.storageKey] = action.defaultBinding
        }
        return map
    }

    func binding(for action: HotKeyAction) -> HotKeyBinding? {
        hotKeyBindings[action.storageKey]
    }

    func activeHotKeyBindings() -> [HotKeyAction: HotKeyBinding] {
        var result: [HotKeyAction: HotKeyBinding] = [:]
        for action in HotKeyAction.allCases {
            if let binding = hotKeyBindings[action.storageKey] {
                result[action] = binding
            }
        }
        return result
    }

    /// Sets a custom binding for `action`, automatically clearing any duplicate binding on another action.
    @discardableResult
    func setBinding(_ binding: HotKeyBinding, for action: HotKeyAction) -> HotKeyAction? {
        var updated = hotKeyBindings
        var displaced: HotKeyAction?
        for other in HotKeyAction.allCases where other != action {
            if updated[other.storageKey] == binding {
                updated.removeValue(forKey: other.storageKey)
                displaced = other
            }
        }
        updated[action.storageKey] = binding
        hotKeyBindings = updated
        return displaced
    }

    func clearBinding(for action: HotKeyAction) {
        var updated = hotKeyBindings
        updated.removeValue(forKey: action.storageKey)
        hotKeyBindings = updated
    }

    func resetHotKeysToDefault() {
        hotKeyBindings = Self.defaultHotKeyMap()
    }

    func disableApp(bundleID: String) {
        guard !bundleID.isEmpty, !disabledBundleIDs.contains(bundleID) else { return }
        disabledBundleIDs.append(bundleID)
    }

    func enableApp(bundleID: String) {
        disabledBundleIDs.removeAll { $0 == bundleID }
    }

    func isAppDisabled(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return disabledBundleIDs.contains(bundleID)
    }

    func moveService(fromIndex: Int, toIndex: Int) {
        guard services.indices.contains(fromIndex), services.indices.contains(toIndex), fromIndex != toIndex else { return }
        let item = services.remove(at: fromIndex)
        services.insert(item, at: toIndex)
    }

    private func updateLaunchAtLogin() {
        let fm = FileManager.default
        let dir = launchAgentURL.deletingLastPathComponent()

        if launchAtLogin {
            // Write a clean user LaunchAgent plist (100% reliable on macOS 13-15 even for ad-hoc signed apps)
            let appPath: String
            if Bundle.main.bundlePath.hasSuffix(".app") {
                appPath = Bundle.main.bundlePath
            } else {
                appPath = "/Applications/LiteTrans.app"
            }
            let plist: [String: Any] = [
                "Label": launchAgentLabel,
                "ProgramArguments": ["/usr/bin/open", "-a", appPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: launchAgentURL, options: .atomic)
            } catch {}
            if #available(macOS 13.0, *) {
                try? SMAppService.mainApp.register()
            }
        } else {
            try? fm.removeItem(at: launchAgentURL)
            if #available(macOS 13.0, *), SMAppService.mainApp.status == .enabled {
                try? SMAppService.mainApp.unregister()
            }
        }
    }

    func makeURLSession(timeout: TimeInterval? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        let effectiveTimeout = timeout ?? requestTimeoutSeconds
        config.timeoutIntervalForRequest = effectiveTimeout
        config.timeoutIntervalForResource = max(effectiveTimeout * 3, 25)

        let trimmedProxy = proxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProxy.isEmpty, let url = URL(string: trimmedProxy), let host = url.host {
            let scheme = (url.scheme ?? "http").lowercased()
            let port = url.port ?? (scheme.contains("socks") ? 1080 : 7890)
            if scheme.contains("socks") {
                config.connectionProxyDictionary = [
                    kCFNetworkProxiesSOCKSEnable as String: true,
                    kCFNetworkProxiesSOCKSProxy as String: host,
                    kCFNetworkProxiesSOCKSPort as String: port
                ]
            } else {
                config.connectionProxyDictionary = [
                    kCFNetworkProxiesHTTPEnable as String: true,
                    kCFNetworkProxiesHTTPProxy as String: host,
                    kCFNetworkProxiesHTTPPort as String: port,
                    kCFNetworkProxiesHTTPSEnable as String: true,
                    kCFNetworkProxiesHTTPSProxy as String: host,
                    kCFNetworkProxiesHTTPSPort as String: port
                ]
            }
        }
        return URLSession(configuration: config)
    }
}
