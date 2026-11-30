//
//  Treo247View.swift
//  J2MEEmulator
//
//  "Treo 24/7" panel matching the reference screenshot:
//  - Top toggle bar for Treo 24/24 + Dọn RAM
//  - Per-tab card with:
//    * Left: live screenshot + top-left "Đang Ngủ" / "Đang Chạy" pill + bottom-right "#<slot>" green pill
//    * Right: "Tab #<slot>", "⋮" menu button, "<AppName> • W×H", CPU % card + green bar, RAM MB card
//      (No "Hết Hạn" section, per user request)
//    * Bottom: "Mở Màn Hình" (green), "Tắt" (soft orange), "Khởi Động Lại" (soft purple)
//

import UIKit

final class Treo247View: UIView {

    var onOpenTab: ((Int) -> Void)?
    var onCloseTab: ((Int) -> Void)?
    var onRestartTab: ((Int) -> Void)?
    var onMoreMenuForTab: ((Int, UIView) -> Void)?
    var onCleanRam: (() -> Void)?

    private let topBar = UIView()
    private let treoSwitch = UISwitch()
    private let treoStatusLabel = UILabel()
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let emptyCard = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = UIColor(red: 0.969, green: 0.973, blue: 0.980, alpha: 1.0) // #F7F8FA

