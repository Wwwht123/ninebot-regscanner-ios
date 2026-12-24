import SwiftUI
import UIKit

private let bg = Color(red: 0.055, green: 0.065, blue: 0.06)
private let card = Color(red: 0.095, green: 0.11, blue: 0.10)
private let line = Color.white.opacity(0.09)
private let ink = Color(red: 0.94, green: 0.96, blue: 0.94)
private let sub = Color(red: 0.58, green: 0.63, blue: 0.59)
private let accent = Color(red: 0.56, green: 0.87, blue: 0.55)
private let danger = Color(red: 0.95, green: 0.47, blue: 0.42)

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var copied = false

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    header
                    connectionCard
                    if model.state.active {
                        if model.state.ready {
                            scanCard
                            resultsCard
                        } else {
                            pairingHintCard
                        }
                    } else {
                        deviceCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("九号只读扫描")
                    .font(.system(size: 27, weight: .heavy))
                    .foregroundColor(ink)
                Spacer()
                Text("只读 · Encryption2")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent.opacity(0.45), lineWidth: 1))
            }
            Text("仅发送 0x01 读寄存器请求，不写参数、不刷 Flash")
                .font(.system(size: 12))
                .foregroundColor(sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(model.state.ready ? accent : (model.state.active ? Color.orange : Color.gray))
                    .frame(width: 8, height: 8)
                Text(statusTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(ink)
                    .lineLimit(1)
                Spacer()
                if model.state.active {
                    Button("断开") { model.disconnect() }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(danger)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            Text(model.state.message)
                .font(.system(size: 12))
                .foregroundColor(sub)
                .fixedSize(horizontal: false, vertical: true)
            if let serial = model.state.serial, model.state.ready {
                HStack {
                    Text("SN \(serial)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(ink.opacity(0.9))
                    Spacer()
                    if model.hasCachedKey {
                        Text("密钥已缓存")
                            .font(.system(size: 11))
                            .foregroundColor(accent)
                    }
                }
            }
            if model.hasCachedKey && !model.state.ready && !model.state.active {
                Button("清除本机缓存密钥（下次重新配对）") {
                    model.forgetCurrentKey()
                }
                .font(.system(size: 11))
                .foregroundColor(sub)
            }
        }
        .padding(14)
        .background(card)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var statusTitle: String {
        if model.state.ready {
            return model.state.serial.map { "已连接 · \($0)" } ?? "已连接"
        }
        if model.state.active { return "连接中…" }
        return "未连接"
    }

    private var pairingHintCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("配对提示")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(ink)
            Text("1. 保持手机贴近车辆仪表\n2. 若车端已信任新密钥，请按提示按电源键 / 仪表确认\n3. 认证成功后自动缓存密钥，下次连接无需再按\n4. 若提示认证失败，断开后在首页清除本机缓存密钥再重连")
                .font(.system(size: 12))
                .foregroundColor(sub)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("选择车辆")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(ink)
                Spacer()
                if model.scanning {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: accent))
                        .scaleEffect(0.8)
                }
            }
            Text(model.scanMessage)
                .font(.system(size: 12))
                .foregroundColor(model.scanError == nil ? sub : danger)
            if model.scanning {
                Button("停止搜索") { model.stopScan() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(Color.white.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            } else {
                Button("扫描附近车辆") { model.startDiscovery() }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color.black.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(accent)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            }
            ForEach(model.candidates) { candidate in
                Button {
                    model.connect(candidate)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(candidate.name)
                                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                                .foregroundColor(ink)
                            Text("\(candidate.id.uuidString.prefix(8))…")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(sub)
                        }
                        Spacer()
                        Text("连接")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(accent)
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.045))
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(card)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var scanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("只读扫描范围")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(ink)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    presetButton("板01 A0–B0", "01", "A0", "B0")
                    presetButton("板01 00–FF", "01", "00", "FF")
                    presetButton("板20 00–FF", "20", "00", "FF")
                    presetButton("板10 00–3F", "10", "00", "3F")
                }
            }

            HStack(spacing: 8) {
                hexField("板号", text: $model.boardText)
                hexField("起始", text: $model.startText)
                hexField("结束", text: $model.endText)
            }

            if model.scanningRegs {
                Button("停止扫描") { model.stopRegisterScan() }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(danger.opacity(0.82))
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            } else {
                Button("开始扫描") { model.startScan() }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color.black.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(accent)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            }

            Text(model.scanProgress)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(sub)
                .fixedSize(horizontal: false, vertical: true)
            Text("协议寄存器地址只有 1 字节（00–FF），每次只读 2 字节，单次超时 0.55 秒。只发读请求，不会修改车辆。")
                .font(.system(size: 11))
                .foregroundColor(sub.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(card)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func presetButton(_ title: String, _ board: String, _ start: String, _ end: String) -> some View {
        Button(title) {
            model.applyPreset(board: board, start: start, end: end)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(ink.opacity(0.9))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private func hexField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(sub)
            TextField("00", text: text)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .foregroundColor(ink)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .padding(.horizontal, 10)
                .frame(height: 42)
                .background(Color.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private var resultsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("扫描结果")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(ink)
                Spacer()
                Text("\(model.hits.count) 个命中")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(model.hits.isEmpty ? sub : accent)
            }
            if !model.scanSummary.isEmpty {
                Text(model.scanSummary)
                    .font(.system(size: 12))
                    .foregroundColor(sub)
            }
            if model.hits.isEmpty {
                Text("暂无命中。超时无应答表示该地址没有返回数据，不代表车辆故障。")
                    .font(.system(size: 12))
                    .foregroundColor(sub)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(model.hits) { hit in
                            Text(String(format: "板 0x%02X  寄存器 0x%02X = 0x%04X (%d)",
                                        Int(hit.board), Int(hit.reg), Int(hit.value), Int(hit.value)))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(ink.opacity(0.92))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 280)
                .background(Color.black.opacity(0.22))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Button(copied ? "已复制" : "复制结果") {
                UIPasteboard.general.string = model.resultText()
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(accent)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(Color.white.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(accent.opacity(0.35), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
        .background(card)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}