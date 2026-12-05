import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var bridge = CoreBridge()
    @StateObject private var bgKeeper = BackgroundKeeper()

    @State private var selectedTab = 0
    @State private var isGameFullscreen = false
    @State private var isSleepOLED = false
    @State private var showAddLoginSheet = false
    @State private var showLogsSheet = false
    @State private var toastMsg: String?

    // Add / Login Real Account Form State
    @State private var loginUser = ""
    @State private var loginPass = ""
    @State private var loginChar = ""
    @State private var loginServerIdx = 0
    @State private var customHost = ""
    @State private var customPort = "14444"
    @State private var loginVersionIdx = 2 // 0=188, 1=217, 2=251
    @State private var loginConnectNow = true
    @State private var editingAccountId: UInt32? = nil
    @State private var bulkImportText = ""

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let hasGameOpen = bridge.snapshot?.viewed_id != nil
            let floatHeight = max(210, min(geo.size.height * 0.39, 310))

            ZStack {
                if hasGameOpen && isGameFullscreen {
                    // Fullscreen Responsive Game Window (fills entire screen!)
                    VStack(spacing: 0) {
                        GameWindowView(
                            bridge: bridge,
                            isFullscreen: $isGameFullscreen,
                            availableHeight: max(220, geo.size.height - 54)
                        )
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .background(Color.black)
                } else if isLandscape && hasGameOpen {
                    // Landscape Split Mode: Game Window Left | 2-Tab QLTK Right
                    HStack(spacing: 0) {
                        GameWindowView(
                            bridge: bridge,
                            isFullscreen: $isGameFullscreen,
                            availableHeight: max(200, geo.size.height - 44)
                        )
                        .frame(width: geo.size.width * 0.56)

                        Divider()

                        mainQltkColumn(width: geo.size.width * 0.44, showFloatingGame: false, floatHeight: floatHeight)
                            .frame(width: geo.size.width * 0.44)
                    }
                } else {
                    // Portrait Responsive Mode (auto-fits iPhone SE -> Pro Max!)
                    mainQltkColumn(width: geo.size.width, showFloatingGame: hasGameOpen, floatHeight: floatHeight)
                        .frame(width: geo.size.width, height: geo.size.height)
                }

                // OLED Black Screen Sleep Mode
                if isSleepOLED {
                    Color.black
                        .ignoresSafeArea()
                        .overlay(
                            VStack(spacing: 12) {
                                Circle().fill(Color.green).frame(width: 14, height: 14)
                                Text("Chế độ màn hình tối · Chạy Auto ẩn")
                                    .font(.headline)
                                    .foregroundColor(.white)
                                if let s = bridge.snapshot {
                                    Text("\(s.auto_count)/\(s.accounts.count) TK Auto ẩn · GPU 0 FPS · Yên: \(s.total_yen)")
                                        .font(.caption.monospaced())
                                        .foregroundColor(.gray)
                                }
                                Text(bgKeeper.isActive ? "Audio giữ nền: ĐANG BẬT (Khóa màn hình vẫn chạy)" : "Mẹo: Bật Chạy nền ở thanh trên để khóa màn hình")
                                    .font(.caption2)
                                    .foregroundColor(.green)
                                Text("Chạm bất kỳ đâu để mở sáng")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.top, 14)
                            }
                            .padding()
                        )
                        .onTapGesture { isSleepOLED = false }
                }

                // Toast Banner
                if let msg = toastMsg {
                    VStack {
                        Text(msg)
                            .font(.caption.bold())
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                            .padding(.top, 52)
                            .padding(.horizontal, 16)
                        Spacer()
                    }
                }
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            bgKeeper.setEnabled(true)
        }
        .sheet(isPresented: $showAddLoginSheet) {
            addOrConnectAccountSheet
        }
        .sheet(isPresented: $showLogsSheet) {
            logsSheet
        }
    }

    // MARK: - Responsive Main QLTK Column
    private func mainQltkColumn(width: CGFloat, showFloatingGame: Bool, floatHeight: CGFloat) -> some View {
        let isCompact = width < 385
        return VStack(spacing: 0) {
            // Compact Adaptive Top Header
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("NSOVTIDOL QLTK")
                        .font(isCompact ? .subheadline.bold() : .headline)
                        .lineLimit(1)
                    if let s = bridge.snapshot {
                        Text("Tích \(s.selected_count)/\(s.accounts.count) · Auto \(s.auto_count) · \(s.viewed_id != nil ? "Xem #\(s.viewed_id!)" : "0 FPS")")
                            .font(.system(size: isCompact ? 10 : 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 4)

                Button {
                    bgKeeper.setEnabled(!bgKeeper.isActive)
                    flashToast(bgKeeper.isActive ? "Đã BẬT Audio giữ chạy nền khi tắt màn hình!" : "Đã TẮT giữ chạy nền")
                } label: {
                    Image(systemName: bgKeeper.isActive ? "waveform.circle.fill" : "waveform.circle")
                        .font(.body)
                        .foregroundColor(bgKeeper.isActive ? Color.green : Color.gray)
                }
                .buttonStyle(.bordered)

                Button {
                    showLogsSheet = true
                } label: {
                    Image(systemName: "terminal")
                        .font(.caption)
                }
                .buttonStyle(.bordered)

                Button {
                    editingAccountId = nil
                    showAddLoginSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)

                Button {
                    bridge.setViewed(0)
                    isSleepOLED = true
                } label: {
                    Image(systemName: "moon.zzz.fill")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(UIColor.secondarySystemBackground))

            // Floating Game Window (automatically sized to phone screen height!)
            if showFloatingGame {
                GameWindowView(bridge: bridge, isFullscreen: $isGameFullscreen, availableHeight: floatHeight)
            }

            // 2-TAB MAIN VIEW
            TabView(selection: $selectedTab) {
                accountsTab(isCompact: isCompact)
                    .tabItem {
                        Label("Tài khoản", systemImage: "person.3.fill")
                    }
                    .tag(0)

                autoFeaturesTab
                    .tabItem {
                        Label("Chức năng Auto", systemImage: "gearshape.2.fill")
                    }
                    .tag(1)
            }
        }
    }

    // MARK: - TAB 1: TÀI KHOẢN (Responsive 2-Tier Cards, Zero Overflow!)
    private func accountsTab(isCompact: Bool) -> some View {
        let snap = bridge.snapshot
        let accounts = snap?.accounts ?? []
        let selCount = snap?.selected_count ?? 0
        let allSelected = !accounts.isEmpty && selCount == accounts.count

        return VStack(spacing: 8) {
            // Selection + Sync Auto Control Card
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Button {
                        bridge.selectAll(!allSelected)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: allSelected ? "checkmark.square.fill" : "square")
                            Text("Tích hết (\(selCount)/\(accounts.count))")
                                .font(.caption.bold())
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button("1-5") { bridge.selectRange(1, 5) }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                    Button("6-10") { bridge.selectRange(6, 10) }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                }

                HStack(spacing: 8) {
                    Button {
                        let n = bridge.syncAutoSelected(turnOn: true)
                        flashToast("Đã BẬT Auto đồng bộ \(n) TK!")
                    } label: {
                        Text("▶ Bật Auto đồng bộ (\(selCount))")
                            .font(.caption.bold())
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        let n = bridge.syncAutoSelected(turnOn: false)
                        flashToast("Đã TẮT Auto \(n) TK!")
                    } label: {
                        Text("■ Tắt Auto (\(selCount))")
                            .font(.caption.bold())
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(10)
            .background(Color(UIColor.secondarySystemBackground))
            .cornerRadius(12)
            .padding(.horizontal, 10)
            .padding(.top, 6)

            // Responsive Scrollable 2-Tier Account Cards
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(accounts) { acc in
                        accountCard(acc: acc, isViewing: snap?.viewed_id == acc.id, isCompact: isCompact)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
    }

    private func accountCard(acc: AccountModel, isViewing: Bool, isCompact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            // Tier 1: Checkbox + User + Server Badge + Yen
            HStack(spacing: 8) {
                Button {
                    bridge.toggleSelect(id: acc.id, checked: !acc.selected)
                } label: {
                    Image(systemName: acc.selected ? "checkmark.square.fill" : "square")
                        .foregroundColor(acc.selected ? Color.blue : Color.gray)
                        .font(.title3)
                }
                .buttonStyle(.plain)

                Circle()
                    .fill(acc.state == "OFFLINE" ? Color.gray : (acc.auto ? Color.green : Color.orange))
                    .frame(width: 8, height: 8)

                Text("#\(acc.id) \(acc.user)")
                    .font(isCompact ? .caption.bold() : .subheadline.bold())
                    .lineLimit(1)

                Text(acc.state == "ONLINE_TCP" ? "TCP·v\(acc.ver)" : "v\(acc.ver)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(acc.state == "ONLINE_TCP" ? Color.green.opacity(0.2) : Color.secondary.opacity(0.15))
                    .foregroundColor(acc.state == "ONLINE_TCP" ? Color.green : Color.secondary)
                    .cornerRadius(4)

                Spacer(minLength: 4)

                Text("\(acc.yen)y")
                    .font(.caption.monospaced().bold())
                    .foregroundColor(.orange)
                    .lineLimit(1)
            }

            // Tier 2: Full-width Map / Zone / HP-MP / Server Note
            Text("\(acc.map_name) K\(acc.zone) · HP \(acc.hp)%(<\(acc.hp_min)%) · MP \(acc.mp)%(<\(acc.mp_min)%) · \(acc.note)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            // Tier 3: Clean Equal-Width Action Buttons (never squeezed!)
            HStack(spacing: 6) {
                Button {
                    editingAccountId = acc.id
                    loginUser = acc.user
                    loginChar = acc.char
                    showAddLoginSheet = true
                } label: {
                    Text(acc.state == "ONLINE_TCP" ? "Đổi SV" : "Đăng nhập")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    bridge.toggleAutoSingle(id: acc.id)
                } label: {
                    Text(acc.auto ? "Auto: BẬT" : "Auto: TẮT")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(acc.auto ? Color.green : Color.gray)

                Button {
                    bridge.setViewed(isViewing ? 0 : acc.id)
                } label: {
                    Text(isViewing ? "Ẩn Game" : "Mở Game")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(isViewing ? Color.blue : Color.indigo)
            }
        }
        .padding(10)
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isViewing ? Color.blue : Color.gray.opacity(0.25), lineWidth: isViewing ? 1.5 : 1)
        )
        .opacity(acc.selected ? 1.0 : 0.7)
    }

    // MARK: - TAB 2: CHỨC NĂNG AUTO (Đồng bộ 1 chạm cho tất cả TK đã tích)
    private var autoFeaturesTab: some View {
        let selCount = bridge.snapshot?.selected_count ?? 0
        return Form {
            Section {
                HStack {
                    Text("Đang tích chọn: \(selCount) TK")
                        .font(.subheadline.bold())
                    Spacer()
                    Button("Chọn lại TK") { selectedTab = 0 }
                }
                Button {
                    let n = bridge.syncAutoSelected(turnOn: true)
                    flashToast("Đã áp & BẬT Auto đồng bộ \(n) TK!")
                } label: {
                    Text("▶ Lưu & Bật Auto đồng bộ (\(selCount) TK)")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    let n = bridge.syncAutoSelected(turnOn: false)
                    flashToast("Đã TẮT Auto \(n) TK!")
                } label: {
                    Text("■ Tắt Auto các TK đã tích")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } header: {
                Text("Áp dụng đồng bộ (Không cần mở Client)")
            }

            Section("1. Sinh tồn (HP/MP) & Bãi Train") {
                Stepper("Bơm HP khi < \(bridge.autoForm.hpMin)%", value: $bridge.autoForm.hpMin, in: 10...95, step: 5)
                Stepper("Bơm MP khi < \(bridge.autoForm.mpMin)%", value: $bridge.autoForm.mpMin, in: 10...95, step: 5)
                Picker("Map Train", selection: $bridge.autoForm.mapId) {
                    Text("Làng Kojin (Map 10)").tag(10)
                    Text("Làng Tone (Map 22)").tag(22)
                    Text("Làng Haruna (Map 27)").tag(27)
                    Text("Trường Hirosaki (Map 1)").tag(1)
                    Text("Rừng Đào (Map 38)").tag(38)
                    Text("Thác Sương (Map 72)").tag(72)
                }
                Stepper("Khu: \(bridge.autoForm.zoneId)", value: $bridge.autoForm.zoneId, in: 0...29)
                Toggle("Tự tàn sát (ZTrainSetup)", isOn: $bridge.autoForm.atk)
                Toggle("Tự bơm HP/MP & Thức ăn (ZHpMpSync)", isOn: $bridge.autoForm.pot)
                Toggle("Goback quay lại bãi khi chết", isOn: $bridge.autoForm.goback)
            }

            Section("2. Lọc nhặt đồ & Nhóm PT / Quạt Buff") {
                Toggle("Lọc nhặt vật phẩm", isOn: $bridge.autoForm.loot)
                Toggle("Cất rương / Bán rác đầy túi", isOn: $bridge.autoForm.sell)
                Toggle("Tự tạo / vào nhóm PT (ZPartySetup)", isOn: $bridge.autoForm.pt)
                Toggle("Quạt tự chia lượt Buff", isOn: $bridge.autoForm.buff)
            }

            Section("3. Tính năng nâng cao (NSOVTIDOL)") {
                Toggle("Canh & Báo Tinh Anh / Thủ Lĩnh", isOn: $bridge.autoForm.elite)
                Toggle("Tự đi Hang động (ZCaveSetup)", isOn: $bridge.autoForm.cave)
                Toggle("PK âm giữ Level (ZReferenceTrainPk)", isOn: $bridge.autoForm.pk)
                Toggle("Tự gọi Phân thân (ZCloneSetup)", isOn: $bridge.autoForm.clone)
                Toggle("Luyện đá / Đập đồ (ZEquipmentUpgrade)", isOn: $bridge.autoForm.upgrade)
                Toggle("Auto Reconnect khi mất mạng", isOn: $bridge.autoForm.reconn)
            }
        }
    }

    // MARK: - Real NSO Server Login / Add Account Sheet
    private var addOrConnectAccountSheet: some View {
        let preset = NsoServerPreset.all.first(where: { $0.id == loginServerIdx }) ?? NsoServerPreset.all[0]
        return NavigationView {
            Form {
                Section("Máy chủ NSO (từ VTServerBootstrap)") {
                    Picker("Chọn Server", selection: $loginServerIdx) {
                        ForEach(NsoServerPreset.all) { sv in
                            Text(sv.host.isEmpty ? sv.name : "\(sv.name) (\(sv.host):\(sv.port))").tag(sv.id)
                        }
                    }
                    if preset.id == 99 {
                        TextField("IP / Domain server", text: $customHost)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("Port (mặc định 14444)", text: $customPort)
                            .keyboardType(.numberPad)
                    }
                    Picker("Phiên bản giao thức", selection: $loginVersionIdx) {
                        Text("188 · 1.8.8").tag(0)
                        Text("217 · 2.1.7").tag(1)
                        Text("251 · 2.5.1").tag(2)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Thông tin tài khoản thật") {
                    TextField("Tài khoản (Username)", text: $loginUser)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    SecureField("Mật khẩu (Password)", text: $loginPass)
                    TextField("Tên nhân vật (tự chọn nếu nhập)", text: $loginChar)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Toggle("Kết nối TCP thật tới Server ngay", isOn: $loginConnectNow)
                }

                Section {
                    Button {
                        let host = preset.id == 99 ? customHost.trimmingCharacters(in: .whitespaces) : preset.host
                        let port = preset.id == 99 ? (UInt16(customPort) ?? 14444) : preset.port
                        if let eid = editingAccountId {
                            bridge.connectExistingTcp(
                                accountId: eid,
                                host: host,
                                port: port,
                                serverType: preset.serverType,
                                user: loginUser,
                                pass: loginPass,
                                charName: loginChar,
                                versionIdx: UInt8(loginVersionIdx)
                            )
                            bridge.setViewed(eid)
                            flashToast("Đang kết nối TCP #\(eid) tới \(preset.name)...")
                        } else {
                            let newId = bridge.addAndConnectTcp(
                                user: loginUser.isEmpty ? "tk_moi" : loginUser,
                                pass: loginPass,
                                charName: loginChar,
                                serverName: preset.name,
                                host: host,
                                port: port,
                                serverType: preset.serverType,
                                versionIdx: UInt8(loginVersionIdx),
                                connectNow: loginConnectNow
                            )
                            bridge.setViewed(newId)
                            flashToast("Đã thêm #\(newId) & kết nối \(preset.name)!")
                        }
                        showAddLoginSheet = false
                    } label: {
                        Text(editingAccountId != nil ? "Kết nối TCP thật ngay" : "Thêm & Đăng nhập Server")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    if let eid = editingAccountId {
                        Button(role: .destructive) {
                            bridge.disconnect(id: eid)
                            flashToast("Đã ngắt kết nối TK #\(eid)")
                            showAddLoginSheet = false
                        } label: {
                            Text("Ngắt kết nối TCP")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }

                if editingAccountId == nil {
                    Section("Nhập nhanh nhiều TK (user|pass|ip:port|251|char)") {
                        TextEditor(text: $bulkImportText)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(minHeight: 72)
                        Button {
                            let added = bridge.bulkImport(bulkImportText)
                            bulkImportText = ""
                            flashToast("Đã nhập nhanh \(added) tài khoản!")
                            showAddLoginSheet = false
                        } label: {
                            Text("Nhập danh sách tài khoản")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(bulkImportText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(editingAccountId != nil ? "Đăng nhập TK #\(editingAccountId!)" : "Thêm & Đăng nhập TK")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showAddLoginSheet = false }
                }
            }
        }
    }

    // MARK: - Live Core / TCP Packet Log Sheet
    private var logsSheet: some View {
        NavigationView {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(bridge.snapshot?.logs ?? [], id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .navigationTitle("Log Socket & Core")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showLogsSheet = false }
                }
            }
        }
    }

    private func flashToast(_ message: String) {
        toastMsg = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if toastMsg == message { toastMsg = nil }
        }
    }
}
