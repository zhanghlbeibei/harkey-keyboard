import UIKit

final class KeyboardViewController: UIInputViewController {

    private let root = KeyboardRootView()
    private var heightConstraint: NSLayoutConstraint?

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

        let constraint = view.heightAnchor.constraint(equalToConstant: 288)
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        heightConstraint = constraint
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        root.refreshReturnKeyLabel()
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
        root.syncFromDocument()
    }
}

extension KeyboardViewController: KeyboardRootViewDelegate {

    func keyboardInsert(_ text: String) {
        textDocumentProxy.insertText(text)
    }

    func keyboardDelete() {
        textDocumentProxy.deleteBackward()
    }

    func keyboardNextInputMode() {
        advanceToNextInputMode()
    }

    func keyboardDismiss() {
        dismissKeyboard()
    }

    func keyboardContextBefore() -> String {
        return textDocumentProxy.documentContextBeforeInput ?? ""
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
