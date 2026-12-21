import Cocoa
import IOBluetooth

/// RFCOMM / BMAP session with Bose devices.
final class BoseManager: NSObject, IOBluetoothRFCOMMChannelDelegate {
    static let shared = BoseManager()

    private var channel: IOBluetoothRFCOMMChannel?
    private var responseData: [UInt8] = []
    private var responseReceived = false
    private var btThread: Thread?
    private var btRunLoop: RunLoop?
    private let ready = DispatchSemaphore(value: 0)
    private let logFile: FileHandle?
    private var reconnectTimer: Timer?
    private var pollTimer: Timer?
    private var connectNotification: IOBluetoothUserNotification?
    private var trackedAddress: String?
    private var reconnectAttempt = 0
    private var isConnecting = false
    /// If a connect was requested while one was already running, run again after.
    private var connectQueued = false
    /// After intentional power-off, skip auto-reconnect when RFCOMM closes.
    private var suppressReconnectAfterPowerOff = false

    var isConnected: Bool { channel != nil }
    var isAttemptingConnection: Bool { isConnecting }
    var currentMode: NoiseMode = .quiet
    var isCustomMode: Bool = false
    var audioSettings = AudioSettings()
    var eq = EQBands()
    var hasEQ: Bool = false
    var batteryPrimary: Int = -1
    var batteryLeft: Int = -1
    var batteryRight: Int = -1
    var batteryCase: Int = -1
    /// From GET [2.5] ChargerDetect (`1` = charging). False when disconnected or the last GET failed.
    var isCharging: Bool = false
    var deviceName: String = "Bose Device"
    var deviceInfo = DeviceInfo()
    var deviceInfoLoading = false
    var onUpdate: (() -> Void)?
    var onBatteryChange: ((Int) -> Void)?

    var effectiveBatteryPercent: Int {
        if batteryPrimary >= 0 { return batteryPrimary }
        let buds = [batteryLeft, batteryRight].filter { $0 >= 0 }
        if let m = buds.min() { return m }
        return batteryCase
    }

    var hasBatteryReading: Bool { effectiveBatteryPercent >= 0 }

    private static let bosePatterns = [
        "QC Ultra",
        "QuietComfort Ultra",
        "QuietComfort Earbuds",
        "QC Earbuds"
    ]

    override init() {
        let logPath = "/tmp/bosecontrol.log"
        FileManager.default.createFile(atPath: logPath, contents: nil)
        logFile = FileHandle(forWritingAtPath: logPath)
        super.init()
        startBTThread()
        registerConnectNotifications()
    }

    func log(_ msg: String) {
        let ts = ISO8601DateFormatter().string(from: Date())
        let line = "[\(ts)] \(msg)\n"
        logFile?.write(line.data(using: .utf8)!)
    }

    private func startBTThread() {
        btThread = Thread { [weak self] in
            self?.btRunLoop = RunLoop.current
            self?.ready.signal()
            let port = Port()
            RunLoop.current.add(port, forMode: .default)
            RunLoop.current.run()
        }
        btThread?.name = "BoseControl-BT"
        btThread?.start()
        ready.wait()
    }

    // MARK: - System BT connect notifications

