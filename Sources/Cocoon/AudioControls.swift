import AppKit
import SwiftUI

/// Shared selectable tile used by the popover and Audio settings page.
/// Uses opaque fills behind content so SF Symbols never disappear under glass.
struct SelectableModeTile: View {
    let title: String
    let symbol: String
    let symbolFallback: String
    let selected: Bool
    let help: String
    let compact: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: compact ? 6 : 8) {
                Image(systemName: resolvedSymbol)
                    .font(.system(size: compact ? 17 : 20, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(selected ? Color.accentColor : Color.primary)
                    .frame(height: compact ? 22 : 26)

                Text(title)
                    .font(.system(size: compact ? 9 : 11, weight: selected ? .semibold : .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(selected ? Color.accentColor : Color.primary.opacity(0.9))
                    .frame(maxWidth: .infinity, minHeight: compact ? 28 : 32, alignment: .top)
            }
            .padding(.horizontal, 4)
            .padding(.top, compact ? 10 : 12)
            .padding(.bottom, compact ? 8 : 10)
            .frame(maxWidth: .infinity, minHeight: compact ? 72 : 88)
            .background {
                RoundedRectangle(cornerRadius: LG.rTile, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.06))
            }
            .overlay {
                RoundedRectangle(cornerRadius: LG.rTile, style: .continuous)
                    .strokeBorder(
                        selected ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.12),
                        lineWidth: selected ? 2 : 1
                    )
            }
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var resolvedSymbol: String {
        if NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            return symbol
        }
        return symbolFallback
    }
}

struct NoiseControlPicker: View {
    @ObservedObject var model: AppModel
    var compact: Bool = false
    var onMode: (NoiseMode) -> Void
    var onOff: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Noise Control")

            HStack(alignment: .top, spacing: 6) {
                // Tile taps dispatch onto the BT thread; the SwiftUI state
                // that drives selection is updated later from the main thread
                // callback, so a withAnimation wrapper here would have no
                // state inside its transaction to animate. Keep the selection
                // change crisp (border color + stroke width only, no springs
                // that would slide the row) to match the popover UX rules.
                SelectableModeTile(
                    title: compact ? NoiseMode.quiet.shortLabel : NoiseMode.quiet.label,
                    symbol: NoiseMode.quiet.symbolName,
                    symbolFallback: NoiseMode.quiet.symbolFallback,
                    selected: !model.isANCOff && !model.isCustomMode && model.currentMode == .quiet,
                    help: NoiseMode.quiet.toolTip,
                    compact: compact
                ) {
                    onMode(.quiet)
                }

                SelectableModeTile(
                    title: NoiseMode.aware.label,
                    symbol: NoiseMode.aware.symbolName,
                    symbolFallback: NoiseMode.aware.symbolFallback,
                    selected: !model.isANCOff && !model.isCustomMode && model.currentMode == .aware,
                    help: NoiseMode.aware.toolTip,
                    compact: compact
                ) {
                    onMode(.aware)
                }

                SelectableModeTile(
                    title: "Off",
                    symbol: "speaker.wave.2.fill",
                    symbolFallback: "speaker.fill",
                    selected: model.isANCOff,
                    help: offModeToolTip,
                    compact: compact
                ) {
                    onOff()
                }
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .tracking(0.5)
    }
}

struct NoiseLevelSlider: View {
    @ObservedObject var model: AppModel
    var onCNC: (UInt8) -> Void
    var paddedCard: Bool = true

    private var isActiveCustom: Bool {
        model.isCustomMode && !model.isANCOff
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("NOISE LEVEL")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isActiveCustom ? Color.accentColor : Color.secondary)
                    .tracking(0.5)
                Spacer()
                Text("\(Int(model.cncLevel))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isActiveCustom ? Color.accentColor : Color.secondary)
            }

            Slider(
                value: Binding(
                    get: { model.cncLevel },
                    set: { model.cncLevel = $0 }
                ),
                in: 0...10,
                step: 1,
                onEditingChanged: { editing in
                    if !editing { onCNC(UInt8(model.cncLevel)) }
                }
            )
            .controlSize(.small)
            .help("Manual blend between Noise Cancellation and Transparency.")

            HStack {
                Text("Cancellation")
                Spacer()
                Text("Transparency")
            }
            .font(.system(size: 9))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 4)
        }
        .padding(paddedCard ? 12 : 0)
        .background {
            if paddedCard {
                RoundedRectangle(cornerRadius: LG.rCard, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            }
        }
        .overlay {
            if paddedCard {
                RoundedRectangle(cornerRadius: LG.rCard, style: .continuous)
                    .strokeBorder(
                        isActiveCustom ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.12),
                        lineWidth: 2
                    )
            }
        }
        .accessibilityAddTraits(isActiveCustom ? .isSelected : [])
    }
}
