import Foundation
import Combine
import RideCurrentCore

struct ScannerState {
    var message: String = "点击开始扫描，选择车辆序列号"
    var name: String? = nil
    var serial: String? = nil
    var ready: Bool = false
    var active: Bool = false
}

struct ScanHit: Identifiable {
    let id = UUID()
    let board: UInt8
    let reg: UInt8
    let value: UInt16
}

final class MainTimer: RideTimer {
    private var token = 0

    func schedule(_ delay: TimeInterval, _ action: @escaping () -> Void) {
        token += 1
        let current = token
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.token == current else { return }
            action()
        }
    }

    func clear() {
        token += 1
    }
}

final class AppModel: ObservableObject {
    @Published var state = ScannerState()
    @Published var candidates: [VehicleCandidate] = []
    @Published var scanning = false
    @Published var scanMessage = "正在扫描附近车辆…"
    @Published var scanError: String? = nil

    @Published var boardText = "01"
    @Published var startText = "A0"
    @Published var endText = "B0"
    @Published var hits: [ScanHit] = []
    @Published var scanningRegs = false
    @Published var scanProgress = "连接车辆后可开始只读扫描"
    @Published var scanSummary = ""
    @Published var hasCachedKey = false

    private var session: ScannerSession?
    private var connectionToken: UUID?
    private let defaults = UserDefaults.standard
    private var scanGeneration = 0
    private var scanBoard: UInt8 = 0x01
    private var scanStart: Int = 0
    private var scanEnd: Int = 0
    private var scanTotal = 0
    private var scanIndex = 0

    private func keyID(_ name: String) -> String {
        "regscanner.pwd.\(name.uppercased())"
    }

    private func loadSavedKey(_ name: String) -> [UInt8]? {
        guard let text = defaults.string(forKey: keyID(name)) else { return nil }
        let bytes = Hex.decode(text)
        return bytes.count >= 16 ? bytes : nil
    }

    private func saveKey(_ serial: String, secret: [UInt8]) {
        let id = serial.isEmpty ? (state.name ?? "") : serial
        guard !id.isEmpty else { return }
        defaults.set(Hex.encode(secret), forKey: keyID(id))
        if let name = state.name, name.uppercased() != id.uppercased() {
            defaults.set(Hex.encode(secret), forKey: keyID(name))
        }
        hasCachedKey = true
    }

    private func refreshKeyFlag() {
        let id = state.serial ?? state.name
        hasCachedKey = id.map { defaults.string(forKey: keyID($0)) != nil } ?? false
    }

    func show(_ message: String) {
        state.message = message
    }

    func connect(_ candidate: VehicleCandidate) {
        if session != nil { return }
        let token = UUID()
        connectionToken = token
        stopScan()
        hits = []
        scanningRegs = false
        scanGeneration += 1
        scanProgress = "连接后可开始只读扫描"
        scanSummary = ""
        let link = BluetoothHub.shared.makeTransport(for: candidate)
        let saved = loadSavedKey(candidate.name)
        let session = ScannerSession(
            name: candidate.name,
            savedKey: saved,
            link: link,
            timer: MainTimer(),
            update: { [weak self] message in
                guard let self, self.connectionToken == token else { return }
                self.state.message = message
            },
            onReady: { [weak self] serial, secret in
                guard let self, self.connectionToken == token else { return }
                let sn = serial.isEmpty ? candidate.name : serial
                self.state.serial = sn
                self.state.ready = true
                self.state.message = "已认证 · 只读扫描就绪"
                self.saveKey(sn, secret: secret)
                self.candidates = []
                self.scanProgress = "已就绪，点击“开始扫描”"
            },
            disconnected: { [weak self] message in
                guard let self, self.connectionToken == token else { return }
                self.session = nil
                self.connectionToken = nil
                self.scanningRegs = false
                self.scanGeneration += 1
                self.state.ready = false
                self.state.active = false
                self.state.message = message
                self.refreshKeyFlag()
                if self.scanProgress.hasPrefix("扫描中") {
                    self.scanProgress = "连接已断开，扫描中止"
                }
            }
        )
        self.session = session
        self.state = ScannerState(message: "正在连接车辆…", name: candidate.name, serial: nil, ready: false, active: true)
        refreshKeyFlag()
        session.connect()
    }

    func disconnect() {
        session?.close()
    }

    func forgetCurrentKey() {
        guard let id = state.serial ?? state.name else { return }
        defaults.removeObject(forKey: keyID(id))
        if let name = state.name { defaults.removeObject(forKey: keyID(name)) }
        hasCachedKey = false
        state.message = "已清除本机缓存密钥，下次连接将重新配对"
    }

