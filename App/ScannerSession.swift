import Foundation
import RideCurrentCore

/// 只读寄存器会话：完成 5B 握手 → 5C 配对/缓存密钥 → 5D 认证，
/// 之后仅发送 cmd 0x01 读请求，不提供任何写寄存器或写 Flash 的方法。
final class ScannerSession: RideTransportListener {
    private enum Step {
        case connect, hello, prepare, confirm, auth, ready
    }

    private struct PendingRead {
        let board: UInt8
        let reg: UInt8
        let length: UInt8
        let completion: (Result<UInt16, String>) -> Void
    }

    let name: String
    private let link: RideTransport
    private let timer: RideTimer
    private let update: (String) -> Void
    private let onReady: (String, [UInt8]) -> Void
    private let disconnected: (String) -> Void

    private let proto: RideProtocol
    private let manual: Bool
    private var secret: [UInt8]
    private var serial: [UInt8] = []
    private var snText = ""
    private var step: Step = .connect
    private var closed = false
    private var buffer: [UInt8] = []
    private var pending: PendingRead?

    var isReady: Bool { step == .ready && !closed }

    init(
        name: String,
        savedKey: [UInt8]?,
        link: RideTransport,
        timer: RideTimer,
        update: @escaping (String) -> Void,
        onReady: @escaping (String, [UInt8]) -> Void,
        disconnected: @escaping (String) -> Void
    ) {
        self.name = name
        self.link = link
        self.timer = timer
        self.update = update
        self.onReady = onReady
        self.disconnected = disconnected
        self.proto = RideProtocol(name: name)
        self.manual = savedKey != nil
        if let savedKey, savedKey.count >= 16 {
            self.secret = savedKey
        } else {
            self.secret = (0..<32).map { _ in UInt8.random(in: 0...255) }
        }
    }

    private func waitFor(_ next: Step, _ message: String, _ timeout: TimeInterval = 6.0) {
        step = next
        timer.clear()
        timer.schedule(timeout) { [weak self] in
            guard let self else { return }
            self.guarded { self.timeout() }
        }
        update(message)
    }

    private func timeout() {
        switch step {
        case .confirm:
            close("配对超时：车端未确认")
        case .auth:
            close("认证超时，请检查密钥或重新配对")
        case .hello, .prepare, .connect:
            close("通信超时，请重新连接")
        case .ready:
            break
        }
    }

    func connect() {
        guarded {
            waitFor(.connect, "正在连接车辆…", 15.0)
            link.connect(listener: self)
        }
    }

    func close(_ message: String = "已断开连接") {
        if closed { return }
        closed = true
        timer.clear()
        if let pending {
            self.pending = nil
            pending.completion(.failure(message))
        }
        secret = [UInt8](repeating: 0, count: secret.count)
        link.close()
        disconnected(message)
    }

    private func guarded(_ action: () throws -> Void) {
        if closed { return }
        do {
            try action()
        } catch let error as RideProtocol.ProtocolError {
            close(error.localizedDescription)
        } catch {
            close(error.localizedDescription)
        }
    }

    private func send(_ packet: [UInt8]) throws {
        link.send(packet)
    }

    public func failed(_ reason: String) {
        close(reason)
    }

    public func connected() {
        guarded {
            waitFor(.hello, "正在握手（5B）…")
            try send(proto.hello())
        }
    }

    public func sent() {}

    public func received(_ chunk: [UInt8]) {
        guarded {
            buffer.append(contentsOf: chunk)
            while !closed && buffer.count >= 3 {
                guard buffer[0] == 0x5A && buffer[1] == 0xA5 else {
                    throw RideProtocol.ProtocolError.malformedPacket
                }
                let total = 13 + Int(buffer[2])
                if buffer.count < total { break }
                let packet = Array(buffer.prefix(total))
                buffer.removeFirst(total)
                try receive(packet)
            }
        }
    }

    private func authFrame() -> [UInt8] {
        Hex.decode("5AA50E3E045D00") + serial
    }

