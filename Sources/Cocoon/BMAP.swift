import Foundation

func bmapPacket(fblock: UInt8, func_id: UInt8, op: UInt8, payload: [UInt8] = []) -> [UInt8] {
    return [fblock, func_id, op & 0x0F, UInt8(payload.count)] + payload
}

/// Built-in listening modes switched via START [31.3].
/// UI labels follow Apple Control Center naming where they map cleanly;
/// Immersion / Cinema are Bose spatial presets (no Apple Adaptive equivalent).
enum NoiseMode: UInt8, CaseIterable {
    case quiet = 0
    case aware = 1
    case immersion = 2
    case cinema = 3

    var label: String {
        switch self {
        case .quiet: return "Noise Cancellation"
        case .aware: return "Transparency"
        case .immersion: return "Immersion"
        case .cinema: return "Cinema"
        }
    }

    /// Compact Control Center–style label (may wrap in tiles).
    var shortLabel: String {
        switch self {
        case .quiet: return "Noise\nCancellation"
        case .aware: return "Transparency"
        case .immersion: return "Immersion"
        case .cinema: return "Cinema"
        }
    }

    var toolTip: String {
        switch self {
        case .quiet:
            return "Active Noise Cancellation. Uses microphones to cancel external and internal sounds before you hear them."
        case .aware:
            return "Transparency Mode. Pipes ambient sound through external microphones so you can hear your surroundings clearly."
        case .immersion:
            return "Bose Immersion — spatial audio with head tracking (motion)."
        case .cinema:
            return "Bose Cinema — spatial audio fixed to the room (still)."
        }
    }

    var symbolName: String {
        switch self {
        case .quiet: return "speaker.slash.fill"
        case .aware: return "ear"
        case .immersion: return "dot.radiowaves.left.and.right"
        case .cinema: return "film"
        }
    }

    /// Fallback if a symbol is missing on older macOS (blank image → white tile look).
    var symbolFallback: String {
        switch self {
        case .quiet: return "speaker.slash.fill"
        case .aware: return "ear.fill"
        case .immersion: return "antenna.radiowaves.left.and.right"
        case .cinema: return "tv"
        }
    }

    static var noiseControlModes: [NoiseMode] { [.quiet, .aware] }
    static var spatialModes: [NoiseMode] { [.immersion, .cinema] }
}

let offModeToolTip =
    "Off. Disables all active noise processing, leaving only passive physical isolation from the ear tips or cushions."

struct AudioSettings {
    var cnc: UInt8 = 0
    var autoCnc: UInt8 = 0
    var spatial: UInt8 = 0
    var wind: UInt8 = 0
    var anc: UInt8 = 1

    var isANCOff: Bool { anc == 0 }
    var payload: [UInt8] { [cnc, autoCnc, spatial, wind, anc] }

    static func parse(_ bytes: [UInt8]) -> AudioSettings? {
        guard bytes.count >= 5 else { return nil }
        return AudioSettings(
            cnc: bytes[0],
            autoCnc: bytes[1],
            spatial: bytes[2],
            wind: bytes[3],
            anc: bytes[4]
        )
    }
}

struct EQBands: Equatable, Codable {
    var bass: Int = 0
    var mid: Int = 0
    var treble: Int = 0
    var summary: String { "B \(bass) · M \(mid) · T \(treble)" }

    subscript(index: Int) -> Int {
        get {
            switch index {
            case 0: return bass
            case 1: return mid
            default: return treble
            }
        }
        set {
            let clamped = max(-10, min(10, newValue))
            switch index {
            case 0: bass = clamped
            case 1: mid = clamped
            default: treble = clamped
            }
        }
    }

    static let bandLabels = ["Bass", "Mid", "Treble"]
}

struct EQCustomSlot: Equatable, Codable {
    var name: String
    var bands: EQBands
}

enum EQActiveSelection: Equatable {
    case preset(EQPreset)
    case custom
    case slot(index: Int)

    var label: String {
        switch self {
        case .preset(let p): return p.label
        case .custom: return "Custom"
        case .slot: return "Custom Slot"
        }
    }

    func isPreset(_ preset: EQPreset) -> Bool {
        if case .preset(let p) = self { return p == preset }
        return false
    }

    func isSlot(_ index: Int) -> Bool {
        if case .slot(let i) = self { return i == index }
        return false
    }
}

/// Snapshot of values readable over BMAP / Bluetooth for the Device inspector.
struct DeviceInfo: Equatable {
    var bluetoothAddress: String = "—"
    var productName: String = "—"
    var firmware: String = "—"
    var multipoint: String = "—"
    var sidetone: String = "—"
    var autoPlayPause: String = "—"
    var autoAnswer: String = "—"
    var cncMax: Int = -1
    var cncReported: Int = -1
    var activeSource: String = "—"
    var lastUpdated: Date?
}

enum EQPreset: CaseIterable, Identifiable {
    case flat, bassBoost, podcast, bright

    var id: String { label }

    var label: String {
        switch self {
        case .flat: return "Flat"
        case .bassBoost: return "Bass Boost"
        case .podcast: return "Podcast"
        case .bright: return "Bright"
        }
    }

    var bands: EQBands {
        switch self {
        case .flat: return EQBands(bass: 0, mid: 0, treble: 0)
        case .bassBoost: return EQBands(bass: 4, mid: 0, treble: -1)
        case .podcast: return EQBands(bass: -2, mid: 3, treble: 2)
        case .bright: return EQBands(bass: -1, mid: 1, treble: 4)
        }
    }

    var symbolName: String {
        switch self {
        case .flat: return "slider.horizontal.3"
        case .bassBoost: return "speaker.wave.3.fill"
        case .podcast: return "mic.fill"
        case .bright: return "sun.max.fill"
        }
    }

    var symbolFallback: String {
        switch self {
        case .flat: return "slider.horizontal.3"
        case .bassBoost: return "speaker.wave.2.fill"
        case .podcast: return "mic"
        case .bright: return "sun.max"
        }
    }
}
