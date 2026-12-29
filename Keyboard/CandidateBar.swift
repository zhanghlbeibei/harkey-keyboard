import UIKit

/// 单个候选：纯文字 / 白底胶囊（首项）两种形态，可复用
final class CandidateChip: UIControl {

    private let label = UILabel()
    private(set) var preferredWidth: CGFloat = 40

    var highlightedStyle = false {
        didSet { applyStyle() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        label.textAlignment = .center
        label.font = UIFont.systemFont(ofSize: Theme.candidateFontSize, weight: .regular)
        addSubview(label)
        applyStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setText(_ text: String) {
        label.text = text
        preferredWidth = CandidateBar.width(of: text, font: Theme.candidateFontSize) + 28
        setNeedsLayout()
    }

    private func applyStyle() {
        if highlightedStyle {
            backgroundColor = Theme.pillBackground
            layer.cornerRadius = Theme.keyCornerRadius
        } else {
            backgroundColor = .clear
            layer.cornerRadius = 0
        }
        label.textColor = Theme.candidateText
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
    }
}

/// 两行候选栏：
/// 第一行 = 拼音切分候选（纯文字，仅中文输入时有）
/// 第二行 = 词语 / 英文预测候选；中文层首项是白底胶囊，右侧有 ⌄ 翻页；
///         英文层候选之间用 0.5pt 细竖线分隔、没有胶囊。
/// 所有子视图都是复用池，打字过程中不再创建 / 销毁视图。
final class CandidateBar: UIView {

    var onSelect: ((Int) -> Void)?
    var onPage: (() -> Void)?

    private let pinyinScroll = UIScrollView()
    private let wordScroll = UIScrollView()
    private let chevron = UIButton(type: .custom)
    private let hairline = UIView()

    private var pinyinLabels: [UILabel] = []
    private var chips: [CandidateChip] = []
    private var dividers: [UIView] = []

    private var pinyinCount = 0
    private var chipCount = 0
    private var highlightFirst = false
    private var showsDividers = false
    private var showsChevron = false

    private static let maxPinyin = 8
    private static let maxChips = 12

    static func width(of text: String, font size: CGFloat) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: .regular)]
        return (text as NSString).size(withAttributes: attributes).width
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true

        pinyinScroll.showsHorizontalScrollIndicator = false
        pinyinScroll.alwaysBounceHorizontal = false
        addSubview(pinyinScroll)

        wordScroll.showsHorizontalScrollIndicator = false
        wordScroll.alwaysBounceHorizontal = false
        // 关键：不让 UIScrollView 延迟子视图的触摸，否则点候选会慢半拍
        wordScroll.delaysContentTouches = false
        addSubview(wordScroll)

