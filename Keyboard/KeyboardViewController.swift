import UIKit

final class KeyboardViewController: UIInputViewController {

    private let root = KeyboardRootView()
    private var heightConstraint: NSLayoutConstraint?
    /// 文档前文的本地缓存：documentContextBeforeInput 是跨进程调用，每按一键读几次就会掉帧
    private var cachedContext: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        root.delegate = self
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            root.topAnchor.constraint(equalTo: view.topAnchor),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let initialHeight = Theme.candidateBarHeight + 2
            + 4 * Theme.rowHeight + 3 * Theme.verticalGap
            + Theme.bottomBarHeight
        let constraint = view.heightAnchor.constraint(equalToConstant: initialHeight)
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        heightConstraint = constraint
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        root.refreshReturnKeyLabel()
        KeyHaptics.prepare()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateHeight()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateHeight()
    }

    private func updateHeight() {
        guard let constraint = heightConstraint else { return }
        let target = root.preferredHeight(for: view.bounds.width)
        if abs(constraint.constant - target) > 0.5 {
            constraint.constant = target
        }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        cachedContext = nil
        root.syncFromDocument()
    }
}

extension KeyboardViewController: KeyboardRootViewDelegate {

    func keyboardInsert(_ text: String) {
        textDocumentProxy.insertText(text)
        // 自己插的字直接拼进缓存，省一次跨进程读取
        if let context = cachedContext {
            cachedContext = context + text
        }
    }

    func keyboardDelete() {
        textDocumentProxy.deleteBackward()
        if var context = cachedContext, !context.isEmpty {
            context.removeLast()
            cachedContext = context
        }
    }

    func keyboardNextInputMode() {
        advanceToNextInputMode()
    }

    func keyboardDismiss() {
        dismissKeyboard()
    }

    func keyboardContextBefore() -> String {
        if let cached = cachedContext { return cached }
        let context = textDocumentProxy.documentContextBeforeInput ?? ""
        cachedContext = context
        return context
    }

    func keyboardReturnKeyLabel() -> String {
        switch textDocumentProxy.returnKeyType {
        case .send, .go, .search, .done, .next, .continue:
            return "发送"
        default:
            return "换行"
        }
    }
}
