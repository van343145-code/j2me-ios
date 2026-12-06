import SwiftUI
import UIKit

struct AccountsScreen: View {
    @ObservedObject var bridge: CoreBridge
    var onToast: (String) -> Void

    @State private var filterMode: Int = 0 // 0=All, 1=Online, 2=Offline
    @State private var addSheetInitialTab: Int = 0
    @State private var showAddSheet = false
    @State private var editingAccount: AccountItemModel? = nil
    @State private var detailAccount: AccountItemModel? = nil
    @State private var showGroupPrompt = false
    @State private var groupNameDraft = "Nhóm 1"

    // MainForm QLTK Quick Auto-Login fields (nhập TK / MK / Server -> tự Login ở UI Xem Game iOS Gốc Rust!)
    @State private var quickUser = ""
    @State private var quickPass = ""
    @State private var quickServerId: UInt32 = 1
    @State private var quickVerIdx: Int = 2
    @State private var showQuickLoginBox = true

    var body: some View {
        let state = bridge.hostState
        let allAccs = state?.accounts ?? []
        let servers = state?.servers ?? []
        let onlineCount = state?.online_count ?? 0
        let offlineCount = max(0, allAccs.count - onlineCount)
        let filtered = allAccs.filter { a in
            if filterMode == 1 { return a.isRunning }
            if filterMode == 2 { return !a.isRunning }
            return true
        }
        let selCount = state?.selected_count ?? 0
        let allSelected = !allAccs.isEmpty && selCount == allAccs.count
        let selServer = servers.first(where: { $0.id == quickServerId }) ?? servers.first

        GeometryReader { geo in
            let isWide = geo.size.width >= 580
            let columns = isWide
                ? [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                : [GridItem(.flexible())]

            VStack(spacing: 6) {
                // MARK: MainForm QLTK Quick Login Bar (Nhập TK / MK / Server -> Tự Login ở UI Game iOS Gốc Rust!)
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        NsoOutlinedLabel(
                            text: "ĐĂNG NHẬP NHANH (QLTK → UI iOS GỐC RUST)",
                            size: 10,
                            color: NsoPalette.yellowInput
                        )
                        Spacer()
                        NsoCloudButton(
                            title: showQuickLoginBox ? "Thu gọn ▲" : "Mở Form ▼",
                            selected: false,
                            fontSize: 9.5,
                            height: 20
                        ) {
                            showQuickLoginBox.toggle()
                        }
                    }

                    if showQuickLoginBox {
                        HStack(spacing: 5) {
                            TextField("Tài khoản (TK)", text: $quickUser)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(NsoPalette.yellowInput)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(NsoPalette.inputWell)
                                .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))

                            SecureField("Mật khẩu (MK)", text: $quickPass)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(NsoPalette.yellowInput)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(NsoPalette.inputWell)
                                .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
                        }

                        HStack(spacing: 5) {
                            Menu {
                                ForEach(servers) { s in
                                    Button("\(s.name) (\(s.host):\(s.port))") {
                                        quickServerId = s.id
                                    }
                                }
                            } label: {
                                NsoOutlinedLabel(
                                    text: "SV: \(selServer?.name ?? "Kunai") ▾",
                                    size: 10.5,
                                    color: NsoPalette.yellowInput
                                )
                                .padding(.horizontal, 8)
                                .frame(height: 25)
                                .background(NsoCloudBg(selected: false))
                            }

                            Menu {
                                Button("v1.8.8") { quickVerIdx = 0 }
                                Button("v2.1.7") { quickVerIdx = 1 }
                                Button("v2.5.1") { quickVerIdx = 2 }
                            } label: {
                                NsoOutlinedLabel(
                                    text: quickVerIdx == 0 ? "1.8.8 ▾" : (quickVerIdx == 1 ? "2.1.7 ▾" : "2.5.1 ▾"),
                                    size: 10.5,
                                    color: .white
                                )
                                .padding(.horizontal, 7)
                                .frame(height: 25)
                                .background(NsoCloudBg(selected: false))
                            }

                            Spacer(minLength: 2)

                            NsoCloudButton(
                                title: "▶ Đăng nhập",
                                selected: true,
                                textColor: NsoPalette.onlineGreen,
                                fontSize: 11,
                                height: 25
                            ) {
                                let u = quickUser.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !u.isEmpty else {
                                    onToast("Nhập tài khoản (TK) trước khi đăng nhập!")
                                    return
                                }
                                let sid = selServer?.id ?? quickServerId
                                let id = bridge.quickLoginFromMainForm(
                                    user: u,
                                    pass: quickPass,
                                    serverId: sid,
                                    verIdx: UInt8(quickVerIdx)
                                )
                                if id > 0 {
                                    onToast("Đang tự đăng nhập \(u) vào \(selServer?.name ?? "Server") trên UI iOS Gốc...")
                                }
                            }
                        }
                    }
                }
                .padding(7)
                .background(NsoPalette.rowFill)
                .overlay(Rectangle().stroke(NsoPalette.goldTitle.opacity(0.65), lineWidth: 1))
                .padding(.horizontal, 6)
                .padding(.top, 5)