    private func registerConnectNotifications() {
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(deviceConnected(_:device:))
        )
        log("Registered for IOBluetooth connect notifications")
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let name = device.name ?? ""
        let addr = device.addressString ?? "?"
        let matches = Self.bosePatterns.contains { name.localizedCaseInsensitiveContains($0) }
        guard matches else { return }
        log("🔔 System connected: \(name) [\(addr)]")
        trackedAddress = addr
        // Defer onto BT thread; give ACL a moment before RFCOMM
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.connectAsync()
        }
    }

    func connectAsync() {
        perform(#selector(doConnect), on: btThread!, with: nil, waitUntilDone: false)
    }

    private func findBoseDevice() -> IOBluetoothDevice? {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
            log("No paired devices")
            return nil
        }
        log("Scanning \(paired.count) paired devices...")

        // Deduplicate by address — pairedDevices can list the same headset twice.
        var seen = Set<String>()
        var candidates: [(IOBluetoothDevice, Bool)] = []
        for dev in paired {
            let name = dev.name ?? ""
            let addr = (dev.addressString ?? "").lowercased()
            let matches = Self.bosePatterns.contains { name.localizedCaseInsensitiveContains($0) }
            guard matches else { continue }
            if !addr.isEmpty, seen.contains(addr) { continue }
            if !addr.isEmpty { seen.insert(addr) }
            // NOTE: isConnected() often lies (false while A2DP audio is active). Log only.
            log("  Candidate: \(name) [\(dev.addressString ?? "?")] isConnected()=\(dev.isConnected())")
            candidates.append((dev, dev.isConnected()))
        }

        if let connected = candidates.first(where: { $0.1 }) {
            return connected.0
        }
        return candidates.first?.0
    }

    /// Close any stale RFCOMM channel before opening a new one (helps after unclean exits).
    private func closeChannelIfNeeded() {
        if let ch = channel {
            log("Closing existing RFCOMM before reconnect...")
            _ = ch.close()
            channel = nil
            clearBatteryState()
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }
    }

    @objc private func doConnect() {
        if channel != nil {
            log("Already connected — skip")
            connectQueued = false
            return
        }
        if isConnecting {
            // Don't drop the request — e.g. system "connected" fired during openConnection wait.
            log("Connect already in progress — queue another attempt")
            connectQueued = true
            return
        }
        isConnecting = true
        connectQueued = false
        DispatchQueue.main.async { self.onUpdate?() }
        defer {
            isConnecting = false
            DispatchQueue.main.async { self.onUpdate?() }
            if self.connectQueued, self.channel == nil {
                self.connectQueued = false
                self.log("Running queued connect…")
                self.doConnect()
            }
        }

        closeChannelIfNeeded()

        guard let dev = findBoseDevice() else {
            log("❌ No Bose device found")
            startReconnectTimer()
            return
        }
        trackedAddress = dev.addressString
        log("Found: \(dev.name ?? "unknown") [\(dev.addressString ?? "?")]")
        log("IOBluetooth isConnected()=\(dev.isConnected()) — not trusted; always try RFCOMM")

        // Best-effort ACL bring-up. Do NOT abort if isConnected() stays false —
        // on macOS this flag is often wrong while A2DP/HFP audio is already playing
        // (verified on QC Ultra 2 HP / quietdeck notes).
        if !dev.isConnected() {
            log("openConnection (best-effort)...")
            _ = dev.openConnection(nil)
            let deadline = Date().addingTimeInterval(3.0)
            while !dev.isConnected() && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            log("Post-wait isConnected()=\(dev.isConnected()) — proceeding to RFCOMM either way")
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }

        if openRFCOMM(on: dev) {
            reconnectAttempt = 0
            stopReconnectTimer()
            let drainEnd = Date().addingTimeInterval(1.2)
            while Date() < drainEnd {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            log("Drained initial, querying state...")
            doRefreshState()
            doRefreshDeviceInfo()
            startPollTimer()
        } else {
            // One quick retry — common after channel lockout clears
            log("RFCOMM failed — retry once after delay...")
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            closeChannelIfNeeded()
            if openRFCOMM(on: dev) {
                reconnectAttempt = 0
                stopReconnectTimer()
                doRefreshState()
                doRefreshDeviceInfo()
                startPollTimer()
            } else {
                startReconnectTimer()
            }
        }
    }

    private func openRFCOMM(on dev: IOBluetoothDevice) -> Bool {
        log("Opening RFCOMM ch 2...")
        var chan: IOBluetoothRFCOMMChannel?
        let result = dev.openRFCOMMChannelSync(&chan, withChannelID: 2, delegate: self)
        log("RFCOMM result: \(result)")
        if result == kIOReturnSuccess, let c = chan {
            channel = c
            deviceName = dev.name ?? "Bose Device"
            log("✅ Connected to \(deviceName)")
            return true
        }
        log("❌ RFCOMM failed: \(result)")
        return false
    }

    @objc private func doRefreshState() {
        guard channel != nil else { return }
        log("refreshState")

        if let resp = sendAndWait(bmapPacket(fblock: 31, func_id: 3, op: 1)) {
            log("mode: \(resp.map { String(format: "%02x", $0) }.joined(separator: " "))")
            if resp.count >= 5 && resp[2] & 0x0F == 3 {
                applyModeByte(resp[4])
            }
        } else {
            log("mode: timeout")
        }

        if let resp = sendAndWait(bmapPacket(fblock: 31, func_id: 10, op: 1)) {
            log("audio: \(resp.map { String(format: "%02x", $0) }.joined(separator: " "))")
            if resp.count >= 5 && resp[2] & 0x0F == 3,
               let s = AudioSettings.parse(Array(resp[4...])) {
                audioSettings = s
                log("audioSettings: cnc=\(s.cnc) spatial=\(s.spatial) wind=\(s.wind) anc=\(s.anc)")
            }
        } else {
            log("audio: timeout")
        }

        if let resp = sendAndWait(bmapPacket(fblock: 2, func_id: 2, op: 1)) {
            log("batt: \(resp.map { String(format: "%02x", $0) }.joined(separator: " "))")
            if resp.count >= 5 && resp[2] & 0x0F == 3 {
                parseBatteryPayload(Array(resp[4...]))
            }
        } else {
            log("batt: timeout")
        }

        refreshChargerDetect()

        if let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 7, op: 1)) {
            log("eq: \(resp.map { String(format: "%02x", $0) }.joined(separator: " "))")
            if resp.count >= 5 && resp[2] & 0x0F == 3 {
                parseEQPayload(Array(resp[4...]))
            }
        } else {
            log("eq: timeout")
        }

        let batt = effectiveBatteryPercent
        DispatchQueue.main.async {
            self.onUpdate?()
            if batt >= 0 { self.onBatteryChange?(batt) }
        }
    }

    /// Public: refresh extended device inspector fields.
    func refreshDeviceInfo() {
        perform(#selector(doRefreshDeviceInfo), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func doRefreshDeviceInfo() {
        guard channel != nil else { return }
        deviceInfoLoading = true
        DispatchQueue.main.async { self.onUpdate?() }
        queryIdentityFields()
        queryExtendedDeviceFields()
        refreshChargerDetect()
        deviceInfo.lastUpdated = Date()
        deviceInfoLoading = false
        log("deviceInfo refreshed")
        DispatchQueue.main.async { self.onUpdate?() }
    }

    private func queryIdentityFields() {
        deviceInfo.bluetoothAddress = trackedAddress ?? deviceInfo.bluetoothAddress

        // Firmware [0.5]
        if let resp = sendAndWait(bmapPacket(fblock: 0, func_id: 5, op: 1)),
           resp.count >= 5, resp[2] & 0x0F == 3 {
            let payload = Array(resp[4...])
            if let s = String(bytes: payload, encoding: .utf8)?
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty {
                deviceInfo.firmware = s
                log("firmware: \(s)")
            }
        }

        // Product name [1.2]
        if let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 2, op: 1)),
           resp.count >= 5, resp[2] & 0x0F == 3 {
            var payload = Array(resp[4...])
            if payload.first == 0x00 { payload.removeFirst() }
            if let s = String(bytes: payload, encoding: .utf8)?
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty {
                deviceInfo.productName = s
                log("productName: \(s)")
            }
        }
    }

    private func queryExtendedDeviceFields() {
        // CNC info [1.5] → [max, current, …]
        if let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 5, op: 1)),
           resp.count >= 6, resp[2] & 0x0F == 3 {
            let payload = Array(resp[4...])
            if payload.count >= 2 {
                deviceInfo.cncMax = Int(payload[0])
                deviceInfo.cncReported = Int(payload[1])
                log("cncInfo max=\(deviceInfo.cncMax) current=\(deviceInfo.cncReported)")
            }
        }

        // Multipoint [1.10]
        if let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 10, op: 1)),
           resp.count >= 5, resp[2] & 0x0F == 3 {
            let payload = Array(resp[4...])
            if let b = payload.first {
                // Observed: bit0 on/off among status bits (06 off, 07 on)
                deviceInfo.multipoint = (b & 0x01) != 0 ? "On" : "Off"
                log("multipoint raw=\(String(format: "%02x", b)) → \(deviceInfo.multipoint)")
            }
        }

        // Sidetone [1.11]
        if let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 11, op: 1)),
           resp.count >= 5, resp[2] & 0x0F == 3 {
            let payload = Array(resp[4...])
            deviceInfo.sidetone = describeSidetone(payload)
            log("sidetone: \(deviceInfo.sidetone) raw=\(payload.map { String(format: "%02x", $0) }.joined(separator: " "))")
        }

        // Auto play/pause [1.24]
        if let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 24, op: 1)),
           resp.count >= 5, resp[2] & 0x0F == 3 {
            let on = (resp[4] != 0)
            deviceInfo.autoPlayPause = on ? "On" : "Off"
        }

        // Auto answer [1.27]
        if let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 27, op: 1)),
           resp.count >= 5, resp[2] & 0x0F == 3 {
            let on = (resp[4] != 0)
            deviceInfo.autoAnswer = on ? "On" : "Off"
        }

        // Active source [5.1]
        if let resp = sendAndWait(bmapPacket(fblock: 5, func_id: 1, op: 1)),
           resp.count >= 5, resp[2] & 0x0F == 3 {
            let payload = Array(resp[4...])
            deviceInfo.activeSource = describeActiveSource(payload)
            log("activeSource: \(deviceInfo.activeSource)")
        }
    }

    private func describeSidetone(_ payload: [UInt8]) -> String {
        // Common layout includes a level enum; fall back to hex if unknown.
        guard let level = payload.first else { return "—" }
        switch level {
        case 0: return "Off"
        case 1: return "Low"
        case 2: return "Medium"
        case 3: return "High"
        default: return "Raw \(payload.map { String(format: "%02x", $0) }.joined(separator: " "))"
        }
    }

    private func describeActiveSource(_ payload: [UInt8]) -> String {
        // [supported(2), type, mac(6)] per quietdeck — tolerate shorter payloads
        if payload.count >= 9 {
            let type = payload[2]
            let mac = payload[3..<9].map { String(format: "%02X", $0) }.joined(separator: ":")
            let typeName: String
            switch type {
            case 1: typeName = "Computer"
            case 2: typeName = "Phone"
            default: typeName = "Type \(type)"
            }
            return "\(typeName) · \(mac)"
        }
        if payload.isEmpty { return "—" }
        return payload.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private func applyModeByte(_ byte: UInt8) {
        if byte == 0xFF {
            isCustomMode = true
        } else if let mode = NoiseMode(rawValue: byte) {
            currentMode = mode
            isCustomMode = false
        } else {
            isCustomMode = true
            log("Unknown mode index: \(byte)")
        }
    }

    private func parseBatteryPayload(_ payload: [UInt8]) {
        batteryPrimary = -1
        batteryLeft = -1
        batteryRight = -1
        batteryCase = -1

        var i = 0
        while i + 3 < payload.count {
            let level = Int(payload[i])
            let devId = payload[i + 3]
            switch devId {
            case 0: batteryPrimary = level
            case 1: batteryLeft = level
            case 2: batteryRight = level
            case 3, 4: batteryCase = level
            default: break
            }
            i += 4
        }
        if batteryPrimary < 0 && batteryLeft < 0 && payload.count == 1 {
            batteryPrimary = Int(payload[0])
        }
        log("battery: primary=\(batteryPrimary) L=\(batteryLeft) R=\(batteryRight) C=\(batteryCase)")
    }

    /// GET [2.5] ChargerDetect — verified on QC Ultra 2 HP: `00` unplugged, `01` charging.
    private func refreshChargerDetect() {
        guard let resp = sendAndWait(bmapPacket(fblock: 2, func_id: 5, op: 1)) else {
            log("charger: timeout")
            // A failed poll must not keep advertising a prior charging state.
            isCharging = false
            return
        }
        let hex = resp.map { String(format: "%02x", $0) }.joined(separator: " ")
        let op = resp.count >= 3 ? resp[2] & 0x0F : 0xFF
        if op == 4 {
            log("charger: unsupported raw=\(hex)")
            isCharging = false
            return
        }
        guard op == 3, resp.count >= 5 else {
            log("charger: unexpected raw=\(hex)")
            isCharging = false
            return
        }
        isCharging = resp[4] != 0
        log("charger: \(isCharging ? "charging" : "unplugged") raw=\(hex)")
    }

    private func clearBatteryState() {
        batteryPrimary = -1
        batteryLeft = -1
        batteryRight = -1
        batteryCase = -1
        isCharging = false
    }

    private func parseEQPayload(_ payload: [UInt8]) {
        var bass = 0, mid = 0, treble = 0
        var found = false
        var i = 0
        while i + 3 < payload.count {
            let current = Int(Int8(bitPattern: payload[i + 2]))
            switch payload[i + 3] {
            case 0: bass = current; found = true
            case 1: mid = current; found = true
            case 2: treble = current; found = true
            default: break
            }
            i += 4
        }
        if found {
            eq = EQBands(bass: bass, mid: mid, treble: treble)
            hasEQ = true
            log("eq bands: \(eq.summary)")
        }
    }

    private func sendAndWait(_ packet: [UInt8], timeout: TimeInterval = 2.0) -> [UInt8]? {
        guard let channel = channel else { return nil }
        responseData = []
        responseReceived = false

        var pkt = packet
        let writeOK = pkt.withUnsafeMutableBufferPointer { buf -> Bool in
            channel.writeSync(buf.baseAddress!, length: UInt16(buf.count)) == kIOReturnSuccess
        }
        guard writeOK else { log("write FAILED"); return nil }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline && !responseReceived {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return responseReceived ? responseData : nil
    }

    func refreshState() {
        perform(#selector(doRefreshState), on: btThread!, with: nil, waitUntilDone: false)
    }

    // MARK: - Writes

    private var pendingMode: NoiseMode = .quiet
    private var pendingCNC: UInt8 = 0
    private var pendingEQ = EQBands()

    func setMode(_ mode: NoiseMode) {
        pendingMode = mode
        perform(#selector(doSetMode), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func doSetMode() {
        let mode = pendingMode
        log("setMode: \(mode.label)")
        let resp = sendAndWait(bmapPacket(fblock: 31, func_id: 3, op: 5, payload: [mode.rawValue, 0x00]))
        if let r = resp, r.count >= 5 {
            let op = r[2] & 0x0F
            if op == 6 || op == 3 {
                currentMode = mode
                isCustomMode = false
                log("✅ mode switched")
                if let audioResp = sendAndWait(bmapPacket(fblock: 31, func_id: 10, op: 1)),
                   audioResp.count >= 9, audioResp[2] & 0x0F == 3,
                   let s = AudioSettings.parse(Array(audioResp[4...])) {
                    audioSettings = s
                }
            } else {
                log("❌ mode switch failed: \(r.map { String(format: "%02x", $0) }.joined(separator: " "))")
            }
        } else {
            log("❌ mode switch failed: nil")
        }
        DispatchQueue.main.async { self.onUpdate?() }
    }

    func setANCOff() {
        perform(#selector(doSetANCOff), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func doSetANCOff() {
        log("setANCOff (Off)")
        var s = audioSettings
        s.anc = 0
        s.spatial = 0
        s.autoCnc = 0
        if writeAudioSettings(s) {
            audioSettings = s
            isCustomMode = true
            log("✅ Off (ANC disabled)")
        } else {
            log("❌ Off failed")
        }
        DispatchQueue.main.async { self.onUpdate?() }
    }

    func setCNCLevel(_ level: UInt8) {
        pendingCNC = min(level, 10)
        perform(#selector(doSetCNC), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func doSetCNC() {
        let level = pendingCNC
        log("setCNC: \(level)")
        var s = audioSettings
        s.cnc = level
        s.autoCnc = 0
        // Dragging the Noise Level slider implies "custom noise profile" — the
        // Bose/Apple blend UX always has ANC engaged. Without this the slider
        // is a no-op after the user picked Off, and the Noise Level card's
        // blue "custom active" border never appears because isActiveCustom
        // requires !isANCOff.
        s.anc = 1
        if writeAudioSettings(s) {
            audioSettings = s
            isCustomMode = true
            log("✅ CNC set to \(level)")
        } else {
            log("❌ CNC set failed")
        }
        DispatchQueue.main.async { self.onUpdate?() }
    }

    private func writeAudioSettings(_ s: AudioSettings) -> Bool {
        let resp = sendAndWait(bmapPacket(fblock: 31, func_id: 10, op: 2, payload: s.payload))
        guard let r = resp, r.count >= 5, r[2] & 0x0F == 3 else {
            log("audio write RX: \(resp?.map { String(format: "%02x", $0) }.joined(separator: " ") ?? "nil")")
            return false
        }
        if let parsed = AudioSettings.parse(Array(r[4...])) {
            audioSettings = parsed
        }
        return true
    }

    func applyEQPreset(_ preset: EQPreset) {
        applyEQBands(preset.bands)
    }

    func applyEQBands(_ bands: EQBands) {
        pendingEQ = bands
        perform(#selector(doApplyEQ), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func doApplyEQ() {
        let bands = pendingEQ
        log("applyEQ: \(bands.summary)")
        let writes: [(Int, UInt8)] = [(bands.bass, 0), (bands.mid, 1), (bands.treble, 2)]
        var last: EQBands?
        for (value, band) in writes {
            let clamped = max(-10, min(10, value))
            let byte = UInt8(bitPattern: Int8(clamped))
            let resp = sendAndWait(bmapPacket(fblock: 1, func_id: 7, op: 2, payload: [byte, band]))
            if let r = resp, r.count >= 5, r[2] & 0x0F == 3 {
                parseEQPayload(Array(r[4...]))
                last = eq
            } else {
                log("❌ EQ band \(band) failed: \(resp?.map { String(format: "%02x", $0) }.joined(separator: " ") ?? "nil")")
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        }
        if let last {
            eq = last
            hasEQ = true
            log("✅ EQ applied: \(eq.summary)")
        }
        DispatchQueue.main.async { self.onUpdate?() }
    }

    func powerOff() {
        perform(#selector(doPowerOff), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func doPowerOff() {
        guard channel != nil else {
            log("powerOff: no channel — skip")
            return
        }
        suppressReconnectAfterPowerOff = true
        log("powerOff: START [7.4] 00")
        let resp = sendAndWait(bmapPacket(fblock: 7, func_id: 4, op: 5, payload: [0x00]))
        let channelGone = channel == nil
        var success = channelGone
        if let r = resp, r.count >= 3 {
            let op = r[2] & 0x0F
            if op == 6 || op == 3 {
                success = true
            }
            log("powerOff RX: \(r.map { String(format: "%02x", $0) }.joined(separator: " "))")
        } else if !channelGone {
            log("powerOff RX: nil")
        }

        if success {
            log("✅ powerOff")
            stopPollTimer()
            stopReconnectTimer()
            if channel != nil {
                _ = channel?.close()
                channel = nil
            }
            clearBatteryState()
            hasEQ = false
            // Keep suppress flag until rfcommChannelClosed (if it fires after close),
            // or clear now if the channel already dropped during sendAndWait.
            if channelGone {
                suppressReconnectAfterPowerOff = false
            }
        } else {
            suppressReconnectAfterPowerOff = false
            log("❌ powerOff failed")
        }
        DispatchQueue.main.async { self.onUpdate?() }
    }

    func disconnect() {
        stopPollTimer()
        stopReconnectTimer()
        _ = channel?.close()
        channel = nil
        clearBatteryState()
        hasEQ = false
        DispatchQueue.main.async { self.onUpdate?() }
    }

    func reconnect() {
        log("reconnect requested")
        perform(#selector(doForcedReconnect), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func doForcedReconnect() {
        suppressReconnectAfterPowerOff = false
        stopPollTimer()
        closeChannelIfNeeded()
        reconnectAttempt = 0
        doConnect()
    }

    // MARK: - RFCOMM Delegate

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data ptr: UnsafeMutableRawPointer!, length len: Int) {
        let bytes = Array(UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: UInt8.self), count: len))
        log("RX(\(len)): \(bytes.prefix(20).map { String(format: "%02x", $0) }.joined(separator: " "))")

        if bytes.count >= 5 && bytes[0] == 0x1F && bytes[1] == 0x03 && bytes[2] & 0x0F == 3 {
            applyModeByte(bytes[4])
            if let mode = NoiseMode(rawValue: bytes[4]) {
                log("📡 Unsolicited mode change: \(mode.label)")
            } else if bytes[4] == 0xFF {
                log("📡 Unsolicited mode change: Custom")
            }
            DispatchQueue.main.async { self.onUpdate?() }
        }

        responseData = bytes
        responseReceived = true
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        log("CLOSED")
        channel = nil
        clearBatteryState()
        stopPollTimer()
        if suppressReconnectAfterPowerOff {
            log("Skipping auto-reconnect after powerOff")
            suppressReconnectAfterPowerOff = false
            stopReconnectTimer()
        } else {
            startReconnectTimer()
        }
        DispatchQueue.main.async { self.onUpdate?() }
    }

    // MARK: - Reconnect with backoff

    private func reconnectInterval() -> TimeInterval {
        let base = pow(2.0, Double(min(reconnectAttempt, 4))) // 1,2,4,8,16
        return min(max(base, 2.0), 30.0)
    }

    private func startReconnectTimer() {
        stopReconnectTimer()
        let interval = reconnectInterval()
        log("Starting auto-reconnect (in \(Int(interval))s, attempt \(reconnectAttempt + 1))")
        perform(#selector(scheduleReconnectTimer), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func scheduleReconnectTimer() {
        let interval = reconnectInterval()
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.reconnectTimer = nil
            if self.channel == nil {
                self.reconnectAttempt += 1
                self.log("Auto-reconnect attempt \(self.reconnectAttempt)...")
                self.doConnect()
                if self.channel == nil {
                    self.startReconnectTimer()
                } else {
                    self.reconnectAttempt = 0
                }
            }
        }
    }

    private func stopReconnectTimer() {
        reconnectTimer?.invalidate()
        reconnectTimer = nil
    }

    private func startPollTimer() {
        stopPollTimer()
        log("Starting state poll (15s)")
        perform(#selector(schedulePollTimer), on: btThread!, with: nil, waitUntilDone: false)
    }

    @objc private func schedulePollTimer() {
        // Slower poll — popover open triggers an immediate refresh
        pollTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            guard let self = self, self.channel != nil else { return }
            self.log("Poll refresh")
            self.doRefreshState()
        }
    }

    private func stopPollTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