    func startDiscovery() {
        candidates = []
        scanError = nil
        scanning = true
        scanMessage = "正在扫描附近车辆…"
        BluetoothHub.shared.startScan(
            found: { [weak self] candidate in
                self?.candidates.append(candidate)
                self?.scanMessage = "选择车辆序列号"
            },
            finished: { [weak self] error in
                guard let self else { return }
                self.scanning = false
                if let error {
                    self.scanError = error
                    self.scanMessage = error
                    self.state.message = error
                } else {
                    self.scanError = nil
                    self.scanMessage = self.candidates.isEmpty ? "未找到车辆，请靠近后重试" : "选择车辆序列号"
                }
            }
        )
    }

    func stopScan() {
        BluetoothHub.shared.stopScan()
        scanning = false
        scanError = nil
    }

    func applyPreset(board: String, start: String, end: String) {
        boardText = board
        startText = start
        endText = end
        scanSummary = ""
    }

    static func parseHexByte(_ raw: String) -> UInt8? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if text.hasPrefix("0X") { text.removeFirst(2) }
        guard (1...2).contains(text.count), text.allSatisfy({ $0.isHexDigit }) else { return nil }
        return UInt8(text, radix: 16)
    }

    static func hex2(_ value: UInt8) -> String {
        String(format: "%02X", value)
    }

    static func hex4(_ value: UInt16) -> String {
        String(format: "%04X", value)
    }

    func startScan() {
        guard state.ready, let session, session.isReady else {
            scanSummary = "请先连接车辆并完成配对/认证"
            return
        }
        guard !scanningRegs else { return }
        guard let board = Self.parseHexByte(boardText),
              let start = Self.parseHexByte(startText),
              let end = Self.parseHexByte(endText) else {
            scanSummary = "格式错误：板号、起始、结束均填 1–2 位十六进制（00–FF）"
            return
        }
        guard start <= end else {
            scanSummary = "起始地址不能大于结束地址"
            return
        }
        hits = []
        scanSummary = ""
        scanningRegs = true
        scanGeneration += 1
        let generation = scanGeneration
        scanBoard = board
        scanStart = Int(start)
        scanEnd = Int(end)
        scanTotal = scanEnd - scanStart + 1
        scanIndex = 0
        scanProgress = "准备扫描 板 0x\(Self.hex2(board)) · 0x\(Self.hex2(start))–0x\(Self.hex2(end))（\(scanTotal) 个）"
        scanNext(generation: generation)
    }

    private func scanNext(generation: Int) {
        guard scanningRegs, generation == scanGeneration, let session, session.isReady else { return }
        if scanIndex >= scanTotal {
            finishScan(generation: generation)
            return
        }
        let reg = UInt8(scanStart + scanIndex)
        scanProgress = "扫描中 \(scanIndex + 1)/\(scanTotal) · 读 0x\(Self.hex2(reg)) · 命中 \(hits.count)"
        session.readRegister(board: scanBoard, reg: reg, length: 2, timeout: 0.55) { [weak self] result in
            guard let self, self.scanningRegs, generation == self.scanGeneration else { return }
            if case .success(let value) = result {
                self.hits.append(ScanHit(board: self.scanBoard, reg: reg, value: value))
            }
            self.scanIndex += 1
            DispatchQueue.main.async { self.scanNext(generation: generation) }
        }
    }

    private func finishScan(generation: Int) {
        guard generation == scanGeneration else { return }
        scanningRegs = false
        scanProgress = "扫描完成 · 已扫 \(scanTotal) 个 · 命中 \(hits.count) 个"
        scanSummary = hits.isEmpty ? "扫描完成：无应答（0 个命中）" : "扫描完成：命中 \(hits.count) 个寄存器"
    }

    func stopRegisterScan() {
        guard scanningRegs else { return }
        scanGeneration += 1
        scanningRegs = false
        session?.cancelPendingRead()
        let scanned = min(scanIndex, scanTotal)
        scanProgress = "已停止 · 已扫 \(scanned)/\(scanTotal) · 命中 \(hits.count) 个"
        scanSummary = "已手动停止扫描"
    }

    func resultText() -> String {
        var lines: [String] = ["九号只读寄存器扫描"]
        if let serial = state.serial { lines.append("SN: \(serial)") }
        lines.append(String(format: "板号 0x%02X · 范围 0x%02X–0x%02X · 命中 %d",
                            Int(scanBoard), scanStart, scanEnd, hits.count))
        for hit in hits {
            lines.append(String(format: "板 0x%02X  寄存器 0x%02X = 0x%04X (%d)",
                                Int(hit.board), Int(hit.reg), Int(hit.value), Int(hit.value)))
        }
        return lines.joined(separator: "\n")
    }
}