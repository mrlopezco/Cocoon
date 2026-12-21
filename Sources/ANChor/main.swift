import Cocoa
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var settingsWindow: NSWindow?
    private let bose = BoseManager.shared
    private let model = AppModel()

    private var lowBatteryLatched = false
    private var meetingAutoActive = false
    private var modeBeforeMeeting: NoiseMode?
    private var wasANCOffBeforeMeeting = false
    private var notificationsAuthorized = false
    private var eventMonitor: Any?

    private static let meetingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.cisco.webexmeetingsapp",
        "Cisco-Systems.Spark",
        "com.webex.meetingmanager",
        "com.apple.FaceTime",
        "com.google.Chrome.helper.meet",
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.onMeetingAutoChanged = { [weak self] enabled in
            guard let self else { return }
            self.bose.log("UI: meetingAutoQuiet = \(enabled)")
            if enabled {
                self.evaluateMeetingAutoQuiet()
            } else if self.meetingAutoActive {
                self.restoreAfterMeeting()
            }
        }
        model.onBarNeedsUpdate = { [weak self] in
            self?.updateStatusItem()
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.image = barImage()
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        // Matches PopoverView's fixed 280pt frame; using a different hint
        // causes an initial-width flash when the popover opens.
        popover.contentSize = NSSize(width: 280, height: 1) // height from intrinsic content
        popover.delegate = self

        let root = PopoverView(
            model: model,
            onMode: { [weak self] mode in
                self?.bose.log("UI: mode → \(mode.label)")
                self?.bose.setMode(mode)
            },
            onOff: { [weak self] in
                self?.bose.log("UI: Off")
                self?.bose.setANCOff()
            },
            onCNC: { [weak self] level in
                self?.bose.log("UI: CNC → \(level)")
                self?.bose.setCNCLevel(level)
            },
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onPowerOff: { [weak self] in
                self?.bose.log("UI: powerOff")
                self?.model.isPoweringOff = true
                self?.bose.powerOff()
            },
            onQuit: { [weak self] in
                self?.bose.log("UI: quit")
                self?.bose.disconnect()
                NSApp.terminate(nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: root)

        bose.onUpdate = { [weak self] in
            guard let self else { return }
            self.model.sync(from: self.bose)
        }
        bose.onBatteryChange = { [weak self] level in
            self?.handleBatteryLevel(level)
        }

        requestNotificationPermission()
        startMeetingObserver()
        model.sync(from: bose)
        updateStatusItem()
        bose.connectAsync()
    }

    // MARK: - Popover

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            closePopover()
        } else {
            model.refreshLaunchAtLoginStatus()
            if bose.isConnected {
                bose.refreshState()
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            startEventMonitor()
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        stopEventMonitor()
    }

    // MARK: - Settings window

    private func openSettingsWindow() {
        closePopover()
        model.refreshLaunchAtLoginStatus()
        if bose.isConnected {
            bose.refreshState()
        }

        if settingsWindow == nil {
            let root = SettingsWindowView(
                model: model,
                onMode: { [weak self] mode in
                    self?.bose.log("Settings: mode → \(mode.label)")
                    self?.bose.setMode(mode)
                },
                onOff: { [weak self] in
                    self?.bose.log("Settings: Off")
                    self?.bose.setANCOff()
                },
                onCNC: { [weak self] level in
                    self?.bose.log("Settings: CNC → \(level)")
                    self?.bose.setCNCLevel(level)
                },
                onEQ: { [weak self] preset in
                    self?.bose.log("Settings: EQ → \(preset.label)")
                    self?.bose.applyEQPreset(preset)
                },
                onApplyEQBands: { [weak self] bands in
                    self?.bose.log("Settings: EQ bands → \(bands.summary)")
                    self?.bose.applyEQBands(bands)
                },
                onReconnect: { [weak self] in
                    self?.lowBatteryLatched = false
                    self?.bose.log("Settings: reconnect")
                    self?.bose.reconnect()
                },
                onPowerOff: { [weak self] in
                    self?.bose.log("Settings: powerOff")
                    self?.model.isPoweringOff = true
                    withAnimation(.spring(response: 0.72, dampingFraction: 0.84)) {
                        self?.model.powerFlipUI.showPowerFace()
                    }
                    self?.bose.powerOff()
                },
                onSoundSettings: { [weak self] in
                    let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!
                    self?.bose.log("Settings: openSoundSettings")
                    NSWorkspace.shared.open(url)
                },
                onRefreshDeviceInfo: { [weak self] in
                    self?.bose.log("Settings: refresh device info")
                    self?.bose.refreshDeviceInfo()
                }
            )
            let hosting = NSHostingController(rootView: root)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "ANChor Settings"
            window.contentViewController = hosting
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }

        // Accessory apps need an explicit activate to surface windows.
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        bose.log("UI: settings window opened")
    }

    private func startEventMonitor() {
        stopEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    private func stopEventMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }

    // MARK: - Status item

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = barImage()
        if model.isConnected && model.effectiveBattery >= 0 && model.showBatteryInBar {
            let text = " \(model.effectiveBattery)%"
            if model.isCharging {
                button.title = ""
                button.attributedTitle = chargingBarTitle(percentText: text)
            } else {
                button.attributedTitle = NSAttributedString(string: "")
                button.title = text
            }
        } else {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
        }
    }

    private func chargingBarTitle(percentText: String) -> NSAttributedString {
        let green = NSColor.systemGreen
        let font = NSFont.menuBarFont(ofSize: 0)
        let result = NSMutableAttributedString()

        if let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Charging") {
            let config = NSImage.SymbolConfiguration(pointSize: font.pointSize - 1, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(hierarchicalColor: green))
            let sized = bolt.withSymbolConfiguration(config) ?? bolt
            sized.isTemplate = false
            let attachment = NSTextAttachment()
            attachment.image = sized
            let y = (font.capHeight - sized.size.height) / 2
            attachment.bounds = CGRect(x: 0, y: y, width: sized.size.width, height: sized.size.height)
            result.append(NSAttributedString(attachment: attachment))
        }

        result.append(NSAttributedString(string: percentText, attributes: [
            .foregroundColor: green,
            .font: font,
        ]))
        return result
    }

    private func barImage() -> NSImage? {
        let name: String
        let accessibility: String
        if !model.isConnected {
            name = "headphones.slash"
            accessibility = "ANChor — not connected"
        } else if model.showModeInBar {
            name = model.listeningSymbol
            accessibility = "ANChor — \(model.listeningLabel)"
        } else {
            name = "headphones"
            accessibility = "ANChor — \(model.listeningLabel)"
        }
        let img = NSImage(systemSymbolName: name, accessibilityDescription: accessibility)
        img?.isTemplate = true
        return img
    }

    // MARK: - Notifications / meetings / battery

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            self?.notificationsAuthorized = granted
            if let error {
                self?.bose.log("Notifications auth error: \(error.localizedDescription)")
            } else {
                self?.bose.log("Notifications authorized=\(granted)")
            }
        }
    }

    private func startMeetingObserver() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(frontmostAppChanged),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    @objc private func frontmostAppChanged(_ note: Notification) {
        evaluateMeetingAutoQuiet()
    }

    private func evaluateMeetingAutoQuiet() {
        guard model.meetingAutoQuiet, bose.isConnected else { return }
        let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let isMeeting = Self.meetingBundleIDs.contains(frontID)
            || frontID.lowercased().contains("zoom")
            || frontID.lowercased().contains("webex")
            || frontID.lowercased().contains("teams")

        if isMeeting && !meetingAutoActive {
            bose.log("Meeting auto Noise Cancellation: enter (\(frontID))")
            modeBeforeMeeting = bose.currentMode
            wasANCOffBeforeMeeting = bose.audioSettings.isANCOff
            meetingAutoActive = true
            bose.setMode(.quiet)
        } else if !isMeeting && meetingAutoActive {
            restoreAfterMeeting()
        }
    }

    private func restoreAfterMeeting() {
        bose.log("Meeting auto Noise Cancellation: leave")
        meetingAutoActive = false
        if wasANCOffBeforeMeeting {
            bose.setANCOff()
        } else if let mode = modeBeforeMeeting {
            bose.setMode(mode)
        }
        modeBeforeMeeting = nil
        wasANCOffBeforeMeeting = false
    }

    private func handleBatteryLevel(_ level: Int) {
        if !bose.isConnected {
            lowBatteryLatched = false
            return
        }
        if model.isCharging || level > 25 {
            lowBatteryLatched = false
            return
        }
        guard level <= 20, !lowBatteryLatched else { return }
        lowBatteryLatched = true
        guard notificationsAuthorized else {
            bose.log("Low battery \(level)% — notifications not authorized")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = "ANChor"
        content.body = "\(bose.deviceName) battery at \(level)%"
        content.sound = .default
        let req = UNNotificationRequest(identifier: "anchor.low-battery", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req) { [weak self] error in
            if let error {
                self?.bose.log("Low battery notify error: \(error.localizedDescription)")
            } else {
                self?.bose.log("Low battery notify posted at \(level)%")
            }
        }
    }
}

extension AppDelegate: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        stopEventMonitor()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