    private func authenticate() {
        guarded {
            proto.session(secret)
            waitFor(.auth, "正在认证（5D）…")
            try send(proto.seal(authFrame()))
        }
    }

    private func prepare(_ index: Int) {
        guarded {
            if index == 3 {
                proto.session(proto.identity)
                waitFor(.confirm, "请在 60 秒内按车辆电源键 / 仪表确认配对", 60.0)
                try send(proto.seal(Hex.decode("5AA5203E045C00") + secret))
            } else {
                try send(proto.seal(authFrame()))
                timer.schedule(0.51) { [weak self] in
                    guard let self else { return }
                    self.guarded { self.prepare(index + 1) }
                }
            }
        }
    }

    private func receive(_ packet: [UInt8]) throws {
        if step == .hello {
            let identified = try proto.identify(packet)
            serial = identified
            let text = String(bytes: identified, encoding: .ascii) ?? ""
            snText = String(text.filter { $0.isASCII && $0.asciiValue.map { $0 >= 0x21 && $0 <= 0x7e } == true })
            update("已握手，车辆 SN \(snText.isEmpty ? "未知" : snText)")
            if serial.count < 14 {
                throw SessionError("车辆 SN 长度异常")
            }
            serial = Array(serial.prefix(14))
            if manual {
                authenticate()
            } else {
                proto.session(secret)
                waitFor(.prepare, "正在准备配对…")
                prepare(0)
            }
            return
        }
        if step == .connect || step == .prepare { return }

        // 5C 确认帧可能用名字会话或临时密钥会话加密，两种都尝试。
        var plain = proto.open(packet)
        if plain == nil && step == .confirm {
            proto.session(secret)
            plain = proto.open(packet)
            if plain == nil {
                proto.session(proto.identity)
                plain = proto.open(packet)
            }
        }
        guard let plain, plain.count > 5, plain[4] == 0x3E else { return }
        let command = plain[5]

        switch step {
        case .confirm:
            guard plain[3] == 0x04, command == 0x5C else { return }
            let status = plain.count > 6 ? plain[6] : 0
            if status == 0 {
                update("车端等待按键确认…")
                return
            }
            if status == 1 {
                authenticate()
            } else {
                close("车辆拒绝了配对请求")
            }

        case .auth:
            guard plain[3] == 0x04, command == 0x5D else { return }
            guard plain.count > 6, plain[6] == 1 else {
                close("认证失败，请检查密钥或重新配对")
                return
            }
            timer.clear()
            step = .ready
            update("已进入加密会话")
            onReady(snText, secret)

        case .ready:
            guard let request = pending,
                  let value = RegisterScan.parseReply(plain, board: request.board, reg: request.reg) else { return }
            pending = nil
            timer.clear()
            request.completion(.success(value))

        case .connect, .hello, .prepare:
            break
        }
    }

    /// 只读一个 8 位寄存器地址（协议 arg 仅 1 字节，范围 0x00–0xFF）。
    func readRegister(
        board: UInt8,
        reg: UInt8,
        length: UInt8 = 2,
        timeout: TimeInterval = 0.55,
        completion: @escaping (Result<UInt16, String>) -> Void
    ) {
        guard isReady else {
            completion(.failure("车辆尚未连接"))
            return
        }
        guard pending == nil else {
            completion(.failure("上一读取尚未结束"))
            return
        }
        pending = PendingRead(board: board, reg: reg, length: length, completion: completion)
        timer.clear()
        timer.schedule(timeout) { [weak self] in
            guard let self, let request = self.pending else { return }
            self.pending = nil
            request.completion(.failure("超时"))
        }
        guarded {
            try send(proto.seal(RegisterScan.readFrame(board: board, reg: reg, length: length)))
        }
    }
}

struct SessionError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
extension ScannerSession {
    func cancelPendingRead() {
        guard let pending else { return }
        timer.clear()
        self.pending = nil
        pending.completion(.failure("已取消"))
    }
}
