import SwiftUI

/// Ultra-lightweight Rust CMD Terminal screen inside QLTK (Portrait & Landscape ready).
struct CmdScreen: View {
    @ObservedObject var bridge: CoreBridge
    @Binding var isSleepOLED: Bool
    var onToast: (String) -> Void

    @State private var inputText = ""

    private let quickCmds: [(label: String, cmd: String)] = [
        ("st", "st"),
        ("start all", "start all"),
        ("rl all", "relogin all"),
        ("ts on", "ts all on"),
        ("ta on", "ta all on"),
        ("gb on", "gb all on"),
        ("pt on", "pt all on"),
        ("stop all", "stop all"),
        ("sv", "sv"),
        ("log", "log"),
        ("0fps", "0fps"),
        ("help", "help"),
        ("clear", "clear")
    ]

    var body: some View {
        VStack(spacing: 6) {
            // Compact Quick-Tap CMD Pills Row
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(quickCmds, id: \.cmd) { item in
                        Button(action: { runCommand(item.cmd) }) {
                            Text(item.label)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundColor(item.cmd == "relogin all" ? NsoPalette.yellowInput : (item.cmd == "0fps" ? NsoPalette.onlineGreen : .white))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(NsoPalette.dwBtnFill)
                                .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.top, 6)
            }

            // Scrolling Monospaced Rust CMD Output
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(bridge.cmdLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 10.5, weight: line.hasPrefix("$ ") ? .bold : .regular, design: .monospaced))
                                .foregroundColor(colorForLine(line))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(idx)
                        }
                    }
                    .padding(8)
                }
                .background(Color(red: 0.04, green: 0.06, blue: 0.09))
                .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
                .padding(.horizontal, 6)
                .onChange(of: bridge.cmdLines.count) { count in
                    if count > 0 {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(count - 1, anchor: .bottom)
                        }
                    }
                }
            }

            // Command Input Bar
            HStack(spacing: 6) {
                Text("$")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(NsoPalette.onlineGreen)
                    .padding(.leading, 4)

                TextField("Nhập lệnh (st, rl all, zone 1 5, hp all 70, add...)...", text: $inputText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(NsoPalette.yellowInput)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(NsoPalette.inputWell)
                    .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
                    .onSubmit {
                        let cmd = inputText
                        inputText = ""
                        runCommand(cmd)
                    }

                NsoCloudButton(title: "Chạy", selected: true, fontSize: 11, height: 28) {
                    let cmd = inputText
                    inputText = ""
                    runCommand(cmd)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
    }

    private func runCommand(_ raw: String) {
        let ui = bridge.execCmd(raw)
        if ui == "hide" {
            isSleepOLED = true
            bridge.setOledLowPower(true)
            onToast("Đã ẩn UI về 0 FPS GPU")
        }
    }

    private func colorForLine(_ line: String) -> Color {
        if line.hasPrefix("$ ") { return NsoPalette.yellowInput }
        if line.hasPrefix("===") { return Color.cyan }
        if line.contains("IN_GAME") || line.contains("Đã khởi chạy") || line.contains("ReLogin") {
            return NsoPalette.onlineGreen
        }
        if line.contains("Lỗi") || line.contains("Không tìm thấy") || line.contains("ERROR") {
            return Color(red: 1.0, green: 0.45, blue: 0.40)
        }
        return Color(red: 0.85, green: 0.92, blue: 0.88)
    }
}
