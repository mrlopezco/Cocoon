import Combine
import SwiftUI

// MARK: - Interaction state (no @State — ObservableObject for menu-bar / CLI builds)

final class EqualizerUIState: ObservableObject {
    @Published var displayBands = EQBands()
    @Published var selection: EQActiveSelection = .custom
    @Published private(set) var isDragging = false
    @Published private(set) var activeDragBand: Int?

    var onApplyBands: ((EQBands) -> Void)?

    private var debounceItem: DispatchWorkItem?
    private let debounceInterval: TimeInterval = 0.1

    func bindDeviceEQ(_ bands: EQBands, slots: [EQCustomSlot?]) {
        guard !isDragging else { return }
        displayBands = bands
        selection = inferredSelection(for: bands, slots: slots)
    }

    func inferredSelection(for bands: EQBands, slots: [EQCustomSlot?]) -> EQActiveSelection {
        if let preset = EQPreset.allCases.first(where: { $0.bands == bands }) {
            return .preset(preset)
        }
        if let idx = slots.enumerated().first(where: { $0.element?.bands == bands })?.offset {
            return .slot(index: idx)
        }
        return .custom
    }

    func selectPreset(_ preset: EQPreset, animated: Bool = true) {
        applySelectionAnimation(animated) {
            displayBands = preset.bands
            selection = .preset(preset)
        }
    }

    func selectSlot(_ slot: EQCustomSlot, index: Int, animated: Bool = true) {
        applySelectionAnimation(animated) {
            displayBands = slot.bands
            selection = .slot(index: index)
        }
    }

    func markCustom() {
        selection = .custom
    }

    func beginDrag(band: Int) {
        isDragging = true
        activeDragBand = band
        selection = .custom
    }

    func setBandValue(_ band: Int, _ value: Int) {
        var next = displayBands
        next[band] = value
        displayBands = next
        selection = .custom
        scheduleDebouncedApply()
    }

    func endDrag() {
        isDragging = false
        activeDragBand = nil
        debounceItem?.cancel()
        onApplyBands?(displayBands)
    }

    private func scheduleDebouncedApply() {
        debounceItem?.cancel()
        let bands = displayBands
        let work = DispatchWorkItem { [weak self] in
            self?.onApplyBands?(bands)
        }
        debounceItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    private func applySelectionAnimation(_ animated: Bool, _ changes: () -> Void) {
        if animated {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.78)) {
                changes()
            }
        } else {
            changes()
        }
    }
}

// MARK: - Curve geometry

private enum EQGraphLayout {
    static let bandX: [CGFloat] = [0.1, 0.5, 0.9]
    static let verticalPad: CGFloat = 16
    static let minDB = -10
    static let maxDB = 10

    static func y(for value: Int, in height: CGFloat) -> CGFloat {
        let plotH = height - verticalPad * 2
        let t = CGFloat(value - minDB) / CGFloat(maxDB - minDB)
        return verticalPad + plotH * (1 - t)
    }

    static func value(for y: CGFloat, in height: CGFloat) -> Int {
        let plotH = height - verticalPad * 2
        let clampedY = min(max(y, verticalPad), height - verticalPad)
        let t = 1 - (clampedY - verticalPad) / plotH
        let raw = CGFloat(minDB) + t * CGFloat(maxDB - minDB)
        return Int(raw.rounded())
    }

    static func point(band: Int, bands: EQBands, in size: CGSize) -> CGPoint {
        let x = bandX[band] * size.width
        let y = y(for: bands[band], in: size.height)
        return CGPoint(x: x, y: y)
    }

    static func curvePoints(bands: EQBands, in size: CGSize) -> [CGPoint] {
        (0..<3).map { point(band: $0, bands: bands, in: size) }
    }
}

private struct EQCurveShape: Shape {
    var bands: EQBands
    var closedFill: Bool

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get {
            AnimatablePair(
                AnimatablePair(Double(bands.bass), Double(bands.mid)),
                Double(bands.treble)
            )
        }
        set {
            bands.bass = Int(newValue.first.first.rounded())
            bands.mid = Int(newValue.first.second.rounded())
            bands.treble = Int(newValue.second.rounded())
        }
    }

    func path(in rect: CGRect) -> Path {
        let pts = EQGraphLayout.curvePoints(bands: bands, in: rect.size)
        var path = Path()
        guard pts.count == 3 else { return path }

        path.move(to: pts[0])
        let c1 = CGPoint(x: (pts[0].x + pts[1].x) / 2, y: pts[0].y)
        let c2 = CGPoint(x: (pts[0].x + pts[1].x) / 2, y: pts[1].y)
        path.addCurve(to: pts[1], control1: c1, control2: c2)

        let c3 = CGPoint(x: (pts[1].x + pts[2].x) / 2, y: pts[1].y)
        let c4 = CGPoint(x: (pts[1].x + pts[2].x) / 2, y: pts[2].y)
        path.addCurve(to: pts[2], control1: c3, control2: c4)

        if closedFill {
            path.addLine(to: CGPoint(x: pts[2].x, y: rect.maxY))
            path.addLine(to: CGPoint(x: pts[0].x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

// MARK: - Interactive graph view

struct EQInteractiveGraph: View {
    @ObservedObject var ui: EqualizerUIState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            graphCanvas
            HStack {
                ForEach(Array(EQBands.bandLabels.enumerated()), id: \.offset) { idx, label in
                    VStack(spacing: 4) {
                        Text(label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(formatDB(ui.displayBands[idx]))
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var graphCanvas: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                grid(in: size)

                EQCurveShape(bands: ui.displayBands, closedFill: true)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.accentColor.opacity(0.22),
                                Color.accentColor.opacity(0.04),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                EQCurveShape(bands: ui.displayBands, closedFill: false)
                    .stroke(Color.accentColor.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                ForEach(0..<3, id: \.self) { band in
                    handle(band: band, size: size)
                }
            }
        }
        .frame(height: 156)
        .lgCard(r: LG.rCard)   // ← Liquid Glass background for EQ graph
    }

    private func grid(in size: CGSize) -> some View {
        let zeroY = EQGraphLayout.y(for: 0, in: size.height)
        return ZStack {
            Path { p in
                p.move(to: CGPoint(x: 0, y: zeroY))
                p.addLine(to: CGPoint(x: size.width, y: zeroY))
            }
            .stroke(Color.primary.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))

            ForEach([-10, -5, 5, 10], id: \.self) { db in
                let y = EQGraphLayout.y(for: db, in: size.height)
                Path { p in
                    p.move(to: CGPoint(x: 8, y: y))
                    p.addLine(to: CGPoint(x: size.width - 8, y: y))
                }
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            }
        }
    }

    // MARK: EQ handle — Liquid Glass circle on macOS 26+, classic ring on macOS 13

    private func handle(band: Int, size: CGSize) -> some View {
        let pt = EQGraphLayout.point(band: band, bands: ui.displayBands, in: size)
        let active = ui.activeDragBand == band
        let w: CGFloat = active ? 18 : 16

        return Group {
            Circle()
                .fill(Color(nsColor: .controlBackgroundColor))
                .frame(width: w, height: w)
                .overlay(
                    Circle()
                        .strokeBorder(
                            Color.accentColor.opacity(active ? 1 : 0.8),
                            lineWidth: active ? 2.5 : 2
                        )
                )
                .shadow(color: .black.opacity(0.12), radius: active ? 3 : 1.5, y: 1)
        }
        .shadow(
            color: Color.accentColor.opacity(active ? 0.35 : 0.1),
            radius: active ? 6 : 2,
            y: 1
        )
        .position(pt)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if ui.activeDragBand != band {
                        ui.beginDrag(band: band)
                    }
                    let v = EQGraphLayout.value(for: value.location.y, in: size.height)
                    ui.setBandValue(band, v)
                }
                .onEnded { _ in
                    ui.endDrag()
                }
        )
        .accessibilityLabel(EQBands.bandLabels[band])
        .accessibilityValue(formatDB(ui.displayBands[band]))
    }

    private func formatDB(_ value: Int) -> String {
        value >= 0 ? "+\(value) dB" : "\(value) dB"
    }
}
