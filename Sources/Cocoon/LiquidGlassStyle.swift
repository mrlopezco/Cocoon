import SwiftUI

// MARK: - Design tokens

enum LG {
    static let rContainer: CGFloat = 20
    static let rCard: CGFloat = 14
    static let rTile: CGFloat = 16
    static let rSidebar: CGFloat = 8
    static let rChip: CGFloat = 8

    /// Selected wash — strong enough to read as “active” at a glance.
    static let selectedFill: CGFloat = 0.22
    static let idleFill: CGFloat = 0.07
    static let selectedStroke: CGFloat = 0.75
    static let idleStroke: CGFloat = 0.14

    /// Soft glass-friendly battery tones (readable on material, not neon).
    enum Battery {
        static let critical = Color(red: 0.92, green: 0.32, blue: 0.36)
        static let low = Color(red: 0.95, green: 0.72, blue: 0.22)
        static let good = Color(red: 0.35, green: 0.78, blue: 0.48)

        static func tone(for percent: Int) -> Color {
            if percent <= 20 { return critical }
            if percent <= 40 { return low }
            return good
        }

        static func symbol(for percent: Int) -> String {
            switch percent {
            case ...10: return "battery.0"
            case ...25: return "battery.25"
            case ...50: return "battery.50"
            case ...75: return "battery.75"
            default: return "battery.100"
            }
        }
    }
}

// MARK: - Power flip (no @State — ObservableObject for CLI / menu-bar builds)

final class PowerFlipUIState: ObservableObject {
    @Published var hovered = false
    @Published var flipDegrees: Double = 0

    func setHover(_ hovering: Bool) {
        hovered = hovering
        flipDegrees = hovering ? 180 : 0
    }

    func showPowerFace() {
        hovered = false
        flipDegrees = 180
    }

    func reset() {
        hovered = false
        flipDegrees = 0
    }
}

// MARK: - Surfaces
//
 // Important: apply glass / fills in `.background { }`, never as a modifier on the
 // label content itself. Applying `glassEffect` to the content view (or putting an
 // opaque fill `.overlay` above it) produced solid white tiles with invisible icons.

extension View {

    /// Content group chrome (settings sections, banners, graph well).
    @ViewBuilder
    func lgCard(r: CGFloat = LG.rCard) -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(.regularMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
    }

    /// Interactive tile used in popover + settings.
    /// Selection uses a clear accent wash *behind* content so icons/text stay visible.
    @ViewBuilder
    func lgTile(selected: Bool, r: CGFloat = LG.rTile) -> some View {
        self
            .background {
                tileBackground(selected: selected, r: r)
            }
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(
                        selected
                            ? Color.accentColor.opacity(LG.selectedStroke)
                            : Color.primary.opacity(LG.idleStroke),
                        lineWidth: selected ? 2 : 1
                    )
            }
    }

    @ViewBuilder
    private func tileBackground(selected: Bool, r: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        ZStack {
            if #available(macOS 26, *) {
                // Glass sits behind; selection wash on top of glass but still under content.
                shape
                    .fill(Color.clear)
                    .glassEffect(.regular.interactive(), in: shape)
            }
            shape.fill(
                selected
                    ? Color.accentColor.opacity(LG.selectedFill)
                    : Color.primary.opacity(LG.idleFill)
            )
        }
    }

    /// Sidebar row highlight (no glass — keeps list text crisp).
    @ViewBuilder
    func lgSidebarRow(selected: Bool) -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: LG.rSidebar, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.clear)
            }
            .overlay {
                RoundedRectangle(cornerRadius: LG.rSidebar, style: .continuous)
                    .strokeBorder(
                        selected ? Color.accentColor.opacity(0.45) : Color.clear,
                        lineWidth: 1
                    )
            }
    }
}

// MARK: - Morph helpers (macOS 26+)

@available(macOS 26, *)
struct LGGlassTileModifier: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    let selected: Bool
    let corner: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background {
                ZStack {
                    shape
                        .fill(Color.clear)
                        .glassEffect(.regular.interactive(), in: shape)
                        .glassEffectID(id, in: namespace)
                    shape.fill(
                        selected
                            ? Color.accentColor.opacity(LG.selectedFill)
                            : Color.primary.opacity(LG.idleFill)
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    selected
                        ? Color.accentColor.opacity(LG.selectedStroke)
                        : Color.primary.opacity(LG.idleStroke),
                    lineWidth: selected ? 2 : 1
                )
            }
    }
}

extension View {
    @ViewBuilder
    func lgMorphTile(
        id: String,
        namespace: Namespace.ID?,
        selected: Bool,
        r: CGFloat = LG.rTile
    ) -> some View {
        if #available(macOS 26, *), let namespace {
            self.modifier(LGGlassTileModifier(id: id, namespace: namespace, selected: selected, corner: r))
        } else {
            self.lgTile(selected: selected, r: r)
        }
    }
}