                // Sub-tabs row (`Tất cả | Online | Offline` + `+ Thêm Nick`)
                if !allAccs.isEmpty {
                    HStack(spacing: 5) {
                        NsoCloudButton(title: "Tất cả (\(allAccs.count))", selected: filterMode == 0, fontSize: 10.5, height: 25, expand: true) {
                            filterMode = 0
                        }
                        NsoCloudButton(title: "Online (\(onlineCount))", selected: filterMode == 1, fontSize: 10.5, height: 25, expand: true) {
                            filterMode = 1
                        }
                        NsoCloudButton(title: "Offline (\(offlineCount))", selected: filterMode == 2, fontSize: 10.5, height: 25, expand: true) {
                            filterMode = 2
                        }
                        NsoCloudButton(title: "+ Thêm", selected: true, fontSize: 11, height: 25) {
                            editingAccount = nil
                            addSheetInitialTab = 0
                            showAddSheet = true
                        }
                    }
                    .padding(.horizontal, 6)
                }

                // Live Headless 0 FPS Status Strip inside QLTK only when UI is actually hidden!
                if onlineCount > 0 && bridge.isHeadlessUiHidden {
                    HStack(spacing: 6) {
                        Circle().fill(NsoPalette.onlineGreen).frame(width: 7, height: 7)
                        NsoOutlinedLabel(
                            text: "UI Game: ĐANG ẨN (0 FPS) · \(onlineCount) nick đang chạy ngầm",
                            size: 10.5,
                            color: NsoPalette.yellowInput
                        )
                        .lineLimit(1)
                        Spacer()
                        NsoCloudButton(title: "Hiện Game", selected: true, fontSize: 10, height: 22) {
                            bridge.isHeadlessUiHidden = false
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(NsoPalette.dwBtnFill)
                    .overlay(Rectangle().stroke(NsoPalette.onlineGreen.opacity(0.65), lineWidth: 1))
                    .padding(.horizontal, 6)
                }

                // Batch Control Strip (when accounts exist)
                if !allAccs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            HStack(spacing: 5) {
                                NsoAmberSwitch(isOn: Binding(
                                    get: { allSelected },
                                    set: { bridge.selectAll($0) }
                                ))
                                NsoOutlinedLabel(text: "Tích (\(selCount))", size: 10.5, color: NsoPalette.creamText)
                            }
                            .padding(.trailing, 4)

                            if selCount > 0 {
                                NsoCloudButton(title: "▶ Chạy (\(selCount))", selected: true, textColor: NsoPalette.onlineGreen, fontSize: 10.5, height: 24) {
                                    let n = bridge.startSelected()
                                    onToast("Đang kết nối \(n) nick...")
                                }
                                NsoCloudButton(title: "■ Dừng", selected: false, textColor: .orange, fontSize: 10.5, height: 24) {
                                    let n = bridge.stopSelected()
                                    onToast("Đã dừng \(n) nick")
                                }
                                NsoCloudButton(title: "↻ ReLogin", selected: false, textColor: NsoPalette.yellowInput, fontSize: 10.5, height: 24) {
                                    let n = bridge.reloginSelected()
                                    onToast("Đang ReLogin sạch \(n) nick...")
                                }
                                NsoCloudButton(title: "Auto Bật", selected: false, fontSize: 10.5, height: 24) {
                                    let n = bridge.setAutoSelected(true)
                                    onToast("Đã bật Auto \(n) nick")
                                }
                                NsoCloudButton(title: "Auto Tắt", selected: false, fontSize: 10.5, height: 24) {
                                    let n = bridge.setAutoSelected(false)
                                    onToast("Đã tắt Auto \(n) nick")
                                }
                                NsoCloudButton(title: "Nhóm PT", selected: false, fontSize: 10.5, height: 24) {
                                    showGroupPrompt = true
                                }
                                NsoCloudButton(title: "Xóa", selected: false, textColor: Color(red: 1.0, green: 0.45, blue: 0.40), fontSize: 10.5, height: 24) {
                                    let n = bridge.deleteSelected()
                                    onToast("Đã xóa \(n) nick")
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }

                // Account List or Authentic Class_em Onboarding Menu
                if allAccs.isEmpty {
                    emptyOnboardingView
                } else if filtered.isEmpty {
                    VStack {
                        Spacer()
                        NsoOutlinedLabel(text: "Không có tài khoản nào trong mục này.", size: 12, color: NsoPalette.mutedCream)
                        Spacer()
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 7) {
                            ForEach(filtered) { acc in
                                nickCard(acc: acc)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 8)
                    }
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddEditNickSheet(
                bridge: bridge,
                editing: editingAccount,
                initialTab: addSheetInitialTab,
                onSaved: { msg in onToast(msg) }
            )
        }
        .sheet(item: $detailAccount) { acc in
            NickDetailSheet(bridge: bridge, accountId: acc.id, onToast: onToast)
        }
        .sheet(isPresented: $showGroupPrompt) {
            groupAssignSheet
        }
    }

    private var emptyOnboardingView: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    NsoCloudButton(title: "+ Nhập Hàng Loạt", selected: false, fontSize: 10.5, height: 27, expand: true) {
                        editingAccount = nil
                        addSheetInitialTab = 1
                        showAddSheet = true
                    }
                    NsoCloudButton(title: "Xem Map Offline", selected: false, fontSize: 10.5, height: 27, expand: true) {
                        bridge.openOfflineMapViewer(mapId: 10)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.top, 4)

                Text("Nhập TK / MK / Máy chủ ở khung trên rồi bấm [▶ Đăng nhập]: khung Game iOS Gốc (Rust) sẽ tự điền TK/MK, tự kết nối Server, chọn nhân vật và vào game. Bấm [Ẩn UI 0 FPS] ở góc trên bất cứ lúc nào — mọi kết nối & Auto vẫn chạy ngầm 100%.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(NsoPalette.creamText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
        }
    }

    private var groupAssignSheet: some View {
        ZStack {
            NsoScenicBackdrop(bgId: 0, scrollSpeed: 8.0, dimOpacity: 0.28)
            VStack(spacing: 14) {
                NsoWoodPanel(titleBadge: "Ghép Nhóm PT", contentPadding: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        NsoSectionHeader(title: "Tên nhóm cho các nick đang tích")
                        NsoRecessedInput(placeholder: "Ví dụ: PT Hang 6x, Nhóm 1...", text: $groupNameDraft)

                        HStack(spacing: 8) {
                            NsoCloudButton(title: "Áp dụng nhóm", selected: true, fontSize: 12, height: 30, expand: true) {
                                let n = bridge.groupSelected(groupNameDraft.trimmingCharacters(in: .whitespaces))
                                onToast("Đã xếp \(n) nick vào '\(groupNameDraft)'")
                                showGroupPrompt = false
                            }
                            NsoCloudButton(title: "Bỏ nhóm", selected: false, textColor: Color(red: 1.0, green: 0.45, blue: 0.40), fontSize: 12, height: 30, expand: true) {
                                let n = bridge.groupSelected("")
                                onToast("Đã bỏ nhóm \(n) nick")
                                showGroupPrompt = false
                            }
                        }
                        NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 28, expand: true) {
                            showGroupPrompt = false
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func phaseColor(_ phase: String) -> Color {
        switch phase {
        case "IN_GAME": return NsoPalette.onlineGreen
        case "CHAR_SELECT", "AUTH", "CONNECTING": return NsoPalette.yellowInput
        case "ERROR": return Color(red: 1.0, green: 0.38, blue: 0.34)
        default: return NsoPalette.mutedCream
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
        let hpRatio = max(0, min(1, CGFloat(acc.hp) / CGFloat(max(1, acc.max_hp))))
        let mpRatio = max(0, min(1, CGFloat(acc.mp) / CGFloat(max(1, acc.max_mp))))

        return VStack(alignment: .leading, spacing: 6) {
            // Row 1: Amber Switch + Status Dot + Character/Username + Lv + Phase Badge
            HStack(spacing: 6) {
                NsoAmberSwitch(isOn: Binding(
                    get: { acc.selected },
                    set: { bridge.setSelect(acc.id, $0) }
                ))

                Circle().fill(pCol).frame(width: 8, height: 8)

                NsoOutlinedLabel(
                    text: acc.char.isEmpty ? acc.user : acc.char,
                    size: 13,
                    color: acc.phase == "IN_GAME" ? NsoPalette.yellowInput : .white
                )
                .lineLimit(1)

                if acc.lv > 0 {
                    NsoOutlinedLabel(text: "Lv.\(acc.lv)", size: 11, color: NsoPalette.goldTitle, monospaced: true)
                }

                Spacer(minLength: 2)

                Text(phaseLabel(acc.phase))
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(NsoPalette.badgeWood)
                    .foregroundColor(pCol)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(pCol.opacity(0.7), lineWidth: 1))
                    .cornerRadius(3)
            }

            // Row 2: Server · Protocol · Group · Proxy
            HStack(spacing: 5) {
                Text("\(acc.user) · \(acc.server_name) (v\(acc.ver))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(NsoPalette.creamText)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if !acc.group.isEmpty {
                    Text(acc.group)
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(NsoPalette.sectionFill)
                        .foregroundColor(NsoPalette.goldTitle)
                        .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 0.8))
                }
                if acc.proxy_id > 0 {
                    Text(acc.proxy_name)
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(NsoPalette.sectionFill)
                        .foregroundColor(.cyan)
                        .overlay(Rectangle().stroke(Color.cyan.opacity(0.6), lineWidth: 0.8))
                }
            }

            // Row 3: Authentic NSO Red HP & Blue MP Pixel Bars + Map/Zone/Yen
            if acc.phase == "IN_GAME" {
                HStack(spacing: 8) {
                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.black.opacity(0.75))
                            Rectangle().fill(Color(red: 0.88, green: 0.06, blue: 0.10))
                                .frame(width: barGeo.size.width * hpRatio)
                            NsoOutlinedLabel(text: "HP \(acc.hp)/\(acc.max_hp)", size: 9, color: .white, monospaced: true)
                                .padding(.leading, 4)
                        }
                        .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 0.8))
                    }
                    .frame(height: 13)

                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.black.opacity(0.75))
                            Rectangle().fill(Color(red: 0.05, green: 0.38, blue: 0.92))
                                .frame(width: barGeo.size.width * mpRatio)
                            NsoOutlinedLabel(text: "MP \(acc.mp)/\(acc.max_mp)", size: 9, color: .white, monospaced: true)
                                .padding(.leading, 4)
                        }
                        .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 0.8))
                    }
                    .frame(height: 13)
                }

                HStack {
                    NsoOutlinedLabel(text: "\(acc.map_name) [\(acc.map_id)] · K\(acc.zone)", size: 10.5, color: NsoPalette.creamText)
                        .lineLimit(1)
                    Spacer()
                    NsoOutlinedLabel(text: "\(acc.yen) Yên · \(acc.xu) Xu", size: 10, color: NsoPalette.goldTitle, monospaced: true)
                        .lineLimit(1)
                }
            } else {
                Text(acc.status)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(acc.phase == "ERROR" ? Color(red: 1.0, green: 0.45, blue: 0.40) : NsoPalette.mutedCream)
                    .lineLimit(2)
            }

            // Row 4: 4 Authentic Cloud Action Buttons (`hd/btnl.png` & `hd/btnlf.png`)
            HStack(spacing: 5) {
                NsoCloudButton(
                    title: acc.isRunning ? "■ Dừng" : "▶ Chạy",
                    selected: false,
                    textColor: acc.isRunning ? .orange : NsoPalette.onlineGreen,
                    fontSize: 10.5,
                    height: 26,
                    expand: true
                ) {
                    if acc.isRunning {
                        bridge.stopAccount(acc.id)
                        onToast("Đã dừng \(acc.user)")
                    } else {
                        bridge.startAccount(acc.id)
                        onToast("Đang kết nối \(acc.user)...")
                    }
                }

                NsoCloudButton(
                    title: acc.auto ? "Auto: BẬT" : "Auto: TẮT",
                    selected: acc.auto,
                    fontSize: 10.5,
                    height: 26,
                    expand: true
                ) {
                    bridge.toggleAuto(acc.id)
                }

                NsoCloudButton(
                    title: "↻ RL",
                    selected: false,
                    textColor: NsoPalette.yellowInput,
                    fontSize: 10.5,
                    height: 26
                ) {
                    bridge.reloginAccount(acc.id)
                    onToast("Đang ReLogin sạch \(acc.user)...")
                }

                NsoCloudButton(
                    title: "Cài đặt",
                    selected: false,
                    fontSize: 10.5,
                    height: 26
                ) {
                    detailAccount = acc
                }

                NsoCloudButton(
                    title: "Vào Game",
                    selected: true,
                    fontSize: 10.5,
                    height: 26,
                    expand: true
                ) {
                    if !acc.isRunning {
                        bridge.startAccount(acc.id)
                    }
                    bridge.openViewer(accountId: acc.id)
                }
            }
        }
        .padding(8)
        .background(acc.selected ? NsoPalette.rowFocusFill : NsoPalette.rowFill)
        .overlay(
            Rectangle()
                .stroke(acc.selected ? NsoPalette.rowFocusBorder : NsoPalette.rowBorder, lineWidth: acc.selected ? 1.5 : 1)
        )
    }
}

