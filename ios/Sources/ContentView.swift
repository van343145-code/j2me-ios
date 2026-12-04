import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var bridge = CoreBridge()
    @State private var selectedTab = 0
    @State private var isGameFullscreen = false
    @State private var isSleepOLED = false
    @State private var showBulkImport = false
    @State private var bulkText = "acc_moi_11||127.0.0.1:14444|251|Ninja11"
    @State private var toastMsg: String?

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // Global Header
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NSOVTIDOL QLTK")
                            .font(.headline)
                        if let s = bridge.snapshot {
                            Text("Tích \(s.selected_count)/\(s.accounts.count) · Auto \(s.auto_count) · \(s.viewed_id != nil ? "Xem #\(s.viewed_id!)" : "Ẩn 0 FPS")")
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Button("+ Nhập") { showBulkImport = true }
                        .font(.caption.bold())
                        .buttonStyle(.bordered)
                    Button("Ngủ") {
                        bridge.setViewed(0)
                        isSleepOLED = true
                    }
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(UIColor.secondarySystemBackground))

                // Floating On-Demand Game Window (destroyed at 0 FPS when viewed_id == nil)
                if bridge.snapshot?.viewed_id != nil && !isGameFullscreen {
                    GameWindowView(bridge: bridge, isFullscreen: $isGameFullscreen)
                }

                // 2-TAB MAIN VIEW: Tab 1 = Tài khoản | Tab 2 = Chức năng Auto
                TabView(selection: $selectedTab) {
                    accountsTab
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

            // Fullscreen Game Window Overlay
            if bridge.snapshot?.viewed_id != nil && isGameFullscreen {
                VStack {
                    GameWindowView(bridge: bridge, isFullscreen: $isGameFullscreen)
                    Spacer()
                }
                .background(Color.black.ignoresSafeArea())
            }

            // OLED Black Screen Sleep Mode (keeps app foreground & sockets alive!)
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
                                Text("\(s.auto_count)/\(s.accounts.count) TK đang Auto ẩn · GPU 0 FPS · Yên: \(s.total_yen)")
                                    .font(.caption.monospaced())
                                    .foregroundColor(.gray)
                            }
                            Text("Chạm bất kỳ đâu để mở sáng")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.top, 16)
                        }
                    )
                    .onTapGesture {
                        isSleepOLED = false
                    }
            }

            // Toast banner
            if let msg = toastMsg {
                VStack {
                    Text(msg)
                        .font(.caption.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                        .padding(.top, 56)
                    Spacer()
                }
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .sheet(isPresented: $showBulkImport) {
            NavigationView {
                VStack(spacing: 12) {
                    Text("Mỗi dòng 1 TK: user|pass|host:port|ver|char")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextEditor(text: $bulkText)
                        .font(.caption.monospaced())
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.4)))
                    Button("Thêm vào QLTK") {
                        let added = bridge.bulkImport(bulkText)
                        showBulkImport = false
                        flashToast("Đã thêm +\(added) tài khoản!")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
                .navigationTitle("Nhập hàng loạt TK")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { showBulkImport = false }
                    }
                }
            }
        }
    }

    // MARK: - TAB 1: TÀI KHOẢN (10 TK + Checkbox + Sync Start/Stop)
    private var accountsTab: some View {
        let snap = bridge.snapshot
        let accounts = snap?.accounts ?? []
        let selCount = snap?.selected_count ?? 0
        let allSelected = !accounts.isEmpty && selCount == accounts.count

        return VStack(spacing: 8) {
            // Selection + Sync Auto Toolbar
            VStack(spacing: 8) {
                HStack {
                    Button {
                        bridge.selectAll(!allSelected)
                    } label: {
                        Label("Tích hết (\(selCount)/\(accounts.count))", systemImage: allSelected ? "checkmark.square.fill" : "square")
                            .font(.subheadline.bold())
                    }
                    Spacer()
                    Button("1-5") { bridge.selectRange(1, 5) }.font(.caption).buttonStyle(.bordered)
                    Button("6-10") { bridge.selectRange(6, 10) }.font(.caption).buttonStyle(.bordered)
                }

                HStack(spacing: 8) {
                    Button {
                        let n = bridge.syncAutoSelected(turnOn: true)
                        flashToast("Đã BẬT Auto đồng bộ \(n) TK!")
                    } label: {
                        Text("▶ Bật Auto đồng bộ (\(selCount))")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        let n = bridge.syncAutoSelected(turnOn: false)
                        flashToast("Đã TẮT Auto \(n) TK!")
                    } label: {
                        Text("■ Tắt Auto (\(selCount))")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(10)
            .background(Color(UIColor.secondarySystemBackground))
            .cornerRadius(12)
            .padding(.horizontal, 10)
            .padding(.top, 8)

            // Account List
            List(accounts) { acc in
                let isViewing = snap?.viewed_id == acc.id
                HStack(spacing: 8) {
                    Button {
                        bridge.toggleSelect(id: acc.id, checked: !acc.selected)
                    } label: {
                        Image(systemName: acc.selected ? "checkmark.square.fill" : "square")
                            .foregroundColor(acc.selected ? .blue : .secondary)
                            .font(.title3)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(acc.auto ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            Text("#\(acc.id) \(acc.user)")
                                .font(.subheadline.bold())
                                .lineLimit(1)
                            Text("\(acc.yen)y")
                                .font(.caption.monospaced())
                                .foregroundColor(.orange)
                        }
                        Text("\(acc.map_name) K\(acc.zone) · H<\(acc.hp_min)% M<\(acc.mp_min)% · (\(acc.x),\(acc.y))")
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button(acc.auto ? "BẬT" : "TẮT") {
                        bridge.toggleAutoSingle(id: acc.id)
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.bordered)
                    .tint(acc.auto ? Color.blue : Color.gray)

                    Button(isViewing ? "Ẩn" : "Xem") {
                        bridge.setViewed(isViewing ? 0 : acc.id)
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.borderedProminent)
                    .tint(isViewing ? Color.blue : Color.gray)
                }
                .opacity(acc.selected ? 1.0 : 0.65)
            }
            .listStyle(.plain)
        }
    }

    // MARK: - TAB 2: CHỨC NĂNG AUTO (Đồng bộ cho tất cả TK đã tích)
    private var autoFeaturesTab: some View {
        let selCount = bridge.snapshot?.selected_count ?? 0
        return Form {
            Section {
                HStack {
                    Text("Đang chọn: \(selCount) TK")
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

    private func flashToast(_ message: String) {
        toastMsg = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if toastMsg == message { toastMsg = nil }
        }
    }
}
