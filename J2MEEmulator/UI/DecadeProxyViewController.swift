//
//  DecadeProxyViewController.swift
//  J2MEEmulator
//
//  NST-aligned ProxyMenu UI (`J2me.Host.ProxyMenu` / `J2me.Host.ProxyStore`):
//  - Segment 0 ("Danh Sách Proxy"): Thêm, Sửa, Import hàng loạt (SOCKS5/HTTP), Test kết nối (10s DNS / 12s Connect), Xóa (chặn xóa nếu đang gán)
//  - Segment 1 ("Gán Proxy"): Gán mặc định theo từng Ô (1..100) + gán riêng theo từng Tab bên trong Ô
//  - Broken config fail-closed banner with "Xóa cấu hình hỏng" (`resetBroken()`)
//  - Prompt "Socket đang mở vẫn giữ đường cũ. Ngắt chúng để game tự kết nối lại ngay?" when updating running slot routes
//

import UIKit

class DecadeProxyViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let segmentedControl = UISegmentedControl(items: ["Danh sách proxy", "Gán proxy"])
    private let brokenBanner = UIView()
    private let brokenLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    private var selectedProxyId: Int? = nil
    private weak var headerSelectorBtn: UIButton?
    private var bannerHeightConstraint: NSLayoutConstraint?

    var initialSegmentIndex: Int = 0

    private var proxies: [ProxyItem] {
        return DecadeProxyManager.shared.proxies
    }

    private var independentSessions: [(slot: Int, appName: String, jarPath: String?, tabs: [MidletTab])] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        title = "Proxy"
        view.backgroundColor = UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)

        setupNavBar()
        setupUI()
        loadData()

        if initialSegmentIndex > 0 {
            segmentedControl.selectedSegmentIndex = initialSegmentIndex
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadData()
        tableView.reloadData()
    }

    private func loadData() {
        DecadeProxyManager.shared.loadProxies()

        let isBroken = DecadeProxyManager.shared.loadFailed
        brokenBanner.isHidden = !isBroken
        bannerHeightConstraint?.isActive = !isBroken
        if isBroken {
            brokenLabel.text = "Cấu hình proxy bị hỏng\nKhông đọc được cấu hình proxy nên mọi kết nối của game đang bị chặn để không lộ IP thật."
        }

        if selectedProxyId == nil, let first = proxies.first {
            selectedProxyId = first.id
        } else if let sid = selectedProxyId, DecadeProxyManager.shared.findById(sid) == nil {
            selectedProxyId = proxies.first?.id
        }

        independentSessions.removeAll()
        if let gvc = activeGameViewController, !gvc.tabSessions.isEmpty {
            for session in gvc.tabSessions {
                let tabs = MidletTabs.read(from: session.jarPath, appName: session.appName)
                independentSessions.append((slot: session.slotIndex, appName: session.appName, jarPath: session.jarPath, tabs: tabs))
            }
        }
    }

    private func setupNavBar() {
        let navBarAppearance = UINavigationBarAppearance()
        navBarAppearance.configureWithOpaqueBackground()
        navBarAppearance.backgroundColor = UIColor(red: 0.12, green: 0.15, blue: 0.20, alpha: 1.0)
        navBarAppearance.titleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 18, weight: .bold)]
        navigationController?.navigationBar.standardAppearance = navBarAppearance
        navigationController?.navigationBar.scrollEdgeAppearance = navBarAppearance
        navigationController?.navigationBar.tintColor = .white

        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Đóng", style: .plain, target: self, action: #selector(closeTapped))

        let addBtn = UIBarButtonItem(image: UIImage(systemName: "plus"), style: .plain, target: self, action: #selector(addProxyTapped))
        let importBtn = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.down"), style: .plain, target: self, action: #selector(bulkImportTapped))
        navigationItem.rightBarButtonItems = [addBtn, importBtn]
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    private func setupUI() {
        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.backgroundColor = UIColor(red: 0.18, green: 0.22, blue: 0.28, alpha: 1.0)
        segmentedControl.selectedSegmentTintColor = UIColor(red: 0.18, green: 0.50, blue: 0.95, alpha: 1.0)
        segmentedControl.setTitleTextAttributes([
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 14, weight: .bold)
        ], for: .selected)
        segmentedControl.setTitleTextAttributes([
            .foregroundColor: UIColor(red: 0.85, green: 0.88, blue: 0.95, alpha: 1.0),
            .font: UIFont.systemFont(ofSize: 14, weight: .semibold)
        ], for: .normal)
        segmentedControl.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(segmentedControl)

        // Broken config warning banner (fail-closed recovery)
        brokenBanner.backgroundColor = UIColor(red: 0.45, green: 0.10, blue: 0.12, alpha: 1.0)
        brokenBanner.layer.cornerRadius = 10
        brokenBanner.layer.borderWidth = 1
        brokenBanner.layer.borderColor = UIColor(red: 0.90, green: 0.30, blue: 0.30, alpha: 0.9).cgColor
        brokenBanner.translatesAutoresizingMaskIntoConstraints = false
        brokenBanner.isHidden = true
        view.addSubview(brokenBanner)

        brokenLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        brokenLabel.textColor = .white
        brokenLabel.numberOfLines = 0
        brokenLabel.translatesAutoresizingMaskIntoConstraints = false
        brokenBanner.addSubview(brokenLabel)

        let resetBtn = UIButton(type: .system)
        resetBtn.setTitle("Xóa cấu hình hỏng", for: .normal)
        resetBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        resetBtn.setTitleColor(.white, for: .normal)
        resetBtn.backgroundColor = UIColor(red: 0.78, green: 0.18, blue: 0.18, alpha: 1.0)
        resetBtn.layer.cornerRadius = 8
        resetBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        resetBtn.addTarget(self, action: #selector(resetBrokenTapped), for: .touchUpInside)
        resetBtn.translatesAutoresizingMaskIntoConstraints = false
        brokenBanner.addSubview(resetBtn)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)
        tableView.separatorColor = UIColor(red: 0.22, green: 0.26, blue: 0.35, alpha: 1.0)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ProxyCell")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "RouteCell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        let zeroH = brokenBanner.heightAnchor.constraint(equalToConstant: 0)
        zeroH.priority = .required
        self.bannerHeightConstraint = zeroH

        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            segmentedControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            segmentedControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            segmentedControl.heightAnchor.constraint(equalToConstant: 36),

            brokenBanner.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 8),
            brokenBanner.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            brokenBanner.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            brokenLabel.topAnchor.constraint(equalTo: brokenBanner.topAnchor, constant: 10),
            brokenLabel.leadingAnchor.constraint(equalTo: brokenBanner.leadingAnchor, constant: 12),
            brokenLabel.trailingAnchor.constraint(equalTo: brokenBanner.trailingAnchor, constant: -12),

            resetBtn.topAnchor.constraint(equalTo: brokenLabel.bottomAnchor, constant: 8),
            resetBtn.leadingAnchor.constraint(equalTo: brokenBanner.leadingAnchor, constant: 12),
            resetBtn.bottomAnchor.constraint(equalTo: brokenBanner.bottomAnchor, constant: -10),

            tableView.topAnchor.constraint(equalTo: brokenBanner.bottomAnchor, constant: 6),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    @objc private func segmentChanged() {
        tableView.reloadData()
    }

    @objc private func resetBrokenTapped() {
        let confirm = UIAlertController(
            title: "Xóa cấu hình hỏng?",
            message: "Mọi proxy và mọi gán cũ sẽ mất. Sau khi xóa, các ô đi mạng trực tiếp cho tới khi gán lại proxy. File hỏng được cất lại để kiểm tra.",
            preferredStyle: .alert
        )
        confirm.addAction(UIAlertAction(title: "Xóa cấu hình hỏng", style: .destructive) { [weak self] _ in
            DecadeProxyManager.shared.resetBroken()
            self?.loadData()
            self?.tableView.reloadData()
            self?.showToast("Đã xóa cấu hình hỏng, hãy gán lại proxy")
        })
        confirm.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        present(confirm, animated: true)
    }

    // MARK: - Proxy CRUD

    @objc private func addProxyTapped() {
        if DecadeProxyManager.shared.loadFailed {
            showSimpleAlert(title: "Cấu hình proxy bị hỏng", message: "Cấu hình proxy đang hỏng nên chưa lưu được. Chọn \"Xóa cấu hình hỏng\" rồi gán lại.")
            return
        }
        presentProxyEditor(existing: nil)
    }

    private func presentProxyEditor(existing: ProxyItem?) {
        let titleText = existing == nil ? "Thêm proxy" : "Sửa proxy"
        let alert = UIAlertController(title: titleText, message: "Nhập thông tin máy chủ proxy:", preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "Host / IP"
            tf.text = existing?.host
        }
        alert.addTextField { tf in
            tf.placeholder = "Port (vd: 1080 / 8080)"
            tf.keyboardType = .numberPad
            if let port = existing?.port { tf.text = "\(port)" }
        }
        alert.addTextField { tf in
            tf.placeholder = "Tài khoản (tùy chọn)"
            tf.text = existing?.user
        }
        alert.addTextField { tf in
            tf.placeholder = "Mật khẩu (tùy chọn)"
            tf.isSecureTextEntry = true
            tf.text = existing?.pass
        }

        alert.addAction(UIAlertAction(title: "Lưu SOCKS5", style: .default) { [weak self, weak alert] _ in
            self?.handleSaveProxy(alert: alert, type: "socks5", existing: existing)
        })
        alert.addAction(UIAlertAction(title: "Lưu HTTP", style: .default) { [weak self, weak alert] _ in
            self?.handleSaveProxy(alert: alert, type: "http", existing: existing)
        })
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        present(alert, animated: true)
    }

    private func handleSaveProxy(alert: UIAlertController?, type: String, existing: ProxyItem?) {
        guard let fields = alert?.textFields else { return }
        let host = fields[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let port = Int(fields[1].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        guard !host.isEmpty, port > 0, port <= 65535 else {
            showSimpleAlert(title: "Lỗi", message: "Host/port proxy không hợp lệ")
            return
        }
        let user = fields[2].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pass = fields[3].text ?? ""

        if var edited = existing {
            edited.type = type
            edited.host = host
            edited.port = port
            edited.user = user
            edited.pass = pass
            edited.label = "\(host):\(port)"
            DecadeProxyManager.shared.updateProxy(edited)
            selectedProxyId = edited.id
        } else if let added = DecadeProxyManager.shared.addProxy(type: type, host: host, port: port, user: user, pass: pass) {
            selectedProxyId = added.id
        }
        loadData()
        tableView.reloadData()
    }

    @objc private func bulkImportTapped() {
        if DecadeProxyManager.shared.loadFailed {
            showSimpleAlert(title: "Cấu hình proxy bị hỏng", message: "Cấu hình proxy đang hỏng nên chưa lưu được. Chọn \"Xóa cấu hình hỏng\" rồi gán lại.")
            return
        }
        let alert = UIAlertController(
            title: "Import proxy",
            message: "Mỗi dòng 1 proxy:\nip:port hoặc ip:port:user:pass",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "Dán danh sách proxy vào đây..."
        }
        alert.addAction(UIAlertAction(title: "Import SOCKS5", style: .default) { [weak self, weak alert] _ in
            guard let text = alert?.textFields?.first?.text, !text.isEmpty else { return }
            let count = DecadeProxyManager.shared.importProxies(text: text, defaultType: "socks5")
            self?.loadData()
            self?.tableView.reloadData()
            self?.showToast(count > 0 ? "Đã nhập \(count) proxy SOCKS5" : "Không có dòng hợp lệ")
        })
        alert.addAction(UIAlertAction(title: "Import HTTP", style: .default) { [weak self, weak alert] _ in
            guard let text = alert?.textFields?.first?.text, !text.isEmpty else { return }
            let count = DecadeProxyManager.shared.importProxies(text: text, defaultType: "http")
            self?.loadData()
            self?.tableView.reloadData()
            self?.showToast(count > 0 ? "Đã nhập \(count) proxy HTTP" : "Không có dòng hợp lệ")
        })
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - Assignment Header

    private func updateTabAssignmentHeader() {
        guard let btn = headerSelectorBtn else { return }
        if let sid = selectedProxyId, let p = DecadeProxyManager.shared.findById(sid) {
            btn.setTitle("⚡ \(p.displayTitle) (\(p.type.uppercased()))  ▼", for: .normal)
        } else {
            btn.setTitle("🚫 Mặc định - không proxy  ▼", for: .normal)
        }
    }

    private func makeTabAssignmentHeaderView() -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 92))
        container.backgroundColor = .clear

        let card = UIView()
        card.backgroundColor = UIColor(red: 0.16, green: 0.19, blue: 0.26, alpha: 1.0)
        card.layer.cornerRadius = 12
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(red: 0.28, green: 0.35, blue: 0.46, alpha: 1.0).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(card)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        let titleLabel = UILabel()
        titleLabel.text = "Chọn proxy để gán theo ô hoặc riêng từng tab:"
        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = UIColor(red: 0.90, green: 0.94, blue: 1.0, alpha: 1.0)
        stack.addArrangedSubview(titleLabel)

        let selectorBtn = UIButton(type: .system)
        selectorBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        selectorBtn.contentHorizontalAlignment = .left
        selectorBtn.backgroundColor = UIColor(red: 0.12, green: 0.22, blue: 0.38, alpha: 1.0)
        selectorBtn.layer.cornerRadius = 8
        selectorBtn.layer.borderWidth = 1
        selectorBtn.layer.borderColor = UIColor(red: 0.30, green: 0.55, blue: 0.95, alpha: 0.7).cgColor
        selectorBtn.setTitleColor(.white, for: .normal)
        selectorBtn.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        selectorBtn.addTarget(self, action: #selector(showProxyPickerDropdown), for: .touchUpInside)
        self.headerSelectorBtn = selectorBtn
        updateTabAssignmentHeader()
        stack.addArrangedSubview(selectorBtn)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            card.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            card.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),

            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
        ])

        return container
    }

    @objc private func showProxyPickerDropdown() {
        let sheet = UIAlertController(
            title: "Chọn Proxy",
            message: "Chọn proxy rồi chạm vào Ô mặc định hoặc Tab con bên dưới để gán:",
            preferredStyle: .actionSheet
        )

        for p in proxies {
            let isCurrent = (p.id == selectedProxyId)
            let mark = isCurrent ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(mark)⚡ \(p.displayTitle) (\(p.type.uppercased()))", style: .default) { [weak self] _ in
                self?.selectedProxyId = p.id
                self?.updateTabAssignmentHeader()
                self?.tableView.reloadData()
            })
        }

        let isDirect = (selectedProxyId == nil)
        sheet.addAction(UIAlertAction(title: "\(isDirect ? "✓ " : "")🚫 Mặc định - không proxy", style: .destructive) { [weak self] _ in
            self?.selectedProxyId = nil
            self?.updateTabAssignmentHeader()
            self?.tableView.reloadData()
        })

        sheet.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = headerSelectorBtn ?? view
            popover.sourceRect = (headerSelectorBtn ?? view).bounds
        }
        present(sheet, animated: true)
    }

    // MARK: - TableView DataSource & Delegate

    func numberOfSections(in tableView: UITableView) -> Int {
        if segmentedControl.selectedSegmentIndex == 0 {
            tableView.tableHeaderView = nil
            return 1
        } else {
            tableView.tableHeaderView = makeTabAssignmentHeaderView()
            return max(1, independentSessions.count)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if segmentedControl.selectedSegmentIndex == 0 {
            return proxies.count
        }
        if independentSessions.isEmpty {
            return 0
        }
        guard section < independentSessions.count else { return 0 }
        // Row 0 = Screen default proxy ("Proxy mặc định — Ô X"), Rows 1..N = Individual tab overrides
        return 1 + independentSessions[section].tabs.count
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let titleText: String
        if segmentedControl.selectedSegmentIndex == 0 {
            titleText = proxies.isEmpty
                ? "CHƯA CÓ PROXY (Bấm + hoặc Import)"
                : "DANH SÁCH PROXY (\(proxies.count))"
        } else if independentSessions.isEmpty {
            titleText = "CHƯA CÓ Ô NÀO ĐANG CHẠY GAME"
        } else {
            guard section < independentSessions.count else { return nil }
            let s = independentSessions[section]
            titleText = "Ô \(s.slot + 1): \(s.appName) (\(s.tabs.count) tab)"
        }

        let container = UIView()
        let label = UILabel()
        label.text = titleText
        label.font = .systemFont(ofSize: 13, weight: .bold)
        label.textColor = UIColor(red: 0.45, green: 0.75, blue: 1.0, alpha: 1.0)
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])
        return container
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 34
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if segmentedControl.selectedSegmentIndex == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "ProxyCell", for: indexPath)
            cell.backgroundColor = UIColor(red: 0.16, green: 0.19, blue: 0.26, alpha: 1.0)
            let item = proxies[indexPath.row]
            let inUse = DecadeProxyManager.shared.routeCount(for: item.id)

            var config = cell.defaultContentConfiguration()
            config.text = item.displayTitle
            config.textProperties.color = .white
            config.textProperties.font = .systemFont(ofSize: 16, weight: .semibold)
            config.secondaryText = inUse > 0 ? "\(item.displaySubtitle) • Đang gán: \(inUse) ô/tab" : item.displaySubtitle
            config.secondaryTextProperties.font = .systemFont(ofSize: 12, weight: .medium)
            config.secondaryTextProperties.color = UIColor(red: 0.82, green: 0.86, blue: 0.95, alpha: 1.0)
            config.image = UIImage(systemName: item.isSocks5 ? "lock.shield.fill" : "network")
            config.imageProperties.tintColor = item.isSocks5
                ? UIColor(red: 0.35, green: 0.70, blue: 1.0, alpha: 1.0)
                : UIColor(red: 0.30, green: 0.88, blue: 0.50, alpha: 1.0)

            cell.contentConfiguration = config
            cell.accessoryType = .detailDisclosureButton
            cell.tintColor = UIColor(red: 0.45, green: 0.75, blue: 1.0, alpha: 1.0)
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: "RouteCell", for: indexPath)
        cell.backgroundColor = UIColor(red: 0.16, green: 0.19, blue: 0.26, alpha: 1.0)
        let session = independentSessions[indexPath.section]
        let slotIndex = session.slot

        if indexPath.row == 0 {
            // Screen-wide default proxy row
            let assignedId = DecadeProxyManager.shared.proxyIdForScreen(appId: session.appName, slot: slotIndex)
            let assignedProxy = assignedId.flatMap { DecadeProxyManager.shared.findById($0) }
            let isMissing = (assignedId != nil && assignedProxy == nil)

            var config = cell.defaultContentConfiguration()
            config.text = "Proxy mặc định — Ô \(slotIndex + 1)"
            config.textProperties.color = .white
            config.textProperties.font = .systemFont(ofSize: 15, weight: .bold)

            if isMissing {
                config.secondaryText = "⛔ CHẶN MẠNG (Proxy #\(assignedId!) đã mất/hỏng)"
                config.secondaryTextProperties.color = UIColor(red: 1.0, green: 0.35, blue: 0.35, alpha: 1.0)
            } else if let p = assignedProxy {
                config.secondaryText = "⚡ Đã gán cho ô này: \(p.displayTitle) (\(p.type.uppercased()))"
                config.secondaryTextProperties.color = UIColor(red: 0.35, green: 0.90, blue: 0.55, alpha: 1.0)
            } else {
                config.secondaryText = "🌐 Ô này dùng mạng trực tiếp"
                config.secondaryTextProperties.color = UIColor(red: 0.75, green: 0.82, blue: 0.92, alpha: 1.0)
            }
            config.secondaryTextProperties.font = .systemFont(ofSize: 12, weight: .medium)

            let matches = (selectedProxyId != nil && assignedId == selectedProxyId) || (selectedProxyId == nil && assignedId == nil)
            config.image = UIImage(systemName: matches ? "checkmark.circle.fill" : "circle")
            config.imageProperties.tintColor = matches
                ? UIColor(red: 0.25, green: 0.65, blue: 1.0, alpha: 1.0)
                : UIColor(white: 0.60, alpha: 1.0)

            cell.contentConfiguration = config
            cell.accessoryType = .none
            return cell
        }

        // Individual Tab row
        let tab = session.tabs[indexPath.row - 1]
        let assignedId = DecadeProxyManager.shared.proxyIdForTab(appId: session.appName, slot: slotIndex, tabPrefix: tab.prefix)
        let assignedProxy = assignedId.flatMap { DecadeProxyManager.shared.findById($0) }
        let isMissing = (assignedId != nil && assignedProxy == nil)

        var config = cell.defaultContentConfiguration()
        config.text = "Tab \(tab.name)  (\(tab.prefix))"
        config.textProperties.color = .white
        config.textProperties.font = .systemFont(ofSize: 14, weight: .semibold)

        if isMissing {
            config.secondaryText = "⛔ CHẶN MẠNG (Proxy #\(assignedId!) không còn)"
            config.secondaryTextProperties.color = UIColor(red: 1.0, green: 0.35, blue: 0.35, alpha: 1.0)
        } else if let p = assignedProxy {
            config.secondaryText = "⚡ Proxy riêng: \(p.displayTitle) (\(p.type.uppercased()))"
            config.secondaryTextProperties.color = UIColor(red: 0.35, green: 0.90, blue: 0.55, alpha: 1.0)
        } else {
            config.secondaryText = "↳ Dùng proxy mặc định của Ô \(slotIndex + 1)"
            config.secondaryTextProperties.color = UIColor(white: 0.72, alpha: 1.0)
        }
        config.secondaryTextProperties.font = .systemFont(ofSize: 12, weight: .medium)

        let matches = (selectedProxyId != nil && assignedId == selectedProxyId) || (selectedProxyId == nil && assignedId == nil)
        config.image = UIImage(systemName: matches ? "checkmark.circle.fill" : "circle")
        config.imageProperties.tintColor = matches
            ? UIColor(red: 0.25, green: 0.65, blue: 1.0, alpha: 1.0)
            : UIColor(white: 0.60, alpha: 1.0)

        cell.contentConfiguration = config
        cell.accessoryType = .none
        return cell
    }

    func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        guard segmentedControl.selectedSegmentIndex == 0, indexPath.row < proxies.count else { return }
        let item = proxies[indexPath.row]
        let sheet = UIAlertController(title: item.displayTitle, message: item.displaySubtitle, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Kiểm tra kết nối (Test)", style: .default) { [weak self] _ in
            self?.showTestingIndicator(for: item)
        })
        sheet.addAction(UIAlertAction(title: "Sửa proxy", style: .default) { [weak self] _ in
            self?.presentProxyEditor(existing: item)
        })
        sheet.addAction(UIAlertAction(title: "Xóa", style: .destructive) { [weak self] _ in
            self?.attemptDeleteProxy(item)
        })
        sheet.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        if let pop = sheet.popoverPresentationController, let cell = tableView.cellForRow(at: indexPath) {
            pop.sourceView = cell
            pop.sourceRect = cell.bounds
        }
        present(sheet, animated: true)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        if segmentedControl.selectedSegmentIndex == 0 {
            guard indexPath.row < proxies.count else { return }
            showTestingIndicator(for: proxies[indexPath.row])
            return
        }

        guard indexPath.section < independentSessions.count else { return }
        let session = independentSessions[indexPath.section]
        let slotIndex = session.slot

        if indexPath.row == 0 {
            let curId = DecadeProxyManager.shared.proxyIdForScreen(appId: session.appName, slot: slotIndex)
            let targetId = (curId == selectedProxyId && selectedProxyId != nil) ? nil : selectedProxyId
            DecadeProxyManager.shared.assignScreen(appId: session.appName, slot: slotIndex, proxyId: targetId)
        } else {
            let tab = session.tabs[indexPath.row - 1]
            let curId = DecadeProxyManager.shared.proxyIdForTab(appId: session.appName, slot: slotIndex, tabPrefix: tab.prefix)
            let targetId = (curId == selectedProxyId && selectedProxyId != nil) ? nil : selectedProxyId
            DecadeProxyManager.shared.assignTab(appId: session.appName, slot: slotIndex, tabPrefix: tab.prefix, proxyId: targetId)
        }

        tableView.reloadRows(at: [indexPath], with: .none)
        promptReconnectSocketsIfNeeded(slot: slotIndex)
    }

    private func promptReconnectSocketsIfNeeded(slot: Int) {
        let ask = UIAlertController(
            title: "Áp dụng proxy mới",
            message: "Socket đang mở vẫn giữ đường cũ. Ngắt chúng để game tự kết nối lại ngay?",
            preferredStyle: .alert
        )
        ask.addAction(UIAlertAction(title: "Ngắt kết nối ngay", style: .destructive) { _ in
            DecadeProxyManager.shared.disconnectActiveSockets(for: slot)
        })
        ask.addAction(UIAlertAction(title: "Để sau", style: .cancel))
        present(ask, animated: true)
    }

    // MARK: - Testing Proxy Latency

    private func showTestingIndicator(for item: ProxyItem) {
        let alert = UIAlertController(title: "Đang kiểm tra...", message: "Đang thử kết nối qua \(item.displayTitle)...", preferredStyle: .alert)
        present(alert, animated: true)

        DecadeProxyManager.shared.testProxy(item: item) { [weak self, weak alert] success, latencyMs, error in
            alert?.dismiss(animated: true) {
                self?.tableView.reloadData()
                let title = success ? "Proxy hoạt động" : "Proxy lỗi"
                let msg = success ? "Độ trễ: \(latencyMs ?? 0) ms" : (error ?? "Không thể kết nối tới proxy")
                self?.showSimpleAlert(title: title, message: msg)
            }
        }
    }

    // MARK: - Delete Proxy (Fail-closed protection matching NST)

    private func attemptDeleteProxy(_ item: ProxyItem) {
        let inUse = DecadeProxyManager.shared.routeCount(for: item.id)
        if inUse > 0 {
            showSimpleAlert(
                title: "Proxy đang được gán",
                message: "Proxy đang được gán cho \(inUse) ô/tab. Vào \"Gán proxy\" bỏ gán trước rồi mới xóa được."
            )
            return
        }
        let confirm = UIAlertController(
            title: "Xóa proxy?",
            message: "Xóa \(item.displayTitle)?",
            preferredStyle: .alert
        )
        confirm.addAction(UIAlertAction(title: "Xóa", style: .destructive) { [weak self] _ in
            if DecadeProxyManager.shared.deleteProxy(id: item.id) {
                self?.loadData()
                self?.tableView.reloadData()
            }
        })
        confirm.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        present(confirm, animated: true)
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if segmentedControl.selectedSegmentIndex == 0 && editingStyle == .delete && indexPath.row < proxies.count {
            attemptDeleteProxy(proxies[indexPath.row])
        }
    }

    private func showToast(_ message: String) {
        let toast = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        present(toast, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            toast.dismiss(animated: true)
        }
    }

    private func showSimpleAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
