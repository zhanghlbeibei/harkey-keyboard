import UIKit

/// 顶部候选栏：左侧拼音提示（可选）+ 候选字，右侧固定 ▾ 翻页按钮
final class CandidateBar: UIView {

    var onSelect: ((Int) -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let chevron = UIButton(type: .custom)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        chevron.setImage(UIImage(systemName: "chevron.down",
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)),
                         for: .normal)
        chevron.tintColor = Theme.secondaryText
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.addAction(UIAction { [weak self] _ in
            self?.pageNext()
        }, for: .touchUpInside)
        addSubview(chevron)

        NSLayoutConstraint.activate([
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 34),
            chevron.heightAnchor.constraint(equalToConstant: 40),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            scrollView.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -2),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// title 为左侧灰色拼音提示，不可点击
    func set(title: String?, items: [String]) {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        if let title = title, !title.isEmpty {
            stack.addArrangedSubview(makeChip(text: title, index: -1, fontSize: 14, color: Theme.secondaryText))
        }
        for (index, item) in items.enumerated() {
            stack.addArrangedSubview(makeChip(text: item, index: index, fontSize: 19, color: Theme.candidateText))
        }
        scrollView.setContentOffset(.zero, animated: false)
    }

    /// 候选翻页：滑到下一屏，到底回卷到开头
    func pageNext() {
        let contentWidth = scrollView.contentSize.width
        let visible = scrollView.bounds.width
        guard contentWidth > visible + 1 else { return }
        let target = scrollView.contentOffset.x + visible * 0.75
        if target > contentWidth - visible {
            scrollView.setContentOffset(.zero, animated: true)
        } else {
            scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: true)
        }
    }

    private func makeChip(text: String, index: Int, fontSize: CGFloat, color: UIColor) -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(text, for: .normal)
        button.setTitleColor(color, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: fontSize)
        // contentEdgeInsets 已标记过期，但仍是纯文字按钮留内边距最省事的写法
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        if index >= 0 {
            button.addAction(UIAction { [weak self] _ in
                self?.onSelect?(index)
            }, for: .touchUpInside)
        } else {
            button.isUserInteractionEnabled = false
        }
        return button
    }
}
