import SwiftUI

// MARK: - Tab 3: Proxy Manager Screen (SOCKS5 / HTTP CONNECT + Live Ping Test)

struct ProxyScreen: View {
    @ObservedObject var bridge: CoreBridge
    var onToast: (String) -> Void

    @State private var showAddProxy = false
    @State private var testingId: UInt32? = nil

    @State private var pName = ""
    @State private var pKind = 1 // 1=SOCKS5, 2=HTTP
    @State private var pHost = ""
    @State private var pPort = "1080"
    @State private var pUser = ""
    @State private var pPass = ""

    var body: some View {
        let proxies = bridge.hostState?.proxies ?? []

        NavigationView {
            List {
                if proxies.isEmpty {
                    VStack(alignment: .center, spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 38))
                            .foregroundColor(.teal)
                        Text("Chưa có Proxy nào")
                            .font(.headline)
                        Text("Thêm Proxy SOCKS5 hoặc HTTP CONNECT để tách IP riêng cho từng nick khi treo nhiều tài khoản.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                } else {
                    ForEach(proxies) { p in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(p.name.isEmpty ? "\(p.host):\(p.port)" : p.name)
                                    .font(.subheadline.bold())
                                Text(p.kind_str)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.18))
                                    .foregroundColor(.teal)
                                    .cornerRadius(4)
                                Spacer()
                                Text(p.status)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(p.ping >= 0 ? Color.green : Color.secondary)
                            }
                            Text("\(p.host):\(p.port)\(p.user.isEmpty ? "" : " · user: \(p.user)")")
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)

                            HStack(spacing: 8) {
                                Button {
                                    testingId = p.id
                                    bridge.testProxyAsync(p.id) { res in
                                        testingId = nil
                                        onToast("Proxy \(p.host): \(res)")
                                    }
                                } label: {
                                    Text(testingId == p.id ? "Đang test..." : "Test kết nối")
                                        .font(.caption2.bold())
                                }
                                .buttonStyle(.bordered)
                                .disabled(testingId == p.id)

                                Spacer()

                                Button(role: .destructive) {
                                    bridge.deleteProxy(p.id)
                                    onToast("Đã xóa Proxy \(p.host)")
                                } label: {
                                    Text("Xóa").font(.caption2.bold())
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Proxy (SOCKS5 / HTTP)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAddProxy = true
                    } label: {
                        Label("Thêm", systemImage: "plus.circle.fill")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showAddProxy) {
            NavigationView {
                Form {
                    Section("Thông tin Proxy") {
                        TextField("Tên gợi nhớ (VD: VNPT 01)", text: $pName)
                        Picker("Giao thức", selection: $pKind) {
                            Text("SOCKS5").tag(1)
                            Text("HTTP CONNECT").tag(2)
                        }
                        .pickerStyle(.segmented)
                        TextField("IP / Domain Proxy", text: $pHost)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("Port (VD: 1080 / 8080)", text: $pPort)
                            .keyboardType(.numberPad)
                        TextField("Username (nếu có)", text: $pUser)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        SecureField("Password (nếu có)", text: $pPass)
                    }
                    Section {
                        Button("Lưu Proxy") {
                            let h = pHost.trimmingCharacters(in: .whitespaces)
                            guard !h.isEmpty else { return }
                            let port = UInt16(pPort) ?? 1080
                            bridge.addProxy(
                                name: pName.isEmpty ? "\(h):\(port)" : pName,
                                kind: UInt8(pKind), host: h, port: port, user: pUser, pass: pPass
                            )
                            pName = ""; pHost = ""; pUser = ""; pPass = ""
                            onToast("Đã thêm Proxy \(h):\(port)")
                            showAddProxy = false
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderedProminent)
                        .disabled(pHost.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .navigationTitle("Thêm Proxy")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { showAddProxy = false }
                    }
                }
            }
        }
    }
}

// MARK: - Tab 4: Settings, Servers Manager & Live System Logs

struct SettingsScreen: View {
    @ObservedObject var bridge: CoreBridge
    @ObservedObject var bgKeeper: BackgroundKeeper
    @Binding var isSleepOLED: Bool
    var onToast: (String) -> Void

    @State private var showAddServer = false
    @State private var sName = ""
    @State private var sHost = ""
    @State private var sPort = "14444"
    @State private var sType = "0"

    var body: some View {
        let state = bridge.hostState
        let servers = state?.servers ?? []
        let logs = state?.logs ?? []

        NavigationView {
            Form {
                Section("Chạy nền & Tiết kiệm pin (iOS)") {
                    Toggle("Giữ kết nối khi tắt màn hình (Audio im lặng)", isOn: Binding(
                        get: { bgKeeper.isActive },
                        set: { on in
                            bgKeeper.setEnabled(on)
                            onToast(on ? "Đã BẬT chạy nền khi tắt màn hình" : "Đã TẮT chạy nền")
                        }
                    ))

                    Button {
                        isSleepOLED = true
                    } label: {
                        Label("Bật chế độ màn hình tối OLED (0 FPS)", systemImage: "moon.zzz.fill")
                    }
                }

                Section {
                    ForEach(servers) { sv in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sv.name).font(.subheadline.bold())
                                Text("\(sv.host):\(sv.port) · type=\(sv.server_type)")
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if !sv.builtin {
                                Button(role: .destructive) {
                                    bridge.deleteServer(sv.id)
                                    onToast("Đã xóa server \(sv.name)")
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            } else {
                                Text("Gốc")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Button {
                        showAddServer = true
                    } label: {
                        Label("Thêm Server NSO riêng (IP:Port)", systemImage: "plus.circle")
                    }
                } header: {
                    Text("Danh sách Máy chủ NSO (từ VTServerBootstrap)")
                }

                Section("Nhật ký Socket & Host (\(logs.count))") {
                    if logs.isEmpty {
                        Text("Chưa có log.").foregroundColor(.secondary)
                    } else {
                        ForEach(Array(logs.reversed().prefix(25).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.primary)
                        }
                    }
                }

                Section("Thông tin ứng dụng") {
                    HStack {
                        Text("Phiên bản")
                        Spacer()
                        Text("NSOVTIDOL QLTK v1.3.0 (Blocking TCP + Real Mob/Part Data + Exact HUD)").foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Bản đồ đã đóng gói")
                        Spacer()
                        Text("\(state?.map_count ?? 161) map thật từ NSOVTIDOL.jar").foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Cài đặt & Server")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showAddServer) {
            NavigationView {
                Form {
                    Section("Máy chủ mới") {
                        TextField("Tên Server (VD: Server Lậu 1)", text: $sName)
                        TextField("IP / Domain", text: $sHost)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("Port (mặc định 14444)", text: $sPort)
                            .keyboardType(.numberPad)
                        TextField("Server Type (mặc định 0)", text: $sType)
                            .keyboardType(.numberPad)
                    }
                    Section {
                        Button("Lưu máy chủ") {
                            let h = sHost.trimmingCharacters(in: .whitespaces)
                            guard !h.isEmpty else { return }
                            let port = UInt16(sPort) ?? 14444
                            let st = UInt8(sType) ?? 0
                            bridge.addServer(name: sName.isEmpty ? h : sName, host: h, port: port, serverType: st)
                            sName = ""; sHost = ""; sPort = "14444"; sType = "0"
                            onToast("Đã thêm máy chủ \(h):\(port)")
                            showAddServer = false
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderedProminent)
                        .disabled(sHost.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .navigationTitle("Thêm máy chủ")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { showAddServer = false }
                    }
                }
            }
        }
    }
}