// MARK: - Authentic Class_ff (`nso_2_login_scr.png`) Login / Add / Bulk Import Sheet

struct AddEditNickSheet: View {
    @ObservedObject var bridge: CoreBridge
    let editing: AccountItemModel?
    var initialTab: Int = 0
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
        let selectedServer = servers.first(where: { $0.id == serverId })

        ZStack {
            // Exact `real_2_login.png` Bright Animated Kojin Sky + Sun + Clouds + Mountains + Village + Hills!
            NsoScenicBackdrop(bgId: 0, scrollSpeed: 12.0, dimOpacity: 0.05)

            VStack(spacing: 8) {
                // Exact `real_2_login.png` Top Class_ff Header (`[Vạn Trần Idol]` centered + `2.5.1` right!)
                ZStack {
                    NsoPixelText(
                        text: "[Vạn Trần Idol]",
                        font: .tahoma7bBlue,
                        outline: .tahoma7Black,
                        scale: 1.15,
                        fallbackColor: .cyan
                    )
                    HStack {
                        Spacer()
                        NsoPixelText(
                            text: verIdx == 0 ? "1.8.8" : (verIdx == 1 ? "2.1.7" : "2.5.1"),
                            font: .tahoma7Grey,
                            outline: .tahoma7Black,
                            scale: 1.05,
                            fallbackColor: .white
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                ScrollView {
                    VStack(spacing: 10) {
                        // Official Ninja School Online Logo (`u/nso_logo.png`) right above the silver-cornered login box!
                        NsoLogoHeader(scale: 1.05)
                            .padding(.top, 2)

                        if editing == nil {
                            HStack(spacing: 8) {
                                NsoCloudButton(title: "Thêm 1 Nick", selected: tab == 0, fontSize: 11.5, height: 27, expand: true) {
                                    tab = 0
                                }
                                NsoCloudButton(title: "Nhập Hàng Loạt", selected: tab == 1, fontSize: 11.5, height: 27, expand: true) {
                                    tab = 1
                                }
                            }
                            .frame(maxWidth: 380)
                        }

                        // Exact Silver-Cornered Class_ff Login Panel (`hd/bd0.png` + `hd/bd1.png`)
                        NsoWoodPanel(titleBadge: editing != nil ? "Sửa Tài Khoản #\(editing!.id)" : nil, contentPadding: 12) {
                            if tab == 0 {
                                VStack(alignment: .leading, spacing: 8) {
                                    NsoRecessedInput(placeholder: "Tài khoản (Username)", text: $user)
                                    NsoRecessedSecureInput(
                                        placeholder: editing != nil ? "Mật khẩu mới (để trống = giữ cũ)" : "Mật khẩu (Password)",
                                        text: $pass
                                    )
                                    NsoRecessedInput(placeholder: "Tên nhân vật (để trống = tự chọn)", text: $charName)
                                    NsoRecessedInput(placeholder: "Nhóm PT (tùy chọn, VD: Nhóm 1)", text: $groupName)

                                    NsoSectionHeader(title: "Máy chủ & Giao thức")

                                    // Server Menu Picker styled as Cloud Row
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Máy chủ", size: 12, color: .white)
                                        Spacer()
                                        Menu {
                                            ForEach(servers) { s in
                                                Button("\(s.name) (\(s.host):\(s.port))") {
                                                    serverId = s.id
                                                }
                                            }
                                        } label: {
                                            NsoOutlinedLabel(
                                                text: "\(selectedServer?.name ?? "Kunai") ▾",
                                                size: 11.5,
                                                color: NsoPalette.yellowInput
                                            )
                                            .padding(.horizontal, 12)
                                            .frame(height: 24)
                                            .background(NsoCloudBg(selected: false))
                                        }
                                    }

                                    // Version Cloud Buttons
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Phiên bản", size: 12, color: .white)
                                        Spacer()
                                        HStack(spacing: 4) {
                                            NsoCloudButton(title: "1.8.8", selected: verIdx == 0, fontSize: 10.5, height: 23) { verIdx = 0 }
                                            NsoCloudButton(title: "2.1.7", selected: verIdx == 1, fontSize: 10.5, height: 23) { verIdx = 1 }
                                            NsoCloudButton(title: "2.5.1", selected: verIdx == 2, fontSize: 10.5, height: 23) { verIdx = 2 }
                                        }
                                    }

                                    // Proxy Menu Picker
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Proxy", size: 12, color: .white)
                                        Spacer()
                                        Menu {
                                            Button("Kết nối trực tiếp") { proxyId = 0 }
                                            ForEach(proxies) { p in
                                                Button("\(p.name) (\(p.kind_str))") { proxyId = p.id }
                                            }
                                        } label: {
                                            let pLabel = proxies.first(where: { $0.id == proxyId })?.name ?? "Trực tiếp"
                                            NsoOutlinedLabel(text: "\(pLabel) ▾", size: 11, color: .white)
                                                .padding(.horizontal, 10)
                                                .frame(height: 24)
                                                .background(NsoCloudBg(selected: false))
                                        }
                                    }

                                    if editing == nil {
                                        NsoEntryRow {
                                            NsoAmberSwitch(isOn: $startNow)
                                            NsoOutlinedLabel(text: "Kết nối vào Server ngay sau khi OK", size: 11.5, color: .white)
                                        }
                                    }
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Máy chủ", size: 12, color: .white)
                                        Spacer()
                                        Menu {
                                            ForEach(servers) { s in
                                                Button("\(s.name) (\(s.host))") { serverId = s.id }
                                            }
                                        } label: {
                                            NsoOutlinedLabel(text: "\(selectedServer?.name ?? "Kunai") ▾", size: 11.5, color: NsoPalette.yellowInput)
                                                .padding(.horizontal, 12)
                                                .frame(height: 24)
                                                .background(NsoCloudBg(selected: false))
                                        }
                                    }
                                    NsoSectionHeader(title: "Mỗi dòng 1 nick: user|pass hoặc user|pass|tenNV")
                                    TextEditor(text: $bulkText)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundColor(NsoPalette.yellowInput)
                                        .frame(minHeight: 135)
                                        .padding(6)
                                        .background(NsoPalette.inputWell)
                                        .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
                                }
                            }
                        }
                        .frame(maxWidth: 380)
                    }
                    .padding(.horizontal, 14)
                }

                // Exact Class_ff Bottom-Left & Bottom-Right Cloud Buttons (`Đóng` & `OK`)!
                HStack {
                    NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 30) {
                        dismiss()
                    }
                    Spacer()
                    NsoCloudButton(
                        title: tab == 0 ? "OK" : "Nhập Danh Sách",
                        selected: true,
                        fontSize: 12.5,
                        height: 30
                    ) {
                        if tab == 0 {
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
                                onSaved(startNow ? "Đang đăng nhập \(u)..." : "Đã lưu \(u)")
                            }
                            dismiss()
                        } else {
                            let raw = bulkText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !raw.isEmpty else { return }
                            let n = bridge.bulkImport(raw, serverId: serverId, verIdx: UInt8(verIdx))
                            onSaved("Đã nhập \(n) tài khoản!")
                            dismiss()
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            tab = initialTab
            if let ed = editing {
                tab = 0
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

// MARK: - Per-Nick ZModForm Setup Sheet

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

        ZStack {
            NsoScenicBackdrop(bgId: 0, scrollSpeed: 8.0, dimOpacity: 0.28)

            VStack(spacing: 8) {
                NsoWoodPanel(titleBadge: acc != nil ? "Cài Đặt · \(acc!.user)" : "Cài Đặt Nick", contentPadding: 10) {
                    if let a = acc {
                        VStack(spacing: 8) {
                            ScrollView {
                                VStack(spacing: 5) {
                                    NsoSectionHeader(title: "Trạng thái phiên kết nối")
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "\(a.server_name) (v\(a.ver)) · \(a.proxy_name)", size: 11.5, color: NsoPalette.creamText)
                                        Spacer()
                                        NsoOutlinedLabel(text: a.ping >= 0 ? "\(a.ping)ms" : "—", size: 11, color: NsoPalette.yellowInput, monospaced: true)
                                    }
                                    NsoEntryRow {
                                        Text(a.status)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(a.phase == "IN_GAME" ? NsoPalette.onlineGreen : NsoPalette.yellowInput)
                                    }

                                    HStack(spacing: 6) {
                                        NsoCloudButton(
                                            title: a.isRunning ? "■ Dừng Kết Nối" : "▶ Kết Nối Ngay",
                                            selected: false,
                                            textColor: a.isRunning ? .orange : NsoPalette.onlineGreen,
                                            fontSize: 11.5,
                                            height: 28,
                                            expand: true
                                        ) {
                                            if a.isRunning { bridge.stopAccount(a.id) } else { bridge.startAccount(a.id) }
                                        }
                                        NsoCloudButton(title: "Vào Màn Game", selected: true, fontSize: 11.5, height: 28, expand: true) {
                                            dismiss()
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                                bridge.openViewer(accountId: a.id)
                                            }
                                        }
                                    }

                                    NsoSectionHeader(title: "Cấu hình Auto riêng (ZTrainSetup)")

                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Map train", size: 12, color: .white)
                                        Spacer()
                                        NsoCloudButton(title: "\(localCfg.map_id) · \(NsoMapEntry.shortName(localCfg.map_id)) >", selected: false, fontSize: 11, height: 24) {
                                            showMapPicker = true
                                        }
                                    }
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Khu train", size: 12, color: .white)
                                        Spacer()
                                        HStack(spacing: 5) {
                                            NsoCloudButton(title: "-", fontSize: 12, height: 23) { localCfg.zone_id = max(0, localCfg.zone_id - 1) }
                                            NsoOutlinedLabel(text: localCfg.zone_id == 0 ? "Tự do" : "Khu \(localCfg.zone_id)", size: 11.5, color: NsoPalette.yellowInput, monospaced: true)
                                                .frame(minWidth: 52)
                                            NsoCloudButton(title: "+", fontSize: 12, height: 23) { localCfg.zone_id = min(29, localCfg.zone_id + 1) }
                                        }
                                    }
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Bơm HP < \(localCfg.hp_min)%", size: 12, color: .white)
                                        Spacer()
                                        HStack(spacing: 4) {
                                            NsoCloudButton(title: "-5%", fontSize: 10.5, height: 23) { localCfg.hp_min = max(5, localCfg.hp_min - 5) }
                                            NsoCloudButton(title: "+5%", fontSize: 10.5, height: 23) { localCfg.hp_min = min(95, localCfg.hp_min + 5) }
                                        }
                                    }
                                    NsoEntryRow {
                                        NsoOutlinedLabel(text: "Bơm MP < \(localCfg.mp_min)%", size: 12, color: .white)
                                        Spacer()
                                        HStack(spacing: 4) {
                                            NsoCloudButton(title: "-5%", fontSize: 10.5, height: 23) { localCfg.mp_min = max(5, localCfg.mp_min - 5) }
                                            NsoCloudButton(title: "+5%", fontSize: 10.5, height: 23) { localCfg.mp_min = min(95, localCfg.mp_min + 5) }
                                        }
                                    }

                                    nsoFlagRow("Tự tàn sát quái", bit: 0)
                                    nsoFlagRow("Tự bơm HP / MP", bit: 1)
                                    nsoFlagRow("Goback quay lại khi chết", bit: 2)
                                    nsoFlagRow("Tự nhặt vật phẩm", bit: 3)
                                    nsoFlagRow("Quạt tự chia lượt Buff", bit: 6)
                                    nsoFlagRow("Tự kết nối lại (Reconnect)", bit: 12)

                                    NsoSectionHeader(title: "Tài khoản")
                                    HStack(spacing: 6) {
                                        NsoCloudButton(title: "Sửa TK / Server / Proxy", selected: false, fontSize: 11, height: 27, expand: true) {
                                            showEditSheet = true
                                        }
                                        NsoCloudButton(title: "Xóa TK", selected: false, textColor: Color(red: 1.0, green: 0.45, blue: 0.40), fontSize: 11, height: 27) {
                                            bridge.deleteAccount(a.id)
                                            onToast("Đã xóa \(a.user)")
                                            dismiss()
                                        }
                                    }
                                }
                            }

                            // ZModForm 2-Button Footer (`Lưu cấu hình` | `Đóng`)
                            HStack(spacing: 8) {
                                NsoCloudButton(title: "Lưu Cấu Hình", selected: true, fontSize: 12, height: 30, expand: true) {
                                    bridge.saveAccountConfig(id: a.id, cfg: localCfg)
                                    onToast("Đã lưu cấu hình cho \(a.user)")
                                    dismiss()
                                }
                                NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 30, expand: true) {
                                    dismiss()
                                }
                            }
                        }
                    }
                }
                .padding(8)
            }
        }
        .preferredColorScheme(.dark)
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

    private func nsoFlagRow(_ label: String, bit: Int) -> some View {
        NsoEntryRow {
            NsoAmberSwitch(isOn: Binding(
                get: { localCfg.hasFlag(bit) },
                set: { localCfg.setFlag(bit, $0) }
            ))
            NsoOutlinedLabel(text: label, size: 12, color: .white)
            Spacer()
        }
    }
}
