//
//  RunningGamesView.swift
//  J2MEEmulator
//
//  "Game Đang Chạy" panel matching the reference screenshot:
//  - Green gamepad badge + "Game Đang Chạy" + "Đang Chạy X / 100 Game Cùng Lúc"
//  - Grid / List toggle on top-right
//  - 2-column (or 1-column list) live screenshot cards with game name + red power close button
//  - Centered soft-pink "Đóng Hết X Game" pill button below cards
//

import UIKit

final class RunningGamesView: UIView {

    var onOpenTab: ((Int) -> Void)?
    var onCloseTab: ((Int) -> Void)?
    var onCloseAll: (() -> Void)?

    private var isGridMode: Bool = true

    private let headerContainer = UIView()
    private let subtitleLabel = UILabel()
    private let gridBtn = UIButton(type: .system)
    private let listBtn = UIButton(type: .system)

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let emptyLabel = UILabel()

    private struct CardItem {
        let index: Int
        let slot: Int
        let appName: String
        let image: UIImage?
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = UIColor(red: 0.969, green: 0.973, blue: 0.980, alpha: 1.0) // #F7F8FA

        headerContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerContainer)

        let iconBox = UIView()
        iconBox.backgroundColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0) // #16A34A
        iconBox.layer.cornerRadius = 12
        iconBox.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(iconBox)

        let iconIV = UIImageView(image: UIImage(systemName: "gamecontroller.fill"))
        iconIV.tintColor = .white
        iconIV.contentMode = .scaleAspectFit
        iconIV.translatesAutoresizingMaskIntoConstraints = false
        iconBox.addSubview(iconIV)

        let titleLabel = UILabel()
        titleLabel.text = "Game Đang Chạy"
        titleLabel.font = .systemFont(ofSize: 19, weight: .bold)
        titleLabel.textColor = UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0) // #111827

        subtitleLabel.text = "Đang Chạy 0 / \(JVM_BRIDGE_MAX_SLOTS) Game Cùng Lúc"
        subtitleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        subtitleLabel.textColor = UIColor(red: 0.420, green: 0.447, blue: 0.502, alpha: 1.0) // #6B7280

        let titleStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        titleStack.axis = .vertical
        titleStack.spacing = 2
        titleStack.alignment = .leading
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(titleStack)

        let toggleBox = UIView()
        toggleBox.backgroundColor = .white
        toggleBox.layer.cornerRadius = 10
        toggleBox.layer.borderWidth = 1
        toggleBox.layer.borderColor = UIColor(red: 0.898, green: 0.906, blue: 0.922, alpha: 1.0).cgColor
        toggleBox.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(toggleBox)

        gridBtn.setImage(UIImage(systemName: "square.grid.2x2.fill"), for: .normal)
        gridBtn.layer.cornerRadius = 7
        gridBtn.addTarget(self, action: #selector(selectGridMode), for: .touchUpInside)
        gridBtn.translatesAutoresizingMaskIntoConstraints = false

        listBtn.setImage(UIImage(systemName: "list.bullet"), for: .normal)
        listBtn.layer.cornerRadius = 7
        listBtn.addTarget(self, action: #selector(selectListMode), for: .touchUpInside)
        listBtn.translatesAutoresizingMaskIntoConstraints = false

        toggleBox.addSubview(gridBtn)
        toggleBox.addSubview(listBtn)

        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.alignment = .fill
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        emptyLabel.text = "Chưa có game nào đang chạy\nChọn game ở Kho Game để bắt đầu!"
        emptyLabel.font = .systemFont(ofSize: 14, weight: .medium)
        emptyLabel.textColor = UIColor(red: 0.420, green: 0.447, blue: 0.502, alpha: 1.0)
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            headerContainer.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 6),
            headerContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            headerContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            headerContainer.heightAnchor.constraint(equalToConstant: 52),

            iconBox.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor),
            iconBox.centerYAnchor.constraint(equalTo: headerContainer.centerYAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 42),
            iconBox.heightAnchor.constraint(equalToConstant: 42),

            iconIV.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            iconIV.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            iconIV.widthAnchor.constraint(equalToConstant: 22),
            iconIV.heightAnchor.constraint(equalToConstant: 22),

            titleStack.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 12),
            titleStack.centerYAnchor.constraint(equalTo: headerContainer.centerYAnchor),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: toggleBox.leadingAnchor, constant: -8),

            toggleBox.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor),
            toggleBox.centerYAnchor.constraint(equalTo: headerContainer.centerYAnchor),
            toggleBox.widthAnchor.constraint(equalToConstant: 78),
            toggleBox.heightAnchor.constraint(equalToConstant: 36),

            gridBtn.leadingAnchor.constraint(equalTo: toggleBox.leadingAnchor, constant: 3),
            gridBtn.topAnchor.constraint(equalTo: toggleBox.topAnchor, constant: 3),
            gridBtn.bottomAnchor.constraint(equalTo: toggleBox.bottomAnchor, constant: -3),
            gridBtn.widthAnchor.constraint(equalToConstant: 35),

            listBtn.trailingAnchor.constraint(equalTo: toggleBox.trailingAnchor, constant: -3),
            listBtn.topAnchor.constraint(equalTo: toggleBox.topAnchor, constant: 3),
            listBtn.bottomAnchor.constraint(equalTo: toggleBox.bottomAnchor, constant: -3),
            listBtn.widthAnchor.constraint(equalToConstant: 35),

            scrollView.topAnchor.constraint(equalTo: headerContainer.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 4),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 14),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -14),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -18),

            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
        ])

        updateToggleAppearance()
    }

    @objc private func selectGridMode() {
        guard !isGridMode else { return }
        isGridMode = true
        updateToggleAppearance()
        reloadData()
    }

    @objc private func selectListMode() {
        guard isGridMode else { return }
        isGridMode = false
        updateToggleAppearance()
        reloadData()
    }

    private func updateToggleAppearance() {
        let activeColor = UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)
        let activeBg = UIColor(red: 0.863, green: 0.988, blue: 0.906, alpha: 1.0)
        let idleColor = UIColor(red: 0.420, green: 0.447, blue: 0.502, alpha: 1.0)

        gridBtn.tintColor = isGridMode ? activeColor : idleColor
        gridBtn.backgroundColor = isGridMode ? activeBg : .clear
        gridBtn.layer.borderWidth = isGridMode ? 1 : 0
        gridBtn.layer.borderColor = isGridMode ? activeColor.withAlphaComponent(0.35).cgColor : UIColor.clear.cgColor

        listBtn.tintColor = !isGridMode ? activeColor : idleColor
        listBtn.backgroundColor = !isGridMode ? activeBg : .clear
        listBtn.layer.borderWidth = !isGridMode ? 1 : 0
        listBtn.layer.borderColor = !isGridMode ? activeColor.withAlphaComponent(0.35).cgColor : UIColor.clear.cgColor
    }

    func reloadData() {
        for v in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        var items: [CardItem] = []
        if let gvc = GameViewController.currentActiveGameVC, !gvc.isShuttingDown {
            for (idx, session) in gvc.tabSessions.enumerated() {
                let img = gvc.snapshotImage(for: session.slotIndex)
                items.append(CardItem(index: idx, slot: session.slotIndex, appName: session.appName, image: img))
            }
        }

        subtitleLabel.text = "Đang Chạy \(items.count) / \(JVM_BRIDGE_MAX_SLOTS) Game Cùng Lúc"
        emptyLabel.isHidden = !items.isEmpty
        scrollView.isHidden = items.isEmpty
        guard !items.isEmpty else { return }

        if isGridMode {
            var i = 0
            while i < items.count {
                let rowStack = UIStackView()
                rowStack.axis = .horizontal
                rowStack.spacing = 12
                rowStack.distribution = .fillEqually
                rowStack.addArrangedSubview(makeGridCard(items[i]))
                if i + 1 < items.count {
                    rowStack.addArrangedSubview(makeGridCard(items[i + 1]))
                } else {
                    let spacer = UIView()
                    spacer.backgroundColor = .clear
                    rowStack.addArrangedSubview(spacer)
                }
                contentStack.addArrangedSubview(rowStack)
                i += 2
            }
        } else {
            for item in items {
                contentStack.addArrangedSubview(makeListCard(item))
            }
        }

        // Centered "Đóng Hết X Game" soft-pink pill button
        let closeAllWrap = UIView()
        closeAllWrap.backgroundColor = .clear

        let closeAllBtn = UIButton(type: .system)
        let config = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        closeAllBtn.setImage(UIImage(systemName: "power", withConfiguration: config), for: .normal)
        closeAllBtn.setTitle("  Đóng Hết \(items.count) Game", for: .normal)
        closeAllBtn.tintColor = UIColor(red: 0.863, green: 0.149, blue: 0.149, alpha: 1.0) // #DC2626
        closeAllBtn.setTitleColor(UIColor(red: 0.863, green: 0.149, blue: 0.149, alpha: 1.0), for: .normal)
        closeAllBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        closeAllBtn.backgroundColor = UIColor(red: 0.996, green: 0.886, blue: 0.886, alpha: 1.0) // #FEE2E2
        closeAllBtn.contentEdgeInsets = UIEdgeInsets(top: 10, left: 22, bottom: 10, right: 22)
        closeAllBtn.layer.cornerRadius = 21
        closeAllBtn.layer.shadowColor = UIColor.black.cgColor
        closeAllBtn.layer.shadowOpacity = 0.08
        closeAllBtn.layer.shadowOffset = CGSize(width: 0, height: 3)
        closeAllBtn.layer.shadowRadius = 6
        closeAllBtn.addTarget(self, action: #selector(closeAllTapped), for: .touchUpInside)
        closeAllBtn.translatesAutoresizingMaskIntoConstraints = false
        closeAllWrap.addSubview(closeAllBtn)

        NSLayoutConstraint.activate([
            closeAllBtn.topAnchor.constraint(equalTo: closeAllWrap.topAnchor, constant: 6),
            closeAllBtn.bottomAnchor.constraint(equalTo: closeAllWrap.bottomAnchor, constant: -4),
            closeAllBtn.centerXAnchor.constraint(equalTo: closeAllWrap.centerXAnchor),
            closeAllBtn.heightAnchor.constraint(equalToConstant: 42),
        ])
        contentStack.addArrangedSubview(closeAllWrap)
    }

    private func makeGridCard(_ item: CardItem) -> UIView {
        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 16
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(red: 0.898, green: 0.906, blue: 0.922, alpha: 1.0).cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.05
        card.layer.shadowOffset = CGSize(width: 0, height: 2)
        card.layer.shadowRadius = 6

        let preview = makePreviewImageView(image: item.image, index: item.index)
        card.addSubview(preview)

        let nameLabel = UILabel()
        nameLabel.text = item.appName
        nameLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        nameLabel.textColor = UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        let closeBtn = makeCloseButton(index: item.index)
        card.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            preview.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            preview.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            preview.heightAnchor.constraint(equalToConstant: 196),

            closeBtn.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 8),
            closeBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            closeBtn.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
            closeBtn.widthAnchor.constraint(equalToConstant: 32),
            closeBtn.heightAnchor.constraint(equalToConstant: 32),

            nameLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeBtn.leadingAnchor, constant: -6),
            nameLabel.centerYAnchor.constraint(equalTo: closeBtn.centerYAnchor),
        ])

        return card
    }

    private func makeListCard(_ item: CardItem) -> UIView {
        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 14
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(red: 0.898, green: 0.906, blue: 0.922, alpha: 1.0).cgColor

        let preview = makePreviewImageView(image: item.image, index: item.index)
        card.addSubview(preview)

        let nameLabel = UILabel()
        nameLabel.text = item.appName
        nameLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        nameLabel.textColor = UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(nameLabel)

        let slotLabel = UILabel()
        slotLabel.text = "Tab #\(item.slot + 1)"
        slotLabel.font = .systemFont(ofSize: 12, weight: .medium)
        slotLabel.textColor = UIColor(red: 0.420, green: 0.447, blue: 0.502, alpha: 1.0)
        slotLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(slotLabel)

        let closeBtn = makeCloseButton(index: item.index)
        card.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            preview.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            preview.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            preview.widthAnchor.constraint(equalToConstant: 64),
            preview.heightAnchor.constraint(equalToConstant: 64),

            nameLabel.leadingAnchor.constraint(equalTo: preview.trailingAnchor, constant: 12),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeBtn.leadingAnchor, constant: -8),

            slotLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            slotLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),

            closeBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            closeBtn.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 34),
            closeBtn.heightAnchor.constraint(equalToConstant: 34),
        ])

        return card
    }

    private func makePreviewImageView(image: UIImage?, index: Int) -> UIImageView {
        let iv = UIImageView(image: image)
        iv.backgroundColor = UIColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1.0)
        iv.contentMode = .scaleAspectFit
        iv.layer.cornerRadius = 10
        iv.layer.masksToBounds = true
        iv.isUserInteractionEnabled = true
        iv.tag = index
        let tap = UITapGestureRecognizer(target: self, action: #selector(cardTapped(_:)))
        iv.addGestureRecognizer(tap)
        iv.translatesAutoresizingMaskIntoConstraints = false
        return iv
    }

    private func makeCloseButton(index: Int) -> UIButton {
        let btn = UIButton(type: .system)
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        btn.setImage(UIImage(systemName: "power", withConfiguration: cfg), for: .normal)
        btn.tintColor = UIColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1.0) // #EF4444
        btn.backgroundColor = UIColor(red: 0.996, green: 0.949, blue: 0.949, alpha: 1.0) // #FEF2F2
        btn.layer.cornerRadius = 16
        btn.tag = index
        btn.addTarget(self, action: #selector(closeTabTapped(_:)), for: .touchUpInside)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    @objc private func cardTapped(_ sender: UITapGestureRecognizer) {
        guard let tag = sender.view?.tag else { return }
        onOpenTab?(tag)
    }

    @objc private func closeTabTapped(_ sender: UIButton) {
        onCloseTab?(sender.tag)
    }

    @objc private func closeAllTapped() {
        onCloseAll?()
    }
}