        topBar.backgroundColor = .white
        topBar.layer.cornerRadius = 14
        topBar.layer.borderWidth = 1
        topBar.layer.borderColor = UIColor(red: 0.898, green: 0.906, blue: 0.922, alpha: 1.0).cgColor
        topBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topBar)

        let cloudIcon = UIImageView(image: UIImage(systemName: "cloud.fill"))
        cloudIcon.tintColor = UIColor(red: 0.055, green: 0.647, blue: 0.914, alpha: 1.0)
        cloudIcon.contentMode = .scaleAspectFit
        cloudIcon.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(cloudIcon)

        let titleLbl = UILabel()
        titleLbl.text = "Treo 24/7"
        titleLbl.font = .systemFont(ofSize: 15, weight: .bold)
        titleLbl.textColor = UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)

        treoStatusLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        treoStatusLabel.textColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)

        let titleStack = UIStackView(arrangedSubviews: [titleLbl, treoStatusLabel])
        titleStack.axis = .vertical
        titleStack.spacing = 1
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(titleStack)

        let ramBtn = UIButton(type: .system)
        ramBtn.setTitle("Dọn RAM", for: .normal)
        ramBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        ramBtn.setTitleColor(UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1.0), for: .normal)
        ramBtn.backgroundColor = UIColor(red: 0.929, green: 0.914, blue: 0.996, alpha: 1.0)
        ramBtn.layer.cornerRadius = 13
        ramBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        ramBtn.addTarget(self, action: #selector(cleanRamTapped), for: .touchUpInside)
        ramBtn.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(ramBtn)

        treoSwitch.onTintColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)
        treoSwitch.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
        treoSwitch.addTarget(self, action: #selector(treoSwitchChanged), for: .valueChanged)
        treoSwitch.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(treoSwitch)

        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.alignment = .fill
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        emptyCard.backgroundColor = .white
        emptyCard.layer.cornerRadius = 16
        emptyCard.layer.borderWidth = 1
        emptyCard.layer.borderColor = UIColor(red: 0.898, green: 0.906, blue: 0.922, alpha: 1.0).cgColor
        emptyCard.isHidden = true
        emptyCard.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyCard)

        let emptyLabel = UILabel()
        emptyLabel.text = "Chưa có tab game nào đang chạy\nMở game từ Kho Game để theo dõi CPU / RAM & Treo 24/7"
        emptyLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        emptyLabel.textColor = UIColor(red: 0.420, green: 0.447, blue: 0.502, alpha: 1.0)
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyCard.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 6),
            topBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            topBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            topBar.heightAnchor.constraint(equalToConstant: 50),

            cloudIcon.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            cloudIcon.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            cloudIcon.widthAnchor.constraint(equalToConstant: 24),
            cloudIcon.heightAnchor.constraint(equalToConstant: 24),

            titleStack.leadingAnchor.constraint(equalTo: cloudIcon.trailingAnchor, constant: 10),
            titleStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            treoSwitch.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),
            treoSwitch.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            ramBtn.trailingAnchor.constraint(equalTo: treoSwitch.leadingAnchor, constant: -8),
            ramBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 2),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 14),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -14),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -18),

            emptyCard.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 10),
            emptyCard.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            emptyCard.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),

            emptyLabel.topAnchor.constraint(equalTo: emptyCard.topAnchor, constant: 24),
            emptyLabel.bottomAnchor.constraint(equalTo: emptyCard.bottomAnchor, constant: -24),
            emptyLabel.leadingAnchor.constraint(equalTo: emptyCard.leadingAnchor, constant: 16),
            emptyLabel.trailingAnchor.constraint(equalTo: emptyCard.trailingAnchor, constant: -16),
        ])
    }

    @objc private func treoSwitchChanged() {
        DecadeBackgroundKeeper.shared.setTreoActive(treoSwitch.isOn)
        reloadData()
    }

    @objc private func cleanRamTapped() {
        onCleanRam?()
    }

    func reloadData() {
        let keeper = DecadeBackgroundKeeper.shared
        let isTreo = keeper.isTreoActive
        treoSwitch.isOn = isTreo
        if keeper.isAudioPlaying {
            treoStatusLabel.text = "Đang giữ nền 24/7 ✓"
            treoStatusLabel.textColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)
        } else if isTreo {
            treoStatusLabel.text = "Sẵn sàng (tự chạy khi vào game)"
            treoStatusLabel.textColor = UIColor(red: 0.055, green: 0.647, blue: 0.914, alpha: 1.0)
        } else {
            treoStatusLabel.text = "Đang tắt"
            treoStatusLabel.textColor = UIColor(red: 0.420, green: 0.447, blue: 0.502, alpha: 1.0)
        }

        for v in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        guard let gvc = GameViewController.currentActiveGameVC,
              !gvc.isShuttingDown,
              !gvc.tabSessions.isEmpty else {
            emptyCard.isHidden = false
            scrollView.isHidden = true
            return
        }

        emptyCard.isHidden = true
        scrollView.isHidden = false

        let totalRamMB = max(1, Int((Double(jvm_bridge_get_used_ram_kb()) / 1024.0).rounded()))
        let cpuTotal = max(0.0, min(100.0, jvm_bridge_get_cpu_usage_percent()))
        let tabCount = max(1, gvc.tabSessions.count)
        let perTabCpu = cpuTotal / Double(tabCount)
        let perTabRam = max(1, totalRamMB / tabCount)

        for (idx, session) in gvc.tabSessions.enumerated() {
            let isSleeping = gvc.isAppInBackground || gvc.isOledSleepingPublic || (idx != gvc.activeTabIndex)
            let img = gvc.snapshotImage(for: session.slotIndex)
            let card = makeTabCard(
                index: idx,
                slot: session.slotIndex,
                appName: session.appName,
                width: session.width,
                height: session.height,
                screenshot: img,
                isSleeping: isSleeping,
                cpuPercent: perTabCpu,
                ramMB: perTabRam
            )
            contentStack.addArrangedSubview(card)
        }
    }

    private func makeTabCard(
        index: Int,
        slot: Int,
        appName: String,
        width: Int,
        height: Int,
        screenshot: UIImage?,
        isSleeping: Bool,
        cpuPercent: Double,
        ramMB: Int
    ) -> UIView {
        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 18
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(red: 0.898, green: 0.906, blue: 0.922, alpha: 1.0).cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.05
        card.layer.shadowOffset = CGSize(width: 0, height: 2)
        card.layer.shadowRadius = 8

        // Left: Screenshot thumbnail + badges
        let thumbContainer = UIView()
        thumbContainer.backgroundColor = UIColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1.0)
        thumbContainer.layer.cornerRadius = 12
        thumbContainer.layer.masksToBounds = true
        thumbContainer.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(thumbContainer)

        let thumbIV = UIImageView(image: screenshot)
        thumbIV.contentMode = .scaleAspectFit
        thumbIV.translatesAutoresizingMaskIntoConstraints = false
        thumbContainer.addSubview(thumbIV)

        // Top-left "Đang Ngủ" / "Đang Chạy" pill
        let statePill = UIView()
        statePill.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        statePill.layer.cornerRadius = 10
        statePill.translatesAutoresizingMaskIntoConstraints = false
        thumbContainer.addSubview(statePill)

        let stateIcon = UIImageView(image: UIImage(systemName: isSleeping ? "moon.fill" : "circle.fill"))
        stateIcon.tintColor = isSleeping
            ? UIColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 1.0)
            : UIColor(red: 0.20, green: 0.83, blue: 0.45, alpha: 1.0)
        stateIcon.contentMode = .scaleAspectFit
        stateIcon.translatesAutoresizingMaskIntoConstraints = false
        statePill.addSubview(stateIcon)

        let stateLbl = UILabel()
        stateLbl.text = isSleeping ? "Đang Ngủ" : "Đang Chạy"
        stateLbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        stateLbl.textColor = .white
        stateLbl.translatesAutoresizingMaskIntoConstraints = false
        statePill.addSubview(stateLbl)

        // Bottom-right "#<slot>" green pill
        let slotPill = UIView()
        slotPill.backgroundColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0) // #16A34A
        slotPill.layer.cornerRadius = 10
        slotPill.translatesAutoresizingMaskIntoConstraints = false
        thumbContainer.addSubview(slotPill)

        let slotLbl = UILabel()
        slotLbl.text = "#\(slot + 1)"
        slotLbl.font = .systemFont(ofSize: 11, weight: .bold)
        slotLbl.textColor = .white
        slotLbl.translatesAutoresizingMaskIntoConstraints = false
        slotPill.addSubview(slotLbl)

        // Right column
        let tabTitleLbl = UILabel()
        tabTitleLbl.text = "Tab #\(slot + 1)"
        tabTitleLbl.font = .systemFont(ofSize: 17, weight: .bold)
        tabTitleLbl.textColor = UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)
        tabTitleLbl.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(tabTitleLbl)

        let moreBtn = UIButton(type: .system)
        moreBtn.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        moreBtn.tintColor = UIColor(red: 0.30, green: 0.34, blue: 0.40, alpha: 1.0)
        moreBtn.transform = CGAffineTransform(rotationAngle: .pi / 2)
        moreBtn.tag = index
        moreBtn.addTarget(self, action: #selector(moreTapped(_:)), for: .touchUpInside)
        moreBtn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(moreBtn)

        let subLbl = UILabel()
        subLbl.text = "\(appName) • \(width)×\(height)"
        subLbl.font = .systemFont(ofSize: 12.5, weight: .medium)
        subLbl.textColor = UIColor(red: 0.420, green: 0.447, blue: 0.502, alpha: 1.0)
        subLbl.lineBreakMode = .byTruncatingTail
        subLbl.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(subLbl)

        // CPU Box
        let cpuBox = UIView()
        cpuBox.backgroundColor = UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 1.0)
        cpuBox.layer.cornerRadius = 11
        cpuBox.layer.borderWidth = 1
        cpuBox.layer.borderColor = UIColor(red: 0.91, green: 0.93, blue: 0.95, alpha: 1.0).cgColor
        cpuBox.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cpuBox)

        let cpuIcon = UIImageView(image: UIImage(systemName: "cpu"))
        cpuIcon.tintColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)
        cpuIcon.contentMode = .scaleAspectFit
        cpuIcon.translatesAutoresizingMaskIntoConstraints = false
        cpuBox.addSubview(cpuIcon)

        let cpuTitleLbl = UILabel()
        cpuTitleLbl.text = "CPU"
        cpuTitleLbl.font = .systemFont(ofSize: 12.5, weight: .medium)
        cpuTitleLbl.textColor = UIColor(red: 0.25, green: 0.29, blue: 0.35, alpha: 1.0)
        cpuTitleLbl.translatesAutoresizingMaskIntoConstraints = false
        cpuBox.addSubview(cpuTitleLbl)

        let cpuValLbl = UILabel()
        cpuValLbl.text = String(format: "%.1f%%", cpuPercent).replacingOccurrences(of: ".", with: ",")
        cpuValLbl.font = .systemFont(ofSize: 13.5, weight: .bold)
        cpuValLbl.textColor = UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)
        cpuValLbl.translatesAutoresizingMaskIntoConstraints = false
        cpuBox.addSubview(cpuValLbl)

        let cpuTrack = UIView()
        cpuTrack.backgroundColor = UIColor(red: 0.86, green: 0.96, blue: 0.89, alpha: 1.0)
        cpuTrack.layer.cornerRadius = 1.5
        cpuTrack.translatesAutoresizingMaskIntoConstraints = false
        cpuBox.addSubview(cpuTrack)

        let cpuFill = UIView()
        cpuFill.backgroundColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)
        cpuFill.layer.cornerRadius = 1.5
        cpuFill.translatesAutoresizingMaskIntoConstraints = false
        cpuTrack.addSubview(cpuFill)

        // RAM Box
        let ramBox = UIView()
        ramBox.backgroundColor = UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 1.0)
        ramBox.layer.cornerRadius = 11
        ramBox.layer.borderWidth = 1
        ramBox.layer.borderColor = UIColor(red: 0.91, green: 0.93, blue: 0.95, alpha: 1.0).cgColor
        ramBox.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(ramBox)

        let ramIcon = UIImageView(image: UIImage(systemName: "memorychip"))
        ramIcon.tintColor = UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1.0)
        ramIcon.contentMode = .scaleAspectFit
        ramIcon.translatesAutoresizingMaskIntoConstraints = false
        ramBox.addSubview(ramIcon)

        let ramTitleLbl = UILabel()
        ramTitleLbl.text = "RAM"
        ramTitleLbl.font = .systemFont(ofSize: 12.5, weight: .medium)
        ramTitleLbl.textColor = UIColor(red: 0.25, green: 0.29, blue: 0.35, alpha: 1.0)
        ramTitleLbl.translatesAutoresizingMaskIntoConstraints = false
        ramBox.addSubview(ramTitleLbl)

        let ramValLbl = UILabel()
        ramValLbl.text = "\(ramMB) MB"
        ramValLbl.font = .systemFont(ofSize: 13.5, weight: .bold)
        ramValLbl.textColor = UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)
        ramValLbl.translatesAutoresizingMaskIntoConstraints = false
        ramBox.addSubview(ramValLbl)

        // Bottom 3 Action Pills: "Mở Màn Hình" | "Tắt" | "Khởi Động Lại"
        let openBtn = makePillButton(
            title: "Mở Màn Hình",
            icon: "tv",
            bgColor: UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0),
            fgColor: .white,
            tag: index,
            action: #selector(openTabTapped(_:))
        )
        let stopBtn = makePillButton(
            title: "Tắt",
            icon: "power",
            bgColor: UIColor(red: 1.0, green: 0.929, blue: 0.835, alpha: 1.0), // #FFEDD5
            fgColor: UIColor(red: 0.918, green: 0.345, blue: 0.047, alpha: 1.0), // #EA580C
            tag: index,
            action: #selector(closeTabTapped(_:))
        )
        let restartBtn = makePillButton(
            title: "Khởi Động Lại",
            icon: "arrow.clockwise",
            bgColor: UIColor(red: 0.929, green: 0.914, blue: 0.996, alpha: 1.0), // #EDE9FE
            fgColor: UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1.0), // #7C3AED
            tag: index,
            action: #selector(restartTabTapped(_:))
        )

        let btnRow = UIStackView(arrangedSubviews: [openBtn, stopBtn, restartBtn])
        btnRow.axis = .horizontal
        btnRow.spacing = 8
        btnRow.distribution = .fillProportionally
        btnRow.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(btnRow)

        let ratio = max(0.04, min(1.0, cpuPercent / 100.0))

        NSLayoutConstraint.activate([
            thumbContainer.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            thumbContainer.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            thumbContainer.widthAnchor.constraint(equalToConstant: 136),
            thumbContainer.heightAnchor.constraint(equalToConstant: 146),

            thumbIV.topAnchor.constraint(equalTo: thumbContainer.topAnchor),
            thumbIV.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor),
            thumbIV.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor),
            thumbIV.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor),

            statePill.topAnchor.constraint(equalTo: thumbContainer.topAnchor, constant: 6),
            statePill.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor, constant: 6),
            statePill.heightAnchor.constraint(equalToConstant: 20),

            stateIcon.leadingAnchor.constraint(equalTo: statePill.leadingAnchor, constant: 6),
            stateIcon.centerYAnchor.constraint(equalTo: statePill.centerYAnchor),
            stateIcon.widthAnchor.constraint(equalToConstant: 10),
            stateIcon.heightAnchor.constraint(equalToConstant: 10),

            stateLbl.leadingAnchor.constraint(equalTo: stateIcon.trailingAnchor, constant: 4),
            stateLbl.trailingAnchor.constraint(equalTo: statePill.trailingAnchor, constant: -7),
            stateLbl.centerYAnchor.constraint(equalTo: statePill.centerYAnchor),

            slotPill.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: -6),
            slotPill.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor, constant: -6),
            slotPill.heightAnchor.constraint(equalToConstant: 20),

            slotLbl.leadingAnchor.constraint(equalTo: slotPill.leadingAnchor, constant: 8),
            slotLbl.trailingAnchor.constraint(equalTo: slotPill.trailingAnchor, constant: -8),
            slotLbl.centerYAnchor.constraint(equalTo: slotPill.centerYAnchor),

            tabTitleLbl.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            tabTitleLbl.leadingAnchor.constraint(equalTo: thumbContainer.trailingAnchor, constant: 12),

            moreBtn.centerYAnchor.constraint(equalTo: tabTitleLbl.centerYAnchor),
            moreBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            moreBtn.widthAnchor.constraint(equalToConstant: 28),
            moreBtn.heightAnchor.constraint(equalToConstant: 28),

            subLbl.topAnchor.constraint(equalTo: tabTitleLbl.bottomAnchor, constant: 2),
            subLbl.leadingAnchor.constraint(equalTo: tabTitleLbl.leadingAnchor),
            subLbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),

            cpuBox.topAnchor.constraint(equalTo: subLbl.bottomAnchor, constant: 10),
            cpuBox.leadingAnchor.constraint(equalTo: tabTitleLbl.leadingAnchor),
            cpuBox.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            cpuBox.heightAnchor.constraint(equalToConstant: 44),

            cpuIcon.leadingAnchor.constraint(equalTo: cpuBox.leadingAnchor, constant: 10),
            cpuIcon.topAnchor.constraint(equalTo: cpuBox.topAnchor, constant: 10),
            cpuIcon.widthAnchor.constraint(equalToConstant: 16),
            cpuIcon.heightAnchor.constraint(equalToConstant: 16),

            cpuTitleLbl.leadingAnchor.constraint(equalTo: cpuIcon.trailingAnchor, constant: 6),
            cpuTitleLbl.centerYAnchor.constraint(equalTo: cpuIcon.centerYAnchor),

            cpuValLbl.trailingAnchor.constraint(equalTo: cpuBox.trailingAnchor, constant: -10),
            cpuValLbl.centerYAnchor.constraint(equalTo: cpuIcon.centerYAnchor),

            cpuTrack.leadingAnchor.constraint(equalTo: cpuBox.leadingAnchor, constant: 10),
            cpuTrack.trailingAnchor.constraint(equalTo: cpuBox.trailingAnchor, constant: -10),
            cpuTrack.bottomAnchor.constraint(equalTo: cpuBox.bottomAnchor, constant: -7),
            cpuTrack.heightAnchor.constraint(equalToConstant: 3),

            cpuFill.leadingAnchor.constraint(equalTo: cpuTrack.leadingAnchor),
            cpuFill.topAnchor.constraint(equalTo: cpuTrack.topAnchor),
            cpuFill.bottomAnchor.constraint(equalTo: cpuTrack.bottomAnchor),
            cpuFill.widthAnchor.constraint(equalTo: cpuTrack.widthAnchor, multiplier: CGFloat(ratio)),

            ramBox.topAnchor.constraint(equalTo: cpuBox.bottomAnchor, constant: 8),
            ramBox.leadingAnchor.constraint(equalTo: tabTitleLbl.leadingAnchor),
            ramBox.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            ramBox.heightAnchor.constraint(equalToConstant: 38),

            ramIcon.leadingAnchor.constraint(equalTo: ramBox.leadingAnchor, constant: 10),
            ramIcon.centerYAnchor.constraint(equalTo: ramBox.centerYAnchor),
            ramIcon.widthAnchor.constraint(equalToConstant: 16),
            ramIcon.heightAnchor.constraint(equalToConstant: 16),

            ramTitleLbl.leadingAnchor.constraint(equalTo: ramIcon.trailingAnchor, constant: 6),
            ramTitleLbl.centerYAnchor.constraint(equalTo: ramBox.centerYAnchor),

            ramValLbl.trailingAnchor.constraint(equalTo: ramBox.trailingAnchor, constant: -10),
            ramValLbl.centerYAnchor.constraint(equalTo: ramBox.centerYAnchor),

            btnRow.topAnchor.constraint(greaterThanOrEqualTo: thumbContainer.bottomAnchor, constant: 14),
            btnRow.topAnchor.constraint(greaterThanOrEqualTo: ramBox.bottomAnchor, constant: 14),
            btnRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            btnRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            btnRow.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            btnRow.heightAnchor.constraint(equalToConstant: 38),
        ])

        return card
    }

    private func makePillButton(title: String, icon: String, bgColor: UIColor, fgColor: UIColor, tag: Int, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        let cfg = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        btn.setImage(UIImage(systemName: icon, withConfiguration: cfg), for: .normal)
        btn.setTitle(" " + title, for: .normal)
        btn.tintColor = fgColor
        btn.setTitleColor(fgColor, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
        btn.backgroundColor = bgColor
        btn.layer.cornerRadius = 19
        btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        btn.tag = tag
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    @objc private func openTabTapped(_ sender: UIButton) {
        onOpenTab?(sender.tag)
    }

    @objc private func closeTabTapped(_ sender: UIButton) {
        onCloseTab?(sender.tag)
    }

    @objc private func restartTabTapped(_ sender: UIButton) {
        onRestartTab?(sender.tag)
    }

    @objc private func moreTapped(_ sender: UIButton) {
        onMoreMenuForTab?(sender.tag, sender)
    }
}
