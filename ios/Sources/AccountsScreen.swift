import SwiftUI
import UIKit

struct AccountsScreen: View {
    @ObservedObject var bridge: CoreBridge
    var onToast: (String) -> Void

    @State private var filterMode: Int = 0 // 0=All, 1=Online, 2=Offline
    @State private var showAddSheet = false
    @State private var editingAccount: AccountItemModel? = nil
    @State private var detailAccount: AccountItemModel? = nil
    @State private var showGroupPrompt = false
    @State private var groupNameDraft = "Nhóm 1"

    var body: some View {
        let state = bridge.hostState
        let allAccs = state?.accounts ?? []
        let filtered = allAccs.filter { a in
            if filterMode == 1 { return a.isRunning }
            if filterMode == 2 { return !a.isRunning }
            return true
        }
        let selCount = state?.selected_count ?? 0
        let allSelected = !allAccs.isEmpty && selCount == allAccs.count

        NavigationView {
            GeometryReader { geo in
                let isWide = geo.size.width >= 600
                let columns = isWide
                    ? [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                    : [GridItem(.flexible())]

                VStack(spacing: 0) {
                    // Compact Filter & Status Header
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Picker("Lọc", selection: $filterMode) {
                                Text("Tất cả (\(allAccs.count))").tag(0)
                                Text("Online (\(state?.online_count ?? 0))").tag(1)
                                Text("Offline (\(allAccs.count - (state?.online_count ?? 0)))").tag(2)
                            }
                            .pickerStyle(.segmented)
                        }

                        if !allAccs.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    Button {
                                        bridge.selectAll(!allSelected)
                                    } label: {
                                        Label(allSelected ? "Bỏ tích" : "Tích hết (\(selCount))", systemImage: allSelected ? "checkmark.square.fill" : "square")
                                            .font(.caption2.bold())
                                    }
                                    .buttonStyle(.bordered)

                                    if selCount > 0 {
                                        Button("▶ Chạy (\(selCount))") {
                                            let n = bridge.startSelected()
                                            onToast("Đang kết nối \(n) nick...")
                                        }
                                        .font(.caption2.bold())
                                        .buttonStyle(.borderedProminent)
                                        .tint(Color.green)

                                        Button("■ Dừng") {
                                            let n = bridge.stopSelected()
                                            onToast("Đã dừng \(n) nick")
                                        }
                                        .font(.caption2.bold())
                                        .buttonStyle(.bordered)
                                        .tint(Color.orange)

                                        Button("Auto Bật") {
                                            let n = bridge.setAutoSelected(true)
                                            onToast("Đã bật Auto \(n) nick")
                                        }
                                        .font(.caption2.bold())
                                        .buttonStyle(.bordered)

                                        Button("Auto Tắt") {
                                            let n = bridge.setAutoSelected(false)
                                            onToast("Đã tắt Auto \(n) nick")
                                        }
                                        .font(.caption2.bold())
                                        .buttonStyle(.bordered)

                                        Button("Nhóm") {
                                            showGroupPrompt = true
                                        }
                                        .font(.caption2.bold())
                                        .buttonStyle(.bordered)

                                        Button("Xóa") {
                                            let n = bridge.deleteSelected()
                                            onToast("Đã xóa \(n) nick")
                                        }
                                        .font(.caption2.bold())
                                        .buttonStyle(.bordered)
                                        .tint(Color.red)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(UIColor.secondarySystemBackground))

                    // Account Cards Grid OR Empty State (Zero Fake Demo Accounts!)
                    if allAccs.isEmpty {
                        emptyOnboardingView
                    } else if filtered.isEmpty {
                        VStack(spacing: 8) {
                            Spacer()
                            Text("Không có tài khoản nào trong bộ lọc này.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(filtered) { acc in
                                    nickCard(acc: acc)
                                }
                            }
                            .padding(10)
                        }
                    }
                }
            }
            .navigationTitle("NSOVTIDOL QLTK")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        editingAccount = nil
                        showAddSheet = true
                    } label: {
                        Label("Thêm", systemImage: "plus.circle.fill")
                            .font(.subheadline.bold())
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showAddSheet) {
            AddEditNickSheet(
                bridge: bridge,
                editing: editingAccount,
                onSaved: { msg in onToast(msg) }
            )
        }
        .sheet(item: $detailAccount) { acc in
            NickDetailSheet(bridge: bridge, accountId: acc.id, onToast: onToast)
        }
        .sheet(isPresented: $showGroupPrompt) {
            NavigationView {
                Form {
                    Section("Đặt tên nhóm cho các nick đã tích") {
                        TextField("Ví dụ: PT Hang 6x, Nhóm 1...", text: $groupNameDraft)
                    }
                    Section {
                        Button("Áp dụng nhóm") {
                            let n = bridge.groupSelected(groupNameDraft.trimmingCharacters(in: .whitespaces))
                            onToast("Đã xếp \(n) nick vào '\(groupNameDraft)'")
                            showGroupPrompt = false
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderedProminent)

                        Button("Bỏ nhóm", role: .destructive) {
                            let n = bridge.groupSelected("")
                            onToast("Đã bỏ nhóm \(n) nick")
                            showGroupPrompt = false
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .navigationTitle("Ghép nhóm PT")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { showGroupPrompt = false }
                    }
                }
            }
        }
    }

