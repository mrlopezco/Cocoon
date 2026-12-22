import Combine
import Foundation
import ServiceManagement
import SwiftUI

/// UI mirror of BoseManager + app preferences for the SwiftUI popover.
/// Update on the main thread only (BoseManager.onUpdate already hops to main).
final class AppModel: ObservableObject {
    @Published var isConnected = false
    @Published var isConnecting = false
    /// True while a Power Off command is in flight / UI shows “Turning off…”.
    @Published var isPoweringOff = false
    @Published var deviceName = "Bose Device"
    @Published var currentMode: NoiseMode = .quiet
    @Published var isCustomMode = false
    @Published var isANCOff = false
    @Published var cncLevel: Double = 0
    @Published var spatial: UInt8 = 0
    @Published var windBlock: UInt8 = 0
    @Published var batteryPrimary = -1
    @Published var batteryLeft = -1
    @Published var batteryRight = -1
    @Published var batteryCase = -1
    @Published var effectiveBattery = -1
    @Published var isCharging = false
    @Published var eq = EQBands()
    @Published var hasEQ = false
    @Published var deviceInfo = DeviceInfo()
    @Published var deviceInfoLoading = false
    @Published var showBatteryInBar: Bool {
        didSet {
            UserDefaults.standard.set(showBatteryInBar, forKey: Keys.showBattery)
            // Status item depends on this flag; without the callback the bar
            // keeps its stale title until the next poll/device update.
            onBarNeedsUpdate?()
        }
    }
    @Published var showModeInBar: Bool {
        didSet {
            UserDefaults.standard.set(showModeInBar, forKey: Keys.showMode)
            onBarNeedsUpdate?()
        }
    }
    @Published var meetingAutoQuiet: Bool {
        didSet {
            UserDefaults.standard.set(meetingAutoQuiet, forKey: Keys.meetingAuto)
            onMeetingAutoChanged?(meetingAutoQuiet)
        }
    }
    @Published var launchAtLogin: Bool = false
    @Published var launchAtLoginHint: String?
    /// Selected page in the Settings window.
    @Published var settingsPage: SettingsPage = .audio

    let equalizerUI = EqualizerUIState()
    let powerFlipUI = PowerFlipUIState()

    @Published private(set) var eqCustomSlots: [EQCustomSlot?] = [nil, nil]
    @Published var eqSlotDraftNames: [String] = ["Custom 1", "Custom 2"]

    var onMeetingAutoChanged: ((Bool) -> Void)?
    var onBarNeedsUpdate: (() -> Void)?

    private enum Keys {
        static let showBattery = "showBatteryInBar"
        static let showMode = "showModeInBar"
        static let meetingAuto = "meetingAutoQuiet"
        static let eqCustomSlots = "eqCustomSlotsV1"
    }

    init() {
        let d = UserDefaults.standard
        showBatteryInBar = d.bool(forKey: Keys.showBattery)
        showModeInBar = d.bool(forKey: Keys.showMode)
        meetingAutoQuiet = d.bool(forKey: Keys.meetingAuto)
        loadEQCustomSlots()
        refreshLaunchAtLoginStatus()
    }

    func sync(from bose: BoseManager) {
        let wasConnected = isConnected
        isConnected = bose.isConnected
        isConnecting = bose.isAttemptingConnection
        // Clear “Turning off…” only after a fresh reconnect, not mid-command.
        if isConnected && !wasConnected {
            isPoweringOff = false
            powerFlipUI.reset()
        }
        deviceName = bose.deviceName
        currentMode = bose.currentMode
        isCustomMode = bose.isCustomMode
        isANCOff = bose.audioSettings.isANCOff
        cncLevel = Double(bose.audioSettings.cnc)
        spatial = bose.audioSettings.spatial
        windBlock = bose.audioSettings.wind
        batteryPrimary = bose.batteryPrimary
        batteryLeft = bose.batteryLeft
        batteryRight = bose.batteryRight
        batteryCase = bose.batteryCase
        effectiveBattery = bose.effectiveBatteryPercent
        isCharging = bose.isCharging
        eq = bose.eq
        hasEQ = bose.hasEQ
        deviceInfo = bose.deviceInfo
        deviceInfoLoading = bose.deviceInfoLoading
        equalizerUI.bindDeviceEQ(bose.eq, slots: eqCustomSlots)
        onBarNeedsUpdate?()
    }

    var listeningLabel: String {
        if isANCOff { return "Off" }
        if isCustomMode { return "Custom" }
        return currentMode.label
    }

    var listeningSymbol: String {
        if isANCOff { return "speaker.fill" }
        if isCustomMode { return "slider.horizontal.3" }
        return currentMode.symbolName
    }

    var matchedEQPreset: EQPreset? {
        EQPreset.allCases.first { $0.bands == eq }
    }

    var eqModeDisplayLabel: String {
        switch equalizerUI.selection {
        case .preset(let p):
            return p.label
        case .custom:
            return "Custom"
        case .slot(let index):
            if let slot = eqCustomSlots[index] {
                return slot.name.isEmpty ? "Slot \(index + 1)" : slot.name
            }
            return "Custom"
        }
    }

    func loadEQCustomSlots() {
        guard let data = UserDefaults.standard.data(forKey: Keys.eqCustomSlots),
              let decoded = try? JSONDecoder().decode([EQCustomSlot?].self, from: data)
        else { return }
        eqCustomSlots = paddedSlots(decoded)
        syncSlotDraftNames()
    }

    func saveEQCustomSlot(index: Int, bands: EQBands) {
        guard (0..<2).contains(index) else { return }
        let name = eqSlotDraftNames[index].trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = name.isEmpty ? "Custom \(index + 1)" : name
        eqCustomSlots[index] = EQCustomSlot(name: resolved, bands: bands)
        eqSlotDraftNames[index] = resolved
        persistEQCustomSlots()
        equalizerUI.selection = .slot(index: index)
    }

    func clearEQCustomSlot(index: Int) {
        guard (0..<2).contains(index) else { return }
        eqCustomSlots[index] = nil
        eqSlotDraftNames[index] = "Custom \(index + 1)"
        persistEQCustomSlots()
    }

    private func persistEQCustomSlots() {
        guard let data = try? JSONEncoder().encode(eqCustomSlots) else { return }
        UserDefaults.standard.set(data, forKey: Keys.eqCustomSlots)
    }

    private func paddedSlots(_ slots: [EQCustomSlot?]) -> [EQCustomSlot?] {
        var next = Array(slots.prefix(2))
        while next.count < 2 { next.append(nil) }
        return next
    }

    private func syncSlotDraftNames() {
        for i in 0..<2 {
            if let slot = eqCustomSlots[i] {
                eqSlotDraftNames[i] = slot.name
            }
        }
    }

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLogin = (status == .enabled)
        switch status {
        case .enabled:
            launchAtLoginHint = nil
        case .requiresApproval:
            launchAtLoginHint = "Allow Cocoon in System Settings → Login Items."
        case .notFound:
            launchAtLoginHint = "Launch at Login needs Cocoon.app (use rebuild-and-run)."
        case .notRegistered:
            launchAtLoginHint = nil
        @unknown default:
            launchAtLoginHint = nil
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            BoseManager.shared.log("Launch at login error: \(error.localizedDescription)")
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        }
        refreshLaunchAtLoginStatus()
    }
}
