import SwiftUI

struct GlobalConfigScreen: View {
    @ObservedObject var bridge: CoreBridge
    var onToast: (String) -> Void

    @State private var showMapPicker = false

    var body: some View {
        let selCount = bridge.hostState?.selected_count ?? 0

        NavigationView {
            Form {
                Section {
                    Button {
                        let n = bridge.saveGlobalConfig(applyToSelected: true)
                        if n > 0 {
                            onToast("Đã lưu & áp cấu hình cho \(n) nick đang tích!")
                        } else {
                            onToast("Đã lưu cấu hình chung (chưa có nick nào đang tích)")
                        }
                    } label: {
                        Text(selCount > 0 ? "Lưu & Áp đồng bộ cho \(selCount) nick đang tích" : "Lưu cấu hình chung mặc định")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } header: {
                    Text("Đồng bộ NSOVTIDOL Auto (Không cần mở Game)")
                }

                Section("1. Sinh tồn & Hồi phục (ZHpMpSync)") {
                    Stepper("Bơm HP khi < \(bridge.globalForm.hp_min)%", value: $bridge.globalForm.hp_min, in: 5...95, step: 5)
                    Stepper("Bơm MP khi < \(bridge.globalForm.mp_min)%", value: $bridge.globalForm.mp_min, in: 5...95, step: 5)
                    Toggle("Tự bơm HP/MP", isOn: flagBinding(1))
                    Toggle("Tự dùng thức ăn khi thiếu HP", isOn: flagBinding(13))
                    Toggle("Goback quay lại khi tử nạn", isOn: flagBinding(2))
                    Toggle("Hồi sinh tại chỗ (tắt = về làng)", isOn: flagBinding(14))
                }

                Section("2. Bãi Train & Tàn sát (ZTrainSetup)") {
                    Button {
                        showMapPicker = true
                    } label: {
                        HStack {
                            Text("Map Train (161 map thật)").foregroundColor(.primary)
                            Spacer()
                            Text(NsoMapEntry.displayName(bridge.globalForm.map_id))
                                .foregroundColor(.blue)
                        }
                    }
                    Stepper("Khu: \(bridge.globalForm.zone_id == 0 ? "Giữ nguyên" : "Khu \(bridge.globalForm.zone_id)")", value: $bridge.globalForm.zone_id, in: 0...29)
                    Stepper("Tầm đánh: \(bridge.globalForm.range) px", value: $bridge.globalForm.range, in: 60...350, step: 20)
                    Stepper("Ô chiêu chính: #\(bridge.globalForm.skill_slot + 1)", value: $bridge.globalForm.skill_slot, in: 0...4)
                    Toggle("Tự tàn sát quái", isOn: flagBinding(0))
                }

                Section("3. Nhặt đồ & Rương (ItemFilter)") {
                    Toggle("Tự nhặt vật phẩm rơi gần", isOn: flagBinding(3))
                    Toggle("Cất rương / Bán rác khi đầy túi", isOn: flagBinding(4))
                }

                Section("4. Nhóm PT, Quạt Buff & Nâng cao (NSOVTIDOL)") {
                    Toggle("Tự tạo / nhận nhóm PT (ZPartySetup)", isOn: flagBinding(5))
                    Toggle("Quạt tự chia lượt Buff", isOn: flagBinding(6))
                    Toggle("Canh & Báo Tinh Anh / Thủ Lĩnh", isOn: flagBinding(7))
                    Toggle("Tự đi Hang động (ZCaveSetup)", isOn: flagBinding(8))
                    Toggle("PK âm giữ Level (ZReferenceTrainPk)", isOn: flagBinding(9))
                    Toggle("Tự gọi Phân thân (ZCloneSetup)", isOn: flagBinding(10))
                    Toggle("Luyện đá / Đập đồ (ZEquipmentUpgrade)", isOn: flagBinding(11))
                    Toggle("Tự kết nối lại khi mất mạng (Auto Reconnect)", isOn: flagBinding(12))
                }
            }
            .navigationTitle("Cấu hình Auto")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showMapPicker) {
            MapPickerSheet(selectedMapId: $bridge.globalForm.map_id)
        }
    }

    private func flagBinding(_ bit: Int) -> Binding<Bool> {
        Binding(
            get: { bridge.globalForm.hasFlag(bit) },
            set: { bridge.globalForm.setFlag(bit, $0) }
        )
    }
}

// MARK: - Searchable 161-Map Picker Sheet (MapPickerScreen equivalent)

struct MapPickerSheet: View {
    @Binding var selectedMapId: Int
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let allMaps: [NsoMapEntry] = (0...160).map { id in
            if let known = NsoMapEntry.popular.first(where: { $0.id == id }) {
                return known
            }
            return NsoMapEntry(id: id, name: "Bản đồ #\(id)")
        }
        let filtered = query.trimmingCharacters(in: .whitespaces).isEmpty
            ? allMaps
            : allMaps.filter {
                $0.name.localizedCaseInsensitiveContains(query) || "\($0.id)".contains(query)
            }

        NavigationView {
            VStack(spacing: 0) {
                TextField("Tìm theo tên hoặc ID map (0..160)...", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .padding(10)

                List(filtered) { m in
                    Button {
                        selectedMapId = m.id
                        dismiss()
                    } label: {
                        HStack {
                            Text("[\(m.id)] \(m.name)")
                                .foregroundColor(.primary)
                            Spacer()
                            if selectedMapId == m.id {
                                Image(systemName: "checkmark").foregroundColor(.blue)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chọn bản đồ (161 Map)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