    private var emptyOnboardingView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "person.badge.plus")
                .font(.system(size: 48))
                .foregroundColor(.blue)
            Text("Chưa có tài khoản nào")
                .font(.title3.bold())
            Text("Thêm tài khoản Ninja School Online thật (hoặc nhập hàng loạt user|pass) để kết nối trực tiếp tới 12 máy chủ NSO qua TCP/Proxy.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                editingAccount = nil
                showAddSheet = true
            } label: {
                Label("Thêm tài khoản thật ngay", systemImage: "plus")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func phaseColor(_ phase: String) -> Color {
        switch phase {
        case "IN_GAME": return Color.green
        case "CHAR_SELECT", "AUTH", "CONNECTING": return Color.orange
        case "ERROR": return Color.red
        default: return Color.gray
        }
    }

    private func phaseLabel(_ phase: String) -> String {
        switch phase {
        case "IN_GAME": return "ONLINE"
        case "CHAR_SELECT": return "CHỌN NV"
        case "AUTH": return "ĐĂNG NHẬP"
        case "CONNECTING": return "KẾT NỐI"
        case "ERROR": return "LỖI"
        default: return "OFFLINE"
        }
    }

    private func nickCard(acc: AccountItemModel) -> some View {
        let pCol = phaseColor(acc.phase)
        let hpRatio = max(0, min(1, Double(acc.hp) / Double(max(1, acc.max_hp))))
        let mpRatio = max(0, min(1, Double(acc.mp) / Double(max(1, acc.max_mp))))

        return VStack(alignment: .leading, spacing: 7) {
            // Row 1: Checkbox + Status Dot + User + Badges
            HStack(spacing: 6) {
                Button {
                    bridge.setSelect(acc.id, !acc.selected)
                } label: {
                    Image(systemName: acc.selected ? "checkmark.square.fill" : "square")
                        .foregroundColor(acc.selected ? Color.blue : Color.gray)
                        .font(.title3)
                }
                .buttonStyle(.plain)

                Circle().fill(pCol).frame(width: 8, height: 8)

                Text(acc.char.isEmpty ? acc.user : acc.char)
                    .font(.subheadline.bold())
                    .lineLimit(1)

                if acc.lv > 0 {
                    Text("Lv.\(acc.lv)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.orange)
                }

                Spacer(minLength: 2)

                Text(phaseLabel(acc.phase))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(pCol.opacity(0.18))
                    .foregroundColor(pCol)
                    .cornerRadius(4)
            }

            // Row 2: Server · Version · Proxy · Group
            HStack(spacing: 6) {
                Text("\(acc.user) · \(acc.server_name) (v\(acc.ver))")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if !acc.group.isEmpty {
                    Text(acc.group)
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.purple.opacity(0.18))
                        .foregroundColor(.purple)
                        .cornerRadius(4)
                }
                if acc.proxy_id > 0 {
                    Text(acc.proxy_name)
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.teal.opacity(0.18))
                        .foregroundColor(.teal)
                        .cornerRadius(4)
                }
            }

            // Row 3: Live HP / MP Bars + Map/Zone/Yen (when online) OR Live Status Message
            if acc.phase == "IN_GAME" {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView(value: hpRatio).tint(Color.red)
                        Text("HP \(acc.hp)/\(acc.max_hp)").font(.system(size: 9, design: .monospaced)).foregroundColor(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView(value: mpRatio).tint(Color.blue)
                        Text("MP \(acc.mp)/\(acc.max_mp)").font(.system(size: 9, design: .monospaced)).foregroundColor(.secondary)
                    }
                }
                HStack {
                    Text("\(acc.map_name) · Khu \(acc.zone)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(acc.yen) Yên · \(acc.xu) Xu")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.orange)
                        .lineLimit(1)
                }
            } else {
                Text(acc.status)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(acc.phase == "ERROR" ? Color.red : Color.secondary)
                    .lineLimit(2)
            }

            // Row 4: 4 Clean Equal Action Buttons
            HStack(spacing: 6) {
                Button {
                    if acc.isRunning {
                        bridge.stopAccount(acc.id)
                        onToast("Đã dừng \(acc.user)")
                    } else {
                        bridge.startAccount(acc.id)
                        onToast("Đang kết nối \(acc.user)...")
                    }
                } label: {
                    Text(acc.isRunning ? "■ Dừng" : "▶ Chạy")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(acc.isRunning ? Color.orange : Color.green)

                Button {
                    bridge.toggleAuto(acc.id)
                } label: {
                    Text(acc.auto ? "Auto: ON" : "Auto: OFF")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(acc.auto ? Color.blue : Color.gray)

                Button {
                    detailAccount = acc
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption)
                        .frame(width: 28)
                }
                .buttonStyle(.bordered)

                Button {
                    if !acc.isRunning {
                        bridge.startAccount(acc.id)
                    }
                    bridge.openViewer(accountId: acc.id)
                } label: {
                    Text("Xem Game")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.indigo)
            }
        }
        .padding(11)
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(acc.selected ? Color.blue : Color.gray.opacity(0.22), lineWidth: acc.selected ? 1.5 : 1)
        )
    }
}