        chevron.setImage(UIImage(systemName: "chevron.down",
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)),
                         for: .normal)
        chevron.tintColor = Theme.secondaryText
        chevron.addAction(UIAction { [weak self] _ in
            self?.onPage?()
        }, for: .touchUpInside)
        chevron.isHidden = true
        addSubview(chevron)

        hairline.backgroundColor = Theme.barDivider
        addSubview(hairline)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// pinyin: 拼音切分行内容（拼音音节，多个）；items: 词语候选
    func set(pinyin: [String],
             items: [String],
             highlightFirst: Bool = false,
             showsChevron: Bool = false,
             showsDividers: Bool = false) {
        self.highlightFirst = highlightFirst
        self.showsDividers = showsDividers
        self.showsChevron = showsChevron && !items.isEmpty
        chevron.isHidden = !self.showsChevron

        ensurePinyin(max(1, min(pinyin.count, CandidateBar.maxPinyin)))
        pinyinCount = min(pinyin.count, CandidateBar.maxPinyin)
        for index in 0..<pinyinLabels.count {
            let label = pinyinLabels[index]
            if index < pinyinCount {
                label.text = pinyin[index]
                label.isHidden = false
            } else {
                label.text = nil
                label.isHidden = true
            }
        }

        ensureChips(max(1, min(items.count, CandidateBar.maxChips)))
        chipCount = min(items.count, CandidateBar.maxChips)
        for index in 0..<chips.count {
            let chip = chips[index]
            if index < chipCount {
                chip.setText(items[index])
                chip.highlightedStyle = (index == 0 && highlightFirst)
                chip.isHidden = false
            } else {
                chip.isHidden = true
            }
        }

        pinyinScroll.setContentOffset(.zero, animated: false)
        wordScroll.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    /// 候选翻页：滑到下一屏，到底回卷到开头
    func pageNext() {
        let contentWidth = wordScroll.contentSize.width
        let visible = wordScroll.bounds.width
        guard contentWidth > visible + 1 else { return }
        let target = wordScroll.contentOffset.x + visible * 0.8
        if target > contentWidth - visible {
            wordScroll.setContentOffset(.zero, animated: true)
        } else {
            wordScroll.setContentOffset(CGPoint(x: target, y: 0), animated: true)
        }
    }

    // MARK: - 复用池

    private func ensurePinyin(_ count: Int) {
        while pinyinLabels.count < count {
            let label = UILabel()
            label.font = UIFont.systemFont(ofSize: Theme.pinyinFontSize, weight: .regular)
            label.textColor = Theme.secondaryText
            label.textAlignment = .left
            label.isHidden = true
            pinyinScroll.addSubview(label)
            pinyinLabels.append(label)
        }
    }

    private func ensureChips(_ count: Int) {
        let needed = min(count, CandidateBar.maxChips)
        while chips.count < needed {
            let chip = CandidateChip(frame: .zero)
            let index = chips.count
            chip.addAction(UIAction { [weak self] _ in
                self?.onSelect?(index)
            }, for: .touchUpInside)
            chip.isHidden = true
            wordScroll.addSubview(chip)
            chips.append(chip)
        }
        // 细竖线最多比候选少一根
        while dividers.count < CandidateBar.maxChips - 1 {
            let line = UIView()
            line.backgroundColor = Theme.divider
            line.isHidden = true
            wordScroll.addSubview(line)
            dividers.append(line)
        }
    }

    // MARK: - 布局

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let pinyinHeight = pinyinCount > 0 ? Theme.pinyinRowHeight : 0
        // 没有拼音行时（英文层）把候选行在整块区域里垂直居中
        let rowY = pinyinHeight > 0 ? pinyinHeight : max(0, (bounds.height - Theme.wordRowHeight) / 2)
        let chevronWidth: CGFloat = showsChevron ? 40 : 0

        pinyinScroll.frame = CGRect(x: 0, y: 0, width: width, height: pinyinHeight)
        wordScroll.frame = CGRect(x: 0, y: rowY, width: width - chevronWidth, height: Theme.wordRowHeight)
        chevron.frame = CGRect(x: width - chevronWidth, y: rowY, width: chevronWidth, height: Theme.wordRowHeight)
        hairline.frame = CGRect(x: 0, y: bounds.height - 0.5, width: width, height: 0.5)

        layoutPinyin(height: pinyinHeight)
        layoutChips(height: Theme.wordRowHeight)
    }

    private func layoutPinyin(height: CGFloat) {
        var x: CGFloat = 14
        for index in 0..<pinyinCount {
            let label = pinyinLabels[index]
            let text = label.text ?? ""
            let w = CandidateBar.width(of: text, font: Theme.pinyinFontSize) + 2
            label.frame = CGRect(x: x, y: 0, width: w, height: height)
            x += w + 12
        }
        pinyinScroll.contentSize = CGSize(width: max(x, pinyinScroll.bounds.width), height: height)
    }

    private func layoutChips(height: CGFloat) {
        var x: CGFloat = 8
        var usedDividers = 0
        for index in 0..<chipCount {
            let chip = chips[index]
            let isPill = (index == 0 && highlightFirst)
            let w = chip.preferredWidth + (isPill ? 4 : 0)
            let inset: CGFloat = isPill ? 2 : 4
            chip.frame = CGRect(x: x, y: inset, width: w, height: height - inset * 2)
            x += w

            if showsDividers, index < chipCount - 1, usedDividers < dividers.count {
                let line = dividers[usedDividers]
                usedDividers += 1
                x += 5
                line.frame = CGRect(x: x, y: (height - 15) / 2, width: 0.5, height: 15)
                line.isHidden = false
                x += 6
            } else if index < chipCount - 1 {
                x += 2
            }
        }
        for index in usedDividers..<dividers.count {
            dividers[index].isHidden = true
        }
        wordScroll.contentSize = CGSize(width: max(x + 8, wordScroll.bounds.width), height: height)
    }
}
