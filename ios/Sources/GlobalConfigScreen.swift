import SwiftUI

// MARK: - Authentic ZModForm (`gold_3_zmod_home.png`) Global Auto Setup Screen

struct GlobalConfigScreen: View {
    @ObservedObject var bridge: CoreBridge
    var onToast: (String) -> Void

    @State private var subTab: Int = 0 // 0=Train, 1=HP/MP, 2=Nhặt đồ, 3=PT & Nâng cao
    @State private var showMapPicker = false

    var body: some View {
        let selCount = bridge.hostState?.selected_count ?? 0

        VStack(spacing: 6) {
            // Child Cloud Tabs (1:1 with ZModForm `Cơ bản | Quạt buff | Nâng cao`!)
            HStack(spacing: 5) {
                NsoCloudButton(title: "Train & Map", selected: subTab == 0, fontSize: 10.5, height: 25, expand: true) { subTab = 0 }
                NsoCloudButton(title: "HP / MP", selected: subTab == 1, fontSize: 10.5, height: 25, expand: true) { subTab = 1 }
                NsoCloudButton(title: "Nhặt & Đồ", selected: subTab == 2, fontSize: 10.5, height: 25, expand: true) { subTab = 2 }
                NsoCloudButton(title: "PT & Buff", selected: subTab == 3, fontSize: 10.5, height: 25, expand: true) { subTab = 3 }
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)

            ScrollView {
                VStack(spacing: 5) {
                    if subTab == 0 {
                        NsoSectionHeader(title: "Địa điểm & Mục tiêu (ZTrainSetup)")
                        flagRow("Tự tàn sát quái", bit: 0)

                        NsoEntryRow {
                            NsoOutlinedLabel(text: "Map train", size: 12, color: .white)
                            Spacer()
                            NsoCloudButton(
                                title: "\(bridge.globalForm.map_id) · \(NsoMapEntry.shortName(bridge.globalForm.map_id)) >",
                                selected: false,
                                fontSize: 11,
                                height: 24
                            ) {
                                showMapPicker = true
                            }
                        }

                        NsoEntryRow {
                            NsoOutlinedLabel(text: "Khu train", size: 12, color: .white)
                            Spacer()
                            HStack(spacing: 5) {
                                NsoCloudButton(title: "-", fontSize: 12, height: 23) {
                                    bridge.globalForm.zone_id = max(0, bridge.globalForm.zone_id - 1)
                                }
                                NsoOutlinedLabel(
                                    text: bridge.globalForm.zone_id == 0 ? "Giữ nguyên" : "\(bridge.globalForm.zone_id)",
                                    size: 11.5,
                                    color: NsoPalette.yellowInput,
                                    monospaced: true
                                )
                                .frame(minWidth: 66)
                                NsoCloudButton(title: "+", fontSize: 12, height: 23) {
                                    bridge.globalForm.zone_id = min(29, bridge.globalForm.zone_id + 1)
                                }
                            }
                        }

                        NsoEntryRow {
                            NsoOutlinedLabel(text: "Tầm đánh: \(bridge.globalForm.range) px", size: 12, color: .white)
                            Spacer()
                            HStack(spacing: 5) {
                                NsoCloudButton(title: "-20", fontSize: 10.5, height: 23) {
                                    bridge.globalForm.range = max(60, bridge.globalForm.range - 20)
                                }
                                NsoCloudButton(title: "+20", fontSize: 10.5, height: 23) {
                                    bridge.globalForm.range = min(360, bridge.globalForm.range + 20)
                                }
                            }
                        }

                        NsoEntryRow {
                            NsoOutlinedLabel(text: "Ô chiêu chính", size: 12, color: .white)
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach(0..<5, id: \.self) { s in
                                    NsoCloudButton(
                                        title: "#\(s + 1)",
                                        selected: bridge.globalForm.skill_slot == s,
                                        fontSize: 10.5,
                                        height: 23
                                    ) {
                                        bridge.globalForm.skill_slot = s
                                    }
                                }
                            }
                        }

                        flagRow("Goback quay lại bãi khi chết", bit: 2)
                        flagRow("Tự kết nối lại khi mất mạng", bit: 12)
                    } else if subTab == 1 {
                        NsoSectionHeader(title: "Sinh tồn & Hồi phục (ZHpMpSync)")
                        flagRow("Tự động bơm bình HP / MP", bit: 1)

                        NsoEntryRow {
                            NsoOutlinedLabel(text: "Ngưỡng bơm HP: < \(bridge.globalForm.hp_min)%", size: 12, color: .white)
                            Spacer()
                            HStack(spacing: 5) {
                                NsoCloudButton(title: "-5%", fontSize: 10.5, height: 23) {
                                    bridge.globalForm.hp_min = max(5, bridge.globalForm.hp_min - 5)
                                }
                                NsoCloudButton(title: "+5%", fontSize: 10.5, height: 23) {
                                    bridge.globalForm.hp_min = min(95, bridge.globalForm.hp_min + 5)
                                }
                            }
                        }

                        NsoEntryRow {
                            NsoOutlinedLabel(text: "Ngưỡng bơm MP: < \(bridge.globalForm.mp_min)%", size: 12, color: .white)
                            Spacer()
                            HStack(spacing: 5) {
                                NsoCloudButton(title: "-5%", fontSize: 10.5, height: 23) {
                                    bridge.globalForm.mp_min = max(5, bridge.globalForm.mp_min - 5)
                                }
                                NsoCloudButton(title: "+5%", fontSize: 10.5, height: 23) {
                                    bridge.globalForm.mp_min = min(95, bridge.globalForm.mp_min + 5)
                                }
                            }
                        }

                        flagRow("Tự dùng thức ăn khi thiếu HP", bit: 13)
                        flagRow("Hồi sinh lượng tại chỗ (tắt = về làng)", bit: 14)
                    } else if subTab == 2 {
                        NsoSectionHeader(title: "Nhặt vật phẩm & Rương đồ")
                        flagRow("Tự nhặt vật phẩm rơi gần", bit: 3)
                        flagRow("Cất rương / Lọc đồ rác khi đầy túi", bit: 4)
                        flagRow("Hỗ trợ Luyện đá / Đập đồ", bit: 11)
                    } else {
                        NsoSectionHeader(title: "Nhóm PT, Quạt Buff & Hoạt động")
                        flagRow("Tự tạo / nhận lời mời PT (ZPartySetup)", bit: 5)
                        flagRow("Quạt tự chia lượt Buff", bit: 6)
                        flagRow("Canh & ưu tiên Tinh Anh / Thủ Lĩnh", bit: 7)
                        flagRow("Tự đi Hang động (ZCaveSetup)", bit: 8)
                        flagRow("PK âm giữ Level", bit: 9)
                        flagRow("Tự gọi Phân thân (ZCloneSetup)", bit: 10)
                    }
                }
                .padding(.horizontal, 6)
            }

            // Authentic ZModForm Footer Bar
            HStack(spacing: 6) {
                NsoCloudButton(
                    title: selCount > 0 ? "Lưu & Áp Cho \(selCount) Nick Đang Tích" : "Lưu Cấu Hình Chung",
                    selected: true,
                    fontSize: 11.5,
                    height: 29,
                    expand: true
                ) {
                    let n = bridge.saveGlobalConfig(applyToSelected: true)
                    if n > 0 {
                        onToast("Đã áp cấu hình Auto cho \(n) nick đang tích!")
                    } else {
                        onToast("Đã lưu cấu hình Auto mặc định")
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .sheet(isPresented: $showMapPicker) {
            MapPickerSheet(selectedMapId: $bridge.globalForm.map_id)
        }
    }

    private func flagRow(_ title: String, bit: Int) -> some View {
        NsoEntryRow {
            NsoAmberSwitch(isOn: Binding(
                get: { bridge.globalForm.hasFlag(bit) },
                set: { bridge.globalForm.setFlag(bit, $0) }
            ))
            NsoOutlinedLabel(text: title, size: 12, color: .white)
            Spacer()
        }
    }
}

// MARK: - Searchable 161-Map Wooden ZModForm Picker Sheet

struct MapPickerSheet: View {
    @Binding var selectedMapId: Int
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private static let extraNames: [Int: String] = [
        0: "Trường Kozakura", 4: "Rừng Đào", 5: "Rừng Khỉ", 6: "Thác Kojin",
        7: "Hẻm Núi", 8: "Sân Đền", 9: "Đền Cổ", 13: "Cầu Gió", 14: "Suối Đá",
        15: "Đồi Trúc", 16: "Vách Núi", 18: "Cánh Đồng Tuyết", 19: "Đèo Tuyết",
        20: "Hồ Băng", 21: "Động Tuyết", 24: "Vịnh Cát", 25: "Đảo Nhỏ", 26: "Rừng Dừa",
        29: "Đồi Thông", 30: "Thác Nước", 31: "Hang Sâu", 33: "Cổng Làng",
        40: "Đồi Hoang", 45: "Thung Lũng Gió", 55: "Rừng Sinh Tử", 56: "Bờ Hồ Orochi",
        57: "Tiền Đền Orochi", 58: "Sân sau đền Orochi", 59: "Đền Orochi",
        68: "Khu Đá Đỏ", 75: "Đỉnh Tuyết Sơn", 138: "Làng Cổ", 139: "Tiên Cảnh"
    ]

    var body: some View {
        let allMaps: [NsoMapEntry] = (0...160).map { id in
            if let known = NsoMapEntry.popular.first(where: { $0.id == id }) {
                return known
            }
            if let ex = Self.extraNames[id] {
                return NsoMapEntry(id: id, name: ex)
            }
            return NsoMapEntry(id: id, name: "Bản đồ #\(id)")
        }
        let filtered = query.trimmingCharacters(in: .whitespaces).isEmpty
            ? allMaps
            : allMaps.filter {
                $0.name.localizedCaseInsensitiveContains(query) || "\($0.id)".contains(query)
            }

        ZStack {
            NsoScenicBackdrop(bgId: 0, scrollSpeed: 8.0, dimOpacity: 0.25)
            VStack(spacing: 8) {
                NsoWoodPanel(titleBadge: "Chọn Map (161 Bản Đồ Thật)", contentPadding: 10) {
                    VStack(spacing: 8) {
                        NsoRecessedInput(placeholder: "Tìm tên map hoặc ID (VD: 58, Orochi, Kojin)...", text: $query)

                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(filtered) { m in
                                    Button {
                                        selectedMapId = m.id
                                        dismiss()
                                    } label: {
                                        NsoEntryRow(highlighted: selectedMapId == m.id) {
                                            NsoOutlinedLabel(
                                                text: "[\(m.id)] \(m.name)",
                                                size: 12,
                                                color: selectedMapId == m.id ? NsoPalette.yellowInput : .white
                                            )
                                            Spacer()
                                            if selectedMapId == m.id {
                                                NsoOutlinedLabel(text: "✓ Đang chọn", size: 10.5, color: NsoPalette.onlineGreen)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 29, expand: true) {
                            dismiss()
                        }
                    }
                }
                .padding(8)
            }
        }
        .preferredColorScheme(.dark)
    }
}
