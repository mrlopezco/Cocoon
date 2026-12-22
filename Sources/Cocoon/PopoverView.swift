import SwiftUI

private enum PopoverMetrics {
    static let width: CGFloat = 280
    static let edge: CGFloat = 14
    static let gap: CGFloat = 12
}

/// Compact menu-bar panel: noise modes + noise level only.
struct PopoverView: View {
    @ObservedObject var model: AppModel
    var onMode: (NoiseMode) -> Void
    var onOff: () -> Void
    var onCNC: (UInt8) -> Void
    var onOpenSettings: () -> Void
    var onPowerOff: () -> Void
    var onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: PopoverMetrics.gap) {
            header

            if model.isPoweringOff {
                poweringOffCard
            } else if !model.isConnected {
                disconnectedCard
            } else {
                NoiseControlPicker(model: model, compact: true, onMode: onMode, onOff: onOff)
                NoiseLevelSlider(model: model, onCNC: onCNC, paddedCard: true)
            }

            Divider().opacity(0.3)

            HStack {
                Button("Settings…") { onOpenSettings() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .disabled(model.isPoweringOff)
                Spacer()
                Button("Quit") { onQuit() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
        .padding(PopoverMetrics.edge)
        .frame(width: PopoverMetrics.width)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            if model.isConnected || model.isPoweringOff {
                PowerFlipControl(
                    flip: model.powerFlipUI,
                    enabled: model.isConnected && !model.isPoweringOff,
                    isPoweringOff: model.isPoweringOff
                ) {
                    onPowerOff()
                }
            } else {
                Image(systemName: "headphones.slash")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28, alignment: .top)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.deviceName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(statusSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if !model.isPoweringOff, model.isConnected, model.effectiveBattery >= 0 {
                batteryBadge(model.effectiveBattery, charging: model.isCharging)
            }
        }
    }

    private var statusSubtitle: String {
        if model.isPoweringOff { return "Turning off now…" }
        if model.isConnecting { return "Connecting…" }
        if !model.isConnected { return "Not Connected" }
        return model.listeningLabel
    }

    private var poweringOffCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "power")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LG.Battery.critical)
                Text("Turning off now…")
                    .font(.system(size: 12, weight: .medium))
            }
            Text("The headphones are shutting down. Unfold them to power back on, then use Settings → Reconnect.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .lgCard()
    }

    private var disconnectedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Control channel disconnected. Music can still play — tap Settings → Reconnect, or reconnect Bluetooth.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings…") { onOpenSettings() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .lgCard()
    }

    private func batteryBadge(_ percent: Int, charging: Bool) -> some View {
        HStack(spacing: 3) {
            if charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(LG.Battery.good)
            }
            InlineBatteryGauge(percent: percent, charging: charging)
        }
        .help(charging ? "Battery \(percent)%, charging" : "Battery \(percent)%")
        .accessibilityLabel(
            charging ? "Battery \(percent) percent, charging" : "Battery \(percent) percent"
        )
    }
}

/// Compact outline battery with charge digits inside (SF `battery.*` fills hide the label).
private struct InlineBatteryGauge: View {
    var percent: Int
    var charging: Bool = false

    private var tone: Color { charging ? LG.Battery.good : LG.Battery.tone(for: percent) }

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(tone, lineWidth: 1.25)
                // Soft level wash behind the digits — keeps the number readable.
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(tone.opacity(0.16))
                    .padding(2)

                Text("\(percent)")
                    .font(.system(size: percent >= 100 ? 7 : 8.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tone)
            }
            .frame(width: 22, height: 11)

            RoundedRectangle(cornerRadius: 0.8, style: .continuous)
                .fill(tone)
                .frame(width: 1.75, height: 5)
        }
        .frame(height: 14)
        .padding(.top, 4) // align with headphones glyph optical center
    }
}

// MARK: - Headphones ↔ Power coin flip

private struct PowerFlipControl: View {
    @ObservedObject var flip: PowerFlipUIState
    var enabled: Bool
    var isPoweringOff: Bool
    var onPowerOff: () -> Void

    /// Slower than a default spring so the coin read as a deliberate flip.
    private static let flipAnimation = Animation.spring(response: 0.72, dampingFraction: 0.84)

    private var showingPower: Bool { isPoweringOff || (enabled && flip.hovered) || flip.flipDegrees >= 90 }

    var body: some View {
        Button {
            guard enabled else { return }
            withAnimation(Self.flipAnimation) {
                flip.showPowerFace()
            }
            onPowerOff()
        } label: {
            ZStack {
                Image(systemName: "headphones")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .opacity(flip.flipDegrees < 90 ? 1 : 0)

                Image(systemName: "power")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(LG.Battery.critical)
                    // Pre-mirrored so it reads upright when the coin finishes at 180°.
                    .scaleEffect(x: -1, y: 1)
                    .opacity(flip.flipDegrees >= 90 ? 1 : 0)
            }
            .frame(width: 28, height: 28, alignment: .top)
            .rotation3DEffect(.degrees(flip.flipDegrees), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(enabled
              ? "Shut down the headphones (not Noise Cancellation Off)."
              : "Turning off…")
        .onHover { hovering in
            guard enabled else { return }
            withAnimation(Self.flipAnimation) {
                flip.setHover(hovering)
            }
        }
    }
}
