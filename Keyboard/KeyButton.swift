import UIKit

/// 按键触感：每按一下轻震一次（原生键盘的手感一半来自这个）
enum KeyHaptics {
    static var enabled = true
    private static let generator = UIImpactFeedbackGenerator(style: .light)

    static func prepare() {
        guard enabled else { return }
        generator.prepare()
    }

    static func fire() {
        guard enabled else { return }
        generator.impactOccurred()
        generator.prepare()
    }
}

/// 单个按键：扁平卡片样式（白键 / 蓝灰功能键）、按下变暗、删除键长按连发、部分键支持长按
final class KeyButton: UIControl {

    var action: KeyAction = .text("")
    var onFire: (() -> Void)?
    var onLongPress: (() -> Void)?

    private let titleView = UILabel()
    private let subLabelView = UILabel()
    private let iconView = UIImageView()

    private var style: KeyStyle = .letter

    /// 供外部判断键面样式是否需要重建（例如回车键要在 .send 时变成实心蓝）
    var currentStyle: KeyStyle { style }
    private var highlightedState = false
    private var repeatInitialTimer: Timer?
    private var repeatTimer: Timer?
    private var longPressTimer: Timer?
    private var longPressFired = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = Theme.keyCornerRadius
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5

        titleView.textAlignment = .center
        titleView.adjustsFontSizeToFitWidth = true
        titleView.minimumScaleFactor = 0.5
        addSubview(titleView)

        subLabelView.textAlignment = .center
        subLabelView.isHidden = true
        addSubview(subLabelView)

        iconView.contentMode = .center
        iconView.isHidden = true
        addSubview(iconView)

        applyColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 配置

    func configure(_ spec: KeySpec) {
        action = spec.action
        style = spec.style

        let baseFont: CGFloat
        switch spec.style {
        case .letter:
            baseFont = 19
        case .function, .plain, .primary:
            baseFont = 18
        }
        let fontSize = spec.fontSize > 0 ? spec.fontSize : baseFont

        titleView.text = spec.label
        titleView.font = UIFont.systemFont(ofSize: fontSize, weight: .regular)
        titleView.isHidden = spec.label.isEmpty

        subLabelView.text = spec.sublabel
        subLabelView.font = UIFont.systemFont(ofSize: 9, weight: .medium)
        subLabelView.isHidden = (spec.sublabel ?? "").isEmpty

        if let name = spec.symbol {
            let pointSize: CGFloat = spec.style == .letter ? 21 : 19
            iconView.image = UIImage(systemName: name,
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular))
            iconView.isHidden = false
        } else {
            iconView.image = nil
            iconView.isHidden = true
        }

        isRepeatable = (spec.action == .backspace)
        applyColors()
        setNeedsLayout()
    }

    func setTitle(_ text: String) {
        titleView.text = text
        titleView.isHidden = text.isEmpty
        setNeedsLayout()
    }

    func setSymbol(_ name: String, pointSize: CGFloat = 19) {
        iconView.image = UIImage(systemName: name,
                                withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular))
        iconView.isHidden = false
        setNeedsLayout()
    }

    var isRepeatable = false {
        didSet {
            isExclusiveTouch = isRepeatable
        }
    }

    // MARK: - 外观

    private func applyColors() {
        switch style {
        case .letter:
            backgroundColor = Theme.letterKey
            layer.borderWidth = 0.5
            titleView.textColor = Theme.keyText
            subLabelView.textColor = Theme.secondaryText
            iconView.tintColor = Theme.keyText
        case .function:
            backgroundColor = Theme.functionKey
            layer.borderWidth = 0.5
            titleView.textColor = Theme.keyText
            subLabelView.textColor = Theme.secondaryText
            iconView.tintColor = Theme.keyText
        case .primary:
            backgroundColor = Theme.primaryKey
            layer.borderWidth = 0
            titleView.textColor = Theme.primaryText
            subLabelView.textColor = Theme.primaryText
            iconView.tintColor = Theme.primaryText
        case .plain:
            backgroundColor = .clear
            layer.borderWidth = 0
            titleView.textColor = Theme.keyText
            subLabelView.textColor = Theme.secondaryText
            iconView.tintColor = Theme.keyText
        }
        layer.borderColor = Theme.keyBorder.resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        layer.borderColor = Theme.keyBorder.resolvedColor(with: traitCollection).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = Theme.keyCornerRadius
        iconView.frame = bounds
        if !subLabelView.isHidden {
            titleView.frame = CGRect(x: 0, y: bounds.height * 0.12, width: bounds.width, height: bounds.height * 0.5)
            subLabelView.frame = CGRect(x: 0, y: bounds.height * 0.62, width: bounds.width, height: bounds.height * 0.28)
        } else {
            titleView.frame = bounds
        }
        applyHighlight()
    }

    // MARK: - 触摸

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        highlightedState = true
        applyHighlight()
        KeyHaptics.fire()
        longPressFired = false

        if onLongPress != nil {
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                self.longPressFired = true
                self.highlightedState = false
                self.applyHighlight()
                self.stopRepeat()
                self.onLongPress?()
            }
            if let timer = longPressTimer {
                RunLoop.main.add(timer, forMode: .common)
            }
        }

        if isRepeatable {
            fire()
            startRepeat()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        highlightedState = false
        applyHighlight()
        stopRepeat()
        stopLongPressTimer()

        guard !isRepeatable, !longPressFired else { return }
        if let touch = touches.first {
            let point = touch.location(in: self)
            if bounds.contains(point) { fire() }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        highlightedState = false
        applyHighlight()
        stopRepeat()
        stopLongPressTimer()
    }

    private func fire() {
        onFire?()
    }

    private func applyHighlight() {
        alpha = highlightedState ? 0.72 : 1.0
    }

    // MARK: - 计时器

    private func startRepeat() {
        stopRepeat()
        repeatInitialTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.075, repeats: true) { [weak self] _ in
                self?.fire()
            }
            if let timer = self.repeatTimer {
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        if let timer = repeatInitialTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func stopRepeat() {
        repeatInitialTimer?.invalidate()
        repeatInitialTimer = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    private func stopLongPressTimer() {
        longPressTimer?.invalidate()
        longPressTimer = nil
    }
}
