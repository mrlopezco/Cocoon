import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case audio
    case equalizer
    case preferences
    case device
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .audio: return "Audio"
        case .equalizer: return "Equalizer"
        case .preferences: return "Preferences"
        case .device: return "Device"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .audio: return "waveform"
        case .equalizer: return "slider.vertical.3"
        case .preferences: return "gearshape"
        case .device: return "headphones"
        case .about: return "info.circle"
        }
    }
}

/// Multi-page settings window opened from the menu-bar popover.
struct SettingsWindowView: View {
    @ObservedObject var model: AppModel

    var onMode: (NoiseMode) -> Void
    var onOff: () -> Void
    var onCNC: (UInt8) -> Void
    var onEQ: (EQPreset) -> Void
    var onApplyEQBands: (EQBands) -> Void
    var onReconnect: () -> Void
    var onPowerOff: () -> Void
    var onSoundSettings: () -> Void
    var onRefreshDeviceInfo: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 168)
                .background(.regularMaterial)   // upgraded from .primary.opacity(0.03)

            Divider().opacity(0.3)

            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.regularMaterial)
        }
        .frame(width: 560, height: 420)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Cocoon")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 12)

            VStack(spacing: 2) {
                ForEach(SettingsPage.allCases) { item in
                    sidebarRow(item)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            deviceFooter
                .padding(14)
        }
    }

    private func sidebarRow(_ item: SettingsPage) -> some View {
        let selected = model.settingsPage == item
        return Button {
            model.settingsPage = item
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(item.title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                Spacer()
            }
            .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .lgSidebarRow(selected: selected)
        }
        .buttonStyle(.plain)
    }

    private var deviceFooter: some View {
        Button {
            model.settingsPage = .device
            onRefreshDeviceInfo()
        } label: {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.deviceName)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(model.isConnected ? Color.green.opacity(0.85) : Color.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(model.isConnected ? model.listeningLabel : (model.isConnecting ? "Connecting…" : "Disconnected"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lgCard(r: 10)   // ← Liquid Glass card
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show device details from BMAP")
    }

    // MARK: - Detail panel

    @ViewBuilder
    private var detail: some View {
        switch model.settingsPage {
        case .audio:
            AudioSettingsPage(
                model: model,
                onMode: onMode,
                onOff: onOff,
                onCNC: onCNC
            )
        case .equalizer:
            EqualizerSettingsPage(
                model: model,
                eqUI: model.equalizerUI,
                onEQ: onEQ,
                onApplyBands: onApplyEQBands
            )
        case .preferences:
            PreferencesSettingsPage(
                model: model,
                onReconnect: onReconnect,
                onPowerOff: onPowerOff,
                onSoundSettings: onSoundSettings
            )
        case .device:
            DeviceInfoSettingsPage(model: model, onRefresh: onRefreshDeviceInfo)
        case .about:
            AboutSettingsPage()
        }
    }
}

// MARK: - Page chrome

private struct SettingsPageChrome<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 22, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                content()
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Audio page (noise + level + spatial)

private struct AudioSettingsPage: View {
    @ObservedObject var model: AppModel
    var onMode: (NoiseMode) -> Void
    var onOff: () -> Void
    var onCNC: (UInt8) -> Void

    var body: some View {
        SettingsPageChrome(
            title: "Audio",
            subtitle: "Noise control, blend level, and Bose spatial listening modes."
        ) {
            if !model.isConnected {
                unavailable("Connect your headphones to change audio modes.")
            } else {
                NoiseControlPicker(model: model, compact: false, onMode: onMode, onOff: onOff)

                NoiseLevelSlider(model: model, onCNC: onCNC, paddedCard: true)

                VStack(alignment: .leading, spacing: 8) {
                    Text("SPATIAL AUDIO")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.5)

                    HStack(alignment: .top, spacing: 8) {
                        ForEach(NoiseMode.spatialModes, id: \.rawValue) { mode in
                            SelectableModeTile(
                                title: mode.label,
                                symbol: mode.symbolName,
                                symbolFallback: mode.symbolFallback,
                                selected: !model.isANCOff && !model.isCustomMode && model.currentMode == mode,
                                help: mode.toolTip,
                                compact: false
                            ) {
                                // Selection state arrives from BoseManager on
                                // the main thread; a local withAnimation has
                                // nothing to wrap. Consistent with the Noise
                                // Control tiles above.
                                onMode(mode)
                            }
                        }
                    }

                    Text("Immersion and Cinema are Bose spatial presets — not Apple Adaptive Audio.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Equalizer page

private struct EqualizerSettingsPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var eqUI: EqualizerUIState
    var onEQ: (EQPreset) -> Void
    var onApplyBands: (EQBands) -> Void

    var body: some View {
        SettingsPageChrome(
            title: "Equalizer",
            subtitle: "Drag the curve or pick a preset. Changes are sent to your headphones over BMAP."
        ) {
            if !model.isConnected {
                unavailable("Connect your headphones to adjust EQ.")
            } else if !model.hasEQ {
                unavailable("This device did not report EQ support.")
            } else {
                currentModeBanner

                EQInteractiveGraph(ui: eqUI)
                    .onAppear {
                        eqUI.onApplyBands = onApplyBands
                        eqUI.bindDeviceEQ(model.eq, slots: model.eqCustomSlots)
                    }
                    .onChange(of: model.eq) { bands in
                        eqUI.bindDeviceEQ(bands, slots: model.eqCustomSlots)
                    }

                Text("QUICK PRESETS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)

                HStack(alignment: .top, spacing: 8) {
                    ForEach(EQPreset.allCases) { preset in
                        eqPresetTile(preset)
                    }
                }

                Text("Saved custom EQ")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)

                VStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { index in
                        customSlotRow(index)
                    }
                }
            }
        }
    }

    private var currentModeBanner: some View {
        HStack(spacing: 8) {
            Text("Current")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Text(model.eqModeDisplayLabel)
                .font(.system(size: 12, weight: .semibold))
            if case .custom = eqUI.selection {
                Text("Manual")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .lgCard(r: 10)   // ← Liquid Glass card
    }

    private func eqPresetTile(_ preset: EQPreset) -> some View {
        SelectableModeTile(
            title: preset.label,
            symbol: preset.symbolName,
            symbolFallback: preset.symbolFallback,
            selected: eqUI.selection.isPreset(preset),
            help: "\(preset.label) EQ preset",
            compact: false
        ) {
            // selectPreset() applies its own internal spring animation to the
            // EQ curve values; an outer withAnimation is both redundant and
            // conflicts with that curve-only animation.
            eqUI.selectPreset(preset)
            onEQ(preset)
        }
    }

    private func customSlotRow(_ index: Int) -> some View {
        let slot = model.eqCustomSlots[index]
        let selected = eqUI.selection.isSlot(index)
        let nameBinding = Binding(
            get: { model.eqSlotDraftNames[index] },
            set: { model.eqSlotDraftNames[index] = $0 }
        )

        return HStack(spacing: 8) {
            TextField("Name", text: nameBinding)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .frame(minWidth: 88, maxWidth: 140)

            if let slot {
                Text(slot.bands.summary)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("Empty")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 4)

            Button("Load") {
                guard let slot = model.eqCustomSlots[index] else { return }
                eqUI.selectSlot(slot, index: index)
                onApplyBands(slot.bands)
            }
            .disabled(slot == nil)
            .font(.system(size: 11))

            Button("Save") {
                model.saveEQCustomSlot(index: index, bands: eqUI.displayBands)
            }
            .font(.system(size: 11))

            Button("Clear") {
                model.clearEQCustomSlot(index: index)
                if eqUI.selection.isSlot(index) {
                    eqUI.markCustom()
                }
            }
            .disabled(slot == nil)
            .font(.system(size: 11))
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    selected ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.10),
                    lineWidth: selected ? 1.5 : 1
                )
        }
    }
}

// MARK: - Preferences page

private struct PreferencesSettingsPage: View {
    @ObservedObject var model: AppModel
    var onReconnect: () -> Void
    var onPowerOff: () -> Void
    var onSoundSettings: () -> Void

    var body: some View {
        SettingsPageChrome(
            title: "Preferences",
            subtitle: "How Cocoon looks in the menu bar, what it automates, and how to reconnect."
        ) {
            prefsSection("Menu Bar") {
                prefsRow(
                    symbol: "battery.75",
                    title: "Show Battery",
                    detail: "Display headphone charge next to the menu bar icon, with a bolt while charging."
                ) {
                    Toggle("", isOn: $model.showBatteryInBar)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                prefsDivider()

                prefsRow(
                    symbol: "ear",
                    title: "Show Mode Icon",
                    detail: "Swap the menu bar glyph to match Noise Cancellation, Transparency, or Off."
                ) {
                    Toggle("", isOn: $model.showModeInBar)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }

            prefsSection("Automation") {
                prefsRow(
                    symbol: "video.fill",
                    title: "Meetings → Noise Cancellation",
                    detail: "When a call or meeting starts, switch to Noise Cancellation automatically."
                ) {
                    Toggle("", isOn: $model.meetingAutoQuiet)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                prefsDivider()

                prefsRow(
                    symbol: "power",
                    title: "Launch at Login",
                    detail: "Open Cocoon when you sign in to this Mac."
                ) {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                if let hint = model.launchAtLoginHint {
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
            }

            prefsSection("Connection") {
                HStack(spacing: 10) {
                    Button {
                        onReconnect()
                    } label: {
                        Label("Reconnect", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    Button {
                        onPowerOff()
                    } label: {
                        Label("Power Off Headphones", systemImage: "power")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(!model.isConnected)
                    .help("Shut down the headphones (not Noise Cancellation Off).")

                    Button {
                        onSoundSettings()
                    } label: {
                        Label("Sound Settings", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }

                Text("If the control channel drops while audio still plays, reconnect Bluetooth, then tap Reconnect here. Power Off shuts the headphones down entirely.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
    }

    private func prefsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.5)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: LG.rCard, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            }
            .overlay {
                RoundedRectangle(cornerRadius: LG.rCard, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
        }
    }

    private func prefsRow<Trailing: View>(
        symbol: String,
        title: String,
        detail: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 8)
    }

    private func prefsDivider() -> some View {
        Divider()
            .opacity(0.35)
            .padding(.leading, 40)
    }
}

// MARK: - Device info page

private struct DeviceInfoSettingsPage: View {
    @ObservedObject var model: AppModel
    var onRefresh: () -> Void

    var body: some View {
        SettingsPageChrome(
            title: "Device",
            subtitle: "Live values read from the headphones over BMAP. Tap Refresh to re-query."
        ) {
            if !model.isConnected {
                unavailable("Connect your headphones to inspect device details.")
            } else {
                HStack {
                    if model.deviceInfoLoading {
                        ProgressView()
                            .controlSize(.small)
                        Text("Reading…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else if let updated = model.deviceInfo.lastUpdated {
                        Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Refresh") { onRefresh() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                infoGroup("Identity") {
                    infoRow("Menu name", model.deviceName)
                    infoRow("Product name", model.deviceInfo.productName)
                    infoRow("Bluetooth", model.deviceInfo.bluetoothAddress)
                    infoRow("Firmware", model.deviceInfo.firmware)
                }

                infoGroup("Power") {
                    if model.batteryPrimary >= 0 {
                        infoRow("Battery", "\(model.batteryPrimary)%")
                    } else {
                        infoRow("Left", model.batteryLeft >= 0 ? "\(model.batteryLeft)%" : "—")
                        infoRow("Right", model.batteryRight >= 0 ? "\(model.batteryRight)%" : "—")
                        infoRow("Case", model.batteryCase >= 0 ? "\(model.batteryCase)%" : "—")
                    }
                    if model.isConnected {
                        infoRow("Charger", model.isCharging ? "Connected" : "Unplugged")
                    }
                }

                infoGroup("Listening") {
                    infoRow("Mode", model.listeningLabel)
                    infoRow("Noise level (CNC)", "\(Int(model.cncLevel))")
                    infoRow("ANC", model.isANCOff ? "Off" : "On")
                    infoRow(
                        "CNC capability",
                        model.deviceInfo.cncMax >= 0
                            ? "max \(model.deviceInfo.cncMax), reported \(model.deviceInfo.cncReported)"
                            : "—"
                    )
                    infoRow("Spatial", spatialLabel(Int(model.spatial)))
                    infoRow("Wind block", model.windBlock == 0 ? "Off" : "On")
                }

                infoGroup("Equalizer") {
                    infoRow("Bands", model.hasEQ ? model.eq.summary : "—")
                    infoRow(
                        "Matched preset",
                        model.matchedEQPreset?.label ?? (model.hasEQ ? "Custom" : "—")
                    )
                }

                infoGroup("System") {
                    infoRow("Multipoint", model.deviceInfo.multipoint)
                    infoRow("Sidetone", model.deviceInfo.sidetone)
                    infoRow("Auto play/pause", model.deviceInfo.autoPlayPause)
                    infoRow("Auto answer", model.deviceInfo.autoAnswer)
                    infoRow("Active source", model.deviceInfo.activeSource)
                }
            }
        }
    }

    private func spatialLabel(_ v: Int) -> String {
        switch v {
        case 0: return "Off"
        case 1: return "Still / room"
        case 2: return "Motion / head"
        default: return "\(v)"
        }
    }

    private func infoGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.5)
            VStack(spacing: 0) {
                content()
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lgCard(r: LG.rCard)   // ← Liquid Glass card
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - About page

private struct AboutSettingsPage: View {
    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? short
        return short == build ? short : "\(short) (\(build))"
    }

    var body: some View {
        SettingsPageChrome(
            title: "About Cocoon",
            subtitle: "Unofficial menu bar control for Bose QuietComfort Ultra over BMAP."
        ) {
            VStack(spacing: 18) {
                // Hero icon: Liquid Glass circle on macOS 26+, adaptive tinted rounded rect on macOS 13
                heroIcon

                VStack(spacing: 4) {
                    Text("Cocoon")
                        .font(.system(size: 20, weight: .semibold))
                    Text("Version \(version)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 10) {
                    aboutRow("Protocol", "BMAP over Bluetooth RFCOMM channel 2")
                    aboutRow("Noise modes", "Noise Cancellation · Transparency · Off")
                    aboutRow("Also", "Spatial presets, EQ, CNC noise level")
                    aboutRow("Affiliation", "Independent; not affiliated with Bose")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lgCard(r: LG.rCard)   // ← Liquid Glass card

                VStack(alignment: .leading, spacing: 6) {
                    Text("Acknowledgments")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Thank you to JimmyCalhoun for ANChor, the original menu-bar app, the first release pipeline, and the idea that Bose noise control belongs one click away on the Mac. Cocoon builds on that foundation. BMAP knowledge from bosectl, quietdeck, and Bose-QuietComfort-Ultra-Protocol reverse-engineering work. Cocoon is MIT licensed. Bose and QuietComfort are trademarks of Bose Corporation.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lgCard(r: LG.rCard)   // ← Liquid Glass card
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var heroIcon: some View {
        if #available(macOS 26, *) {
            // Liquid Glass circle with accent tint
            ZStack {
                Circle()
                    .fill(Color.clear)
                    .frame(width: 72, height: 72)
                    .glassEffect(
                        Glass.regular.tint(Color.accentColor),
                        in: Circle()
                    )
                Image(systemName: "headphones")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.primary)
            }
        } else {
            // macOS 13–25 fallback: original dark-gradient rounded rect
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.12, green: 0.16, blue: 0.22),
                                Color(red: 0.18, green: 0.28, blue: 0.34)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)
                Image(systemName: "headphones")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
    }

    private func aboutRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 96, alignment: .leading)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Shared page helpers

private func unavailable(_ message: String) -> some View {
    Text(message)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lgCard(r: LG.rCard)   // ← Liquid Glass card
}