// MARK: - Add / Edit / Bulk Import Nick Sheet

struct AddEditNickSheet: View {
    @ObservedObject var bridge: CoreBridge
    let editing: AccountItemModel?
    var onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0 // 0 = Single, 1 = Bulk
    @State private var user = ""
    @State private var pass = ""
    @State private var charName = ""
    @State private var serverId: UInt32 = 1
    @State private var verIdx: Int = 2
    @State private var proxyId: UInt32 = 0
    @State private var groupName = ""
    @State private var startNow = true
    @State private var bulkText = ""

    var body: some View {
        let servers = bridge.hostState?.servers ?? []
        let proxies = bridge.hostState?.proxies ?? []

        NavigationView {
            Form {
                if editing == nil {
                    Picker("Chế độ", selection: $tab) {
                        Text("Thêm 1 nick").tag(0)
                        Text("Nhập hàng loạt").tag(1)
                    }
                    .pickerStyle(.segmented)
                }

                if tab == 0 {
                    Section("Tài khoản NSO thật") {
                        TextField("Tài khoản (Username)", text: $user)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        SecureField(editing != nil ? "Mật khẩu mới (để trống nếu giữ nguyên)" : "Mật khẩu (Password)", text: $pass)
                        TextField("Tên nhân vật (tự chọn nếu để trống)", text: $charName)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("Nhóm PT (tùy chọn)", text: $groupName)
                    }

                    Section("Máy chủ & Proxy") {
                        Picker("Máy chủ", selection: $serverId) {
                            ForEach(servers) { s in
                                Text("\(s.name) (\(s.host):\(s.port))").tag(s.id)
                            }
                        }
                        Picker("Giao thức", selection: $verIdx) {
                            Text("188 (1.8.8)").tag(0)
                            Text("217 (2.1.7)").tag(1)
                            Text("251 (2.5.1)").tag(2)
                        }
                        .pickerStyle(.segmented)

                        Picker("Proxy", selection: $proxyId) {
                            Text("Kết nối trực tiếp").tag(UInt32(0))
                            ForEach(proxies) { p in
                                Text("\(p.name) (\(p.kind_str) \(p.host):\(p.port))").tag(p.id)
                            }
                        }

                        if editing == nil {
                            Toggle("Kết nối Server ngay sau khi lưu", isOn: $startNow)
                        }
                    }

                    Section {
                        Button {
                            let u = user.trimmingCharacters(in: .whitespaces)
                            guard !u.isEmpty else { return }
                            if let ed = editing {
                                bridge.updateAccount(
                                    id: ed.id, user: u, pass: pass, charName: charName,
                                    serverId: serverId, verIdx: UInt8(verIdx), proxyId: proxyId, group: groupName
                                )
                                onSaved("Đã cập nhật \(u)")
                            } else {
                                _ = bridge.addAccount(
                                    user: u, pass: pass, charName: charName,
                                    serverId: serverId, verIdx: UInt8(verIdx), proxyId: proxyId,
                                    group: groupName, startNow: startNow
                                )
                                onSaved(startNow ? "Đã thêm & đang kết nối \(u)..." : "Đã thêm \(u)")
                            }
                            dismiss()
                        } label: {
                            Text(editing != nil ? "Lưu thay đổi" : (startNow ? "Lưu & Kết nối ngay" : "Lưu tài khoản"))
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(user.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
                    Section("Mặc định cho danh sách") {
                        Picker("Máy chủ", selection: $serverId) {
                            ForEach(servers) { s in
                                Text("\(s.name) (\(s.host):\(s.port))").tag(s.id)
                            }
                        }
                        Picker("Giao thức", selection: $verIdx) {
                            Text("188").tag(0); Text("217").tag(1); Text("251").tag(2)
                        }
                        .pickerStyle(.segmented)
                    }

                    Section("Mỗi dòng 1 nick: user|pass hoặc user|pass|tenNV") {
                        TextEditor(text: $bulkText)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(minHeight: 140)
                        Button {
                            let n = bridge.bulkImport(bulkText, serverId: serverId, verIdx: UInt8(verIdx))
                            onSaved("Đã nhập thành công \(n) tài khoản!")
                            dismiss()
                        } label: {
                            Text("Nhập danh sách")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(bulkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(editing != nil ? "Sửa TK #\(editing!.id)" : "Thêm tài khoản")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear {
                if let ed = editing {
                    user = ed.user
                    charName = ed.char
                    serverId = ed.server_id
                    verIdx = ed.ver_idx
                    proxyId = ed.proxy_id
                    groupName = ed.group
                } else if let first = servers.first {
                    serverId = first.id
                }
            }
        }
    }
}

// MARK: - Per-Nick Detail & Settings Sheet (NickScreen equivalent)

struct NickDetailSheet: View {
    @ObservedObject var bridge: CoreBridge
    let accountId: UInt32
    var onToast: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var localCfg: GameplayConfigModel = .defaultConfig
    @State private var loaded = false
    @State private var showEditSheet = false
    @State private var showMapPicker = false

    var body: some View {
        let acc = bridge.hostState?.accounts.first(where: { $0.id == accountId })

        NavigationView {
            Form {
                if let a = acc {
                    Section("Trạng thái trực tiếp") {
                        HStack {
                            Text("Tài khoản").foregroundColor(.secondary)
                            Spacer()
                            Text("\(a.user) · \(a.server_name) (v\(a.ver))").bold()
                        }
                        HStack {
                            Text("Trạng thái").foregroundColor(.secondary)
                            Spacer()
                            Text(a.status).foregroundColor(a.phase == "IN_GAME" ? Color.green : Color.orange)
                        }
                        HStack {
                            Text("Mạng / Gói tin").foregroundColor(.secondary)
                            Spacer()
                            Text("Ping \(a.ping >= 0 ? "\(a.ping)ms" : "—") · RX \(a.rx) · \(a.proxy_name)").font(.caption.monospaced())
                        }
                        HStack(spacing: 10) {
                            Button(a.isRunning ? "■ Dừng kết nối" : "▶ Kết nối ngay") {
                                if a.isRunning { bridge.stopAccount(a.id) } else { bridge.startAccount(a.id) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(a.isRunning ? Color.orange : Color.green)
                            .frame(maxWidth: .infinity)

                            Button("Mở Game") {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    bridge.openViewer(accountId: a.id)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.indigo)
                            .frame(maxWidth: .infinity)
                        }
                    }

                    Section("Cấu hình Auto riêng cho nick này") {
                        Stepper("Bơm HP < \(localCfg.hp_min)%", value: $localCfg.hp_min, in: 5...95, step: 5)
                        Stepper("Bơm MP < \(localCfg.mp_min)%", value: $localCfg.mp_min, in: 5...95, step: 5)
                        Button {
                            showMapPicker = true
                        } label: {
                            HStack {
                                Text("Map Train").foregroundColor(.primary)
                                Spacer()
                                Text(NsoMapEntry.displayName(localCfg.map_id)).foregroundColor(.blue)
                            }
                        }
                        Stepper("Khu: \(localCfg.zone_id == 0 ? "Tự do" : "Khu \(localCfg.zone_id)")", value: $localCfg.zone_id, in: 0...29)
                        Toggle("Tự tàn sát (ZTrainSetup)", isOn: flagBinding(0))
                        Toggle("Tự bơm HP/MP", isOn: flagBinding(1))
                        Toggle("Goback quay lại khi chết", isOn: flagBinding(2))
                        Toggle("Tự nhặt đồ", isOn: flagBinding(3))
                        Toggle("Quạt tự Buff", isOn: flagBinding(6))
                        Toggle("Auto Reconnect", isOn: flagBinding(12))

                        Button("Lưu cấu hình riêng") {
                            bridge.saveAccountConfig(id: a.id, cfg: localCfg)
                            onToast("Đã lưu cấu hình riêng cho \(a.user)")
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderedProminent)
                    }

                    Section {
                        Button("Chỉnh sửa thông tin đăng nhập / Server / Proxy") {
                            showEditSheet = true
                        }
                        Button("Xóa tài khoản này", role: .destructive) {
                            bridge.deleteAccount(a.id)
                            onToast("Đã xóa \(a.user)")
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(acc != nil ? "Chi tiết #\(acc!.id)" : "Chi tiết")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear {
                if !loaded, let a = acc {
                    localCfg = a.cfg
                    loaded = true
                }
            }
            .sheet(isPresented: $showEditSheet) {
                AddEditNickSheet(bridge: bridge, editing: acc, onSaved: onToast)
            }
            .sheet(isPresented: $showMapPicker) {
                MapPickerSheet(selectedMapId: $localCfg.map_id)
            }
        }
    }

    private func flagBinding(_ bit: Int) -> Binding<Bool> {
        Binding(
            get: { localCfg.hasFlag(bit) },
            set: { localCfg.setFlag(bit, $0) }
        )
    }
}
