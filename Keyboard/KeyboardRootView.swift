import UIKit

protocol KeyboardRootViewDelegate: AnyObject {
    func keyboardInsert(_ text: String)
    func keyboardDelete()
    func keyboardNextInputMode()
    func keyboardDismiss()
    func keyboardContextBefore() -> String
    func keyboardReturnKeyLabel() -> String
}

/// 键盘主体：5 列网格（支持跨行/跨列大键）+ 候选栏 + 底部留白条
/// 底部条不放任何控件：地球键由 iOS 自己绘制，自绘会和系统的叠成两个
final class KeyboardRootView: UIView {

    weak var delegate: KeyboardRootViewDelegate?

    private let candidateBar = CandidateBar()
    private let bottomBar = UIView()
    private var keyButtons: [KeyButton] = []
    private var grid = KeyGrid(cells: [], columns: 10, rows: 4)

    private(set) var currentLayer: KeyboardLayer = .chinese
    private var backLayer: KeyboardLayer = .chinese
    private var shiftState = 0

    private var composition = ""
    private var groups: [ChineseEngine.Group] = []
    private var groupIndex = 0
    private var chineseCandidates: [String] = []
    private var englishCandidates: [String] = []
    private var englishShowingNextWord = false
    private var lastWord = ""

    private let chinese = ChineseEngine()
    private let english = EnglishEngine()
    private let predictor = Predictor()
    private let lexicon = ChineseLexicon()

    /// 候选计算全部走这个串行队列，主线程只负责按键响应
    private let workQueue = DispatchQueue(label: "harkey.candidates", qos: .userInteractive)
    /// 每次请求候选自增一次；结果回到主线程时序号对不上就丢弃，避免旧结果覆盖新结果
    private var barGeneration = 0

    // MARK: - 生命周期

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.background

        candidateBar.onSelect = { [weak self] index in
            self?.selectCandidate(index)
        }
        candidateBar.onPage = { [weak self] in
            self?.candidateBar.pageNext()
        }
        addSubview(candidateBar)

        bottomBar.backgroundColor = .clear
        addSubview(bottomBar)

        // 词库是 mmap 的 1.7MB 文件，首次装载放后台，别卡在第一帧
        workQueue.async { [chinese = self.chinese] in
            chinese.warmUp()
        }

        reloadKeys()
        refreshBar()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func preferredHeight(for width: CGFloat) -> CGFloat {
        let rows = CGFloat(max(grid.rows, 4))
        return Theme.candidateBarHeight + 2
            + rows * Theme.rowHeight + (rows - 1) * Theme.verticalGap
            + Theme.bottomBarHeight + safeAreaInsets.bottom
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        candidateBar.frame = CGRect(x: 0, y: 0, width: width, height: Theme.candidateBarHeight)

        let top = Theme.candidateBarHeight + 2
        let usable = max(width - Theme.sideInset * 2, 1)
        let columns = max(grid.columns, 1)
        let columnUnit = (usable - Theme.horizontalGap * (columns - 1)) / columns

        for (index, cell) in grid.cells.enumerated() where index < keyButtons.count {
            let x = Theme.sideInset + cell.col * (columnUnit + Theme.horizontalGap)
            let w = cell.colSpan * columnUnit + (cell.colSpan - 1) * Theme.horizontalGap
            let y = top + CGFloat(cell.row) * (Theme.rowHeight + Theme.verticalGap)
            let h = CGFloat(cell.rowSpan) * Theme.rowHeight + CGFloat(cell.rowSpan - 1) * Theme.verticalGap
            keyButtons[index].frame = CGRect(x: x, y: y, width: max(w, 1), height: max(h, 1))
        }

        let bottomY = top + CGFloat(grid.rows) * Theme.rowHeight + CGFloat(max(grid.rows - 1, 0)) * Theme.verticalGap
        bottomBar.frame = CGRect(x: 0, y: bottomY, width: width, height: Theme.bottomBarHeight + safeAreaInsets.bottom)
    }

    // MARK: - 建键

    private func reloadKeys() {
        for button in keyButtons {
            button.removeFromSuperview()
        }
        keyButtons.removeAll()

        grid = buildGrid()
        for cell in grid.cells {
            let button = KeyButton()
            button.configure(cell.spec)
            let action = cell.spec.action
            button.onFire = { [weak self] in
                self?.handle(action)
            }
            if let text = cell.spec.longPressText {
                button.onLongPress = { [weak self] in
                    self?.handle(.text(text))
                }
            }
            addSubview(button)
            keyButtons.append(button)
        }
        setNeedsLayout()
    }

    private func buildGrid() -> KeyGrid {
        switch currentLayer {
        case .chinese:
            return chineseGrid()
        case .letters:
            return lettersGrid()
        case .numbers:
            return numbersGrid()
        case .symbols:
            return symbolsGrid()
        }
    }

    private func digitSpec(_ digit: String, _ letters: String) -> KeySpec {
        // 长按九宫格字母键直接出数字，不用切 123 层（同原生）
        return KeySpec(action: .digit(digit), label: letters, style: .letter, fontSize: 19, longPressText: digit)
    }

    /// 回车键：英文/数字层在宿主要求「发送/搜索/前往」时变实心蓝白字（同原生）
    private func returnSpec(fontSize: CGFloat = 18, primaryWhenCustom: Bool = false) -> KeySpec {
        var label = delegate?.keyboardReturnKeyLabel() ?? "换行"
        if currentLayer == .letters, label == "换行" { label = "return" }
        let isCustom = (label != "换行" && label != "return")
        let style: KeyStyle = (primaryWhenCustom && isCustom) ? .primary : .function
        return KeySpec(action: .newline, label: label, style: style, fontSize: fontSize)
    }

    /// 中文九宫格右下角那颗：原生是回车键，宿主一般显示「确认」
    private func confirmSpec() -> KeySpec {
        let raw = delegate?.keyboardReturnKeyLabel() ?? "确认"
        let label = (raw == "换行" || raw == "return") ? "确认" : raw
        return KeySpec(action: .newline, label: label, style: .function, fontSize: 18)
    }

    // MARK: - 中文九宫格（5 列 × 4 行，逐格对齐真机：无翻页键、无空格键，分隔即空格）

    private func chineseGrid() -> KeyGrid {
        var cells: [KeyCell] = []
        func put(_ spec: KeySpec, row: Int, col: CGFloat, colSpan: CGFloat = 1, rowSpan: Int = 1) {
            cells.append(KeyCell(spec: spec, row: row, col: col, colSpan: colSpan, rowSpan: rowSpan))
        }

        put(KeySpec(action: .layer(.numbers), label: "123", style: .function), row: 0, col: 0)
        put(KeySpec(action: .text("，"), label: "，。?!", style: .letter, fontSize: 18), row: 0, col: 1)
        put(digitSpec("2", "ABC"), row: 0, col: 2)
        put(digitSpec("3", "DEF"), row: 0, col: 3)
        put(KeySpec(action: .backspace, symbol: "delete.left", style: .function), row: 0, col: 4)

        put(KeySpec(action: .layer(.symbols), label: "#@¥", style: .function), row: 1, col: 0)
        put(digitSpec("4", "GHI"), row: 1, col: 1)
        put(digitSpec("5", "JKL"), row: 1, col: 2)
        put(digitSpec("6", "MNO"), row: 1, col: 3)
        put(KeySpec(action: .space, label: "分隔", style: .function), row: 1, col: 4)

        put(KeySpec(action: .mode, label: "ABC", style: .function, fontSize: 19), row: 2, col: 0, rowSpan: 2)
        put(digitSpec("7", "PQRS"), row: 2, col: 1)
        put(digitSpec("8", "TUV"), row: 2, col: 2)
        put(digitSpec("9", "WXYZ"), row: 2, col: 3)
        put(confirmSpec(), row: 2, col: 4, rowSpan: 2)

        put(KeySpec(action: .selectPinyin, label: "选拼音", style: .letter, fontSize: 18), row: 3, col: 1)
        put(KeySpec(action: .commit, label: "选定", style: .letter, fontSize: 18), row: 3, col: 2, colSpan: 2)

        return KeyGrid(cells: cells, columns: 5, rows: 4)
    }

    // MARK: - 英文 QWERTY（10 列，第二行半格缩进）

    private func letterSpec(_ c: Character) -> KeySpec {
        let text = String(c)
        return KeySpec(action: .text(text),
                       label: shiftState > 0 ? text.uppercased() : text,
                       style: .letter, fontSize: 22)
    }

    private func lettersGrid() -> KeyGrid {
        var cells: [KeyCell] = []
        func put(_ spec: KeySpec, row: Int, col: CGFloat, colSpan: CGFloat = 1, rowSpan: Int = 1) {
            cells.append(KeyCell(spec: spec, row: row, col: col, colSpan: colSpan, rowSpan: rowSpan))
        }

        for (index, c) in Array("qwertyuiop").enumerated() {
            put(letterSpec(c), row: 0, col: CGFloat(index))
        }
        for (index, c) in Array("asdfghjkl").enumerated() {
            put(letterSpec(c), row: 1, col: 0.5 + CGFloat(index))
        }

        put(KeySpec(action: .shift,
                    symbol: shiftState == 2 ? "capslock.fill" : "shift.fill",
                    style: .function), row: 2, col: 0, colSpan: 1.5)
        for (index, c) in Array("zxcvbnm").enumerated() {
            put(letterSpec(c), row: 2, col: 1.5 + CGFloat(index))
        }
        put(KeySpec(action: .backspace, symbol: "delete.left", style: .function),
            row: 2, col: 8.5, colSpan: 1.5)

        put(KeySpec(action: .layer(.numbers), label: "123", style: .function), row: 3, col: 0, colSpan: 1.5)
        put(KeySpec(action: .mode, label: "中/英", style: .function, fontSize: 18),
            row: 3, col: 1.5, colSpan: 1.5)
        put(KeySpec(action: .space, label: "space", style: .letter, fontSize: 18),
            row: 3, col: 3, colSpan: 5)
        put(returnSpec(primaryWhenCustom: true), row: 3, col: 8, colSpan: 2)

        return KeyGrid(cells: cells, columns: 10, rows: 4)
    }

    // MARK: - 数字 / 符号层

    private func numbersGrid() -> KeyGrid {
        var cells: [KeyCell] = []
        func put(_ spec: KeySpec, row: Int, col: CGFloat, colSpan: CGFloat = 1, rowSpan: Int = 1) {
            cells.append(KeyCell(spec: spec, row: row, col: col, colSpan: colSpan, rowSpan: rowSpan))
        }

        for (index, c) in Array("1234567890").enumerated() {
            put(KeySpec(action: .text(String(c)), label: String(c), style: .letter, fontSize: 22),
                row: 0, col: CGFloat(index))
        }
        let symbols = ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
        for (index, s) in symbols.enumerated() {
            put(KeySpec(action: .text(s), label: s, style: .letter, fontSize: 21),
                row: 1, col: CGFloat(index))
        }

        put(KeySpec(action: .layer(.symbols), label: "#+=", style: .function), row: 2, col: 0, colSpan: 1.8)
        for (index, s) in [".", ",", "?", "!", "'"].enumerated() {
            put(KeySpec(action: .text(s), label: s, style: .letter, fontSize: 21),
                row: 2, col: 1.8 + CGFloat(index) * 1.28)
        }
        put(KeySpec(action: .backspace, symbol: "delete.left", style: .function),
            row: 2, col: 8.2, colSpan: 1.8)

        let backLabel = backLayer == .letters ? "ABC" : "中/英"
        put(KeySpec(action: .layer(backLayer), label: backLabel, style: .function),
            row: 3, col: 0, colSpan: 1.5)
        put(KeySpec(action: .space, label: "space", style: .letter, fontSize: 18),
            row: 3, col: 1.5, colSpan: 6.5)
        put(returnSpec(primaryWhenCustom: true), row: 3, col: 8, colSpan: 2)

        return KeyGrid(cells: cells, columns: 10, rows: 4)
    }

    private func symbolsGrid() -> KeyGrid {
        var cells: [KeyCell] = []
        func put(_ spec: KeySpec, row: Int, col: CGFloat, colSpan: CGFloat = 1, rowSpan: Int = 1) {
            cells.append(KeyCell(spec: spec, row: row, col: col, colSpan: colSpan, rowSpan: rowSpan))
        }

        // 两层都放中文常用标点：聊天里真正要的是、；“”《》，英文符号留着备用
        let row1 = ["，", "。", "、", "；", "：", "？", "！", "“", "”", "#"]
        for (index, s) in row1.enumerated() {
            put(KeySpec(action: .text(s), label: s, style: .letter, fontSize: 20),
                row: 0, col: CGFloat(index))
        }
        let row2 = ["《", "》", "【", "】", "（", "）", "—", "…", "¥", "@"]
        for (index, s) in row2.enumerated() {
            put(KeySpec(action: .text(s), label: s, style: .letter, fontSize: 20),
                row: 1, col: CGFloat(index))
        }

        put(KeySpec(action: .layer(.numbers), label: "123", style: .function), row: 2, col: 0, colSpan: 1.8)
        for (index, s) in ["-", "/", "$", "&", "*"].enumerated() {
            put(KeySpec(action: .text(s), label: s, style: .letter, fontSize: 21),
                row: 2, col: 1.8 + CGFloat(index) * 1.28)
        }
        put(KeySpec(action: .backspace, symbol: "delete.left", style: .function),
            row: 2, col: 8.2, colSpan: 1.8)

        let backLabel = backLayer == .letters ? "ABC" : "中/英"
        put(KeySpec(action: .layer(backLayer), label: backLabel, style: .function),
            row: 3, col: 0, colSpan: 1.5)
        put(KeySpec(action: .space, label: "space", style: .letter, fontSize: 18),
            row: 3, col: 1.5, colSpan: 6.5)
        put(returnSpec(primaryWhenCustom: true), row: 3, col: 8, colSpan: 2)

        return KeyGrid(cells: cells, columns: 10, rows: 4)
    }

    // MARK: - 按键处理

    private func handle(_ action: KeyAction) {
        switch action {
        case .digit(let digit):
            if currentLayer == .chinese {
                composition += digit
                if composition.count > 36 {
                    composition = String(composition.suffix(36))
                }
                groupIndex = 0
                refreshBar()
            } else {
                delegate?.keyboardInsert(digit)
            }

        case .text(let text):
            var output = text
            if currentLayer == .letters, text.count == 1, let first = text.first, first.isLetter {
                output = shiftState > 0 ? text.uppercased() : text.lowercased()
            }
            if currentLayer == .chinese, !composition.isEmpty {
                commitFirstCandidate()
            }
            delegate?.keyboardInsert(output)
            if currentLayer == .letters {
                if shiftState == 1 {
                    shiftState = 0
                    updateShiftUI()
                }
                updateShiftAutomatically()
                refreshBar()
            }

        case .backspace:
            if currentLayer == .chinese, !composition.isEmpty {
                composition.removeLast()
                groupIndex = 0
                refreshBar()
            } else {
                delegate?.keyboardDelete()
                if currentLayer == .letters {
                    updateShiftAutomatically()
                    refreshBar()
                }
            }

        case .shift:
            shiftState = (shiftState + 1) % 3
            updateShiftUI()

        case .layer(let target):
            if (target == .numbers || target == .symbols) && (currentLayer == .letters || currentLayer == .chinese) {
                backLayer = currentLayer
            }
            switchTo(target)

        case .mode:
            switchTo(currentLayer == .chinese ? .letters : .chinese)

        case .space:
            handleSpace()

        case .newline:
            if currentLayer == .chinese, !composition.isEmpty {
                commitFirstCandidate()
                return
            }
            delegate?.keyboardInsert("\n")
            if currentLayer == .letters {
                updateShiftAutomatically()
                refreshBar()
            }

        case .globe:
            // 现在没有任何按键绑定这个动作：地球键由 iOS 绘制，这里只保留兜底切键盘
            delegate?.keyboardNextInputMode()

        case .pageCandidates:
            candidateBar.pageNext()

        case .commit:
            // 「选定」：有拼音组合时上屏首选，没有组合就什么都不做
            if currentLayer == .chinese, !composition.isEmpty {
                commitFirstCandidate()
            }

        case .selectPinyin:
            cycleGroup()

        case .dismiss:
            delegate?.keyboardDismiss()
        }
    }

    private func handleSpace() {
        if currentLayer == .chinese {
            if !composition.isEmpty {
                commitFirstCandidate()
                return
            }
            delegate?.keyboardInsert(" ")
            return
        }

        if currentLayer == .letters {
            let word = currentWord()
            if !word.isEmpty, let fix = english.autocorrect(word) {
                let replacement = capitalizeLike(word, fix)
                for _ in 0..<word.count {
                    delegate?.keyboardDelete()
                }
                delegate?.keyboardInsert(replacement + " ")
                predictor.record(previous: lastWord, word: replacement)
                lastWord = replacement
            } else {
                delegate?.keyboardInsert(" ")
                if !word.isEmpty {
                    predictor.record(previous: lastWord, word: word)
                    lastWord = word
                }
            }
            updateShiftAutomatically()
            refreshBar()
            return
        }

        delegate?.keyboardInsert(" ")
    }

    private func capitalizeLike(_ original: String, _ fix: String) -> String {
        guard let first = original.first, first.isUppercase else { return fix }
        return fix.prefix(1).uppercased() + String(fix.dropFirst())
    }

    private func switchTo(_ target: KeyboardLayer) {
        guard currentLayer != target else { return }
        composition = ""
        groups = []
        groupIndex = 0
        chineseCandidates = []
        englishCandidates = []
        currentLayer = target
        if target == .letters {
            shiftState = 0
        }
        reloadKeys()
        if target == .letters {
            updateShiftAutomatically()
        }
        refreshBar()
    }

    private func commitFirstCandidate() {
        guard let first = chineseCandidates.first else {
            composition = ""
            refreshBar()
            return
        }
        delegate?.keyboardInsert(first)
        recordUserWord(first)
        composition = ""
        groupIndex = 0
        refreshBar()
    }

    /// 把用户真正上屏的词记进中文用户词典：key 用当前这一组切分的拼音数字键
    private func recordUserWord(_ word: String) {
        guard groupIndex < groups.count else { return }
        let display = groups[groupIndex].display
        let syllables = display.split(separator: "'").map(String.init)
        guard syllables.count >= 1 else { return }
        var parts: [String] = []
        for syllable in syllables {
            let d = ChineseEngine.keyDigits(syllable)
            if d.isEmpty { return }
            parts.append(d)
        }
        lexicon.record(key: parts.joined(separator: " "), word: word)
    }

    private func selectCandidate(_ index: Int) {
        if currentLayer == .chinese {
            guard index >= 0, index < chineseCandidates.count else { return }
            let word = chineseCandidates[index]
            delegate?.keyboardInsert(word)
            recordUserWord(word)
            composition = ""
            groupIndex = 0
            refreshBar()
            return
        }

        if currentLayer == .letters {
            guard index >= 0, index < englishCandidates.count else { return }
            let word = englishCandidates[index]
            if englishShowingNextWord {
                delegate?.keyboardInsert(word + " ")
                predictor.record(previous: lastWord, word: word)
                lastWord = word
            } else {
                let prefix = currentWord()
                if !prefix.isEmpty {
                    for _ in 0..<prefix.count {
                        delegate?.keyboardDelete()
                    }
                }
                delegate?.keyboardInsert(word)
            }
            refreshBar()
        }
    }

    private func cycleGroup() {
        guard groups.count > 1 else { return }
        groupIndex = (groupIndex + 1) % groups.count
        applyGroup()
    }

    private func applyGroup() {
        guard groupIndex < groups.count else {
            chineseCandidates = []
            candidateBar.set(pinyin: [], items: [])
            return
        }
        let group = groups[groupIndex]
        chineseCandidates = group.candidates
        let syllables = group.display.split(separator: "'").map(String.init)
        candidateBar.set(pinyin: syllables,
                         items: group.candidates,
                         highlightFirst: true,
                         showsChevron: true,
                         showsDividers: false)
    }

    // MARK: - 候选栏

    /// 候选计算一律异步：主线程只做一次「序号自增 + 派发」，回来时序号过期就丢弃
    private func refreshBar() {
        barGeneration += 1
        let generation = barGeneration

        switch currentLayer {
        case .chinese:
            let digits = composition
            if digits.isEmpty {
                groups = []
                groupIndex = 0
                chineseCandidates = []
                candidateBar.set(pinyin: [], items: [])
                return
            }
            let keepIndex = groupIndex
            let boost = lexicon.snapshot()
            workQueue.async { [weak self] in
                guard let self = self else { return }
                let groups = self.chinese.groups(forDigits: digits, limit: 9, maxGroups: 6, userBoost: boost)
                DispatchQueue.main.async {
                    guard generation == self.barGeneration else { return }
                    self.groups = groups
                    self.groupIndex = (keepIndex < groups.count) ? keepIndex : 0
                    self.applyGroup()
                }
            }

        case .letters:
            let prefix = currentWord()
            if prefix.isEmpty {
                // 预测读的是本地 bigram，量小，留在主线程避免和 record 抢字典
                let nexts = predictor.nextWords(after: lastWord, limit: 3)
                englishCandidates = nexts
                englishShowingNextWord = true
                candidateBar.set(pinyin: [], items: nexts,
                                 highlightFirst: false,
                                 showsChevron: false,
                                 showsDividers: true)
            } else {
                workQueue.async { [weak self] in
                    guard let self = self else { return }
                    let suggestions = self.english.suggestions(prefix: prefix, limit: 3)
                    DispatchQueue.main.async {
                        guard generation == self.barGeneration else { return }
                        self.englishCandidates = suggestions
                        self.englishShowingNextWord = false
                        self.candidateBar.set(pinyin: [], items: suggestions,
                                              highlightFirst: false,
                                              showsChevron: false,
                                              showsDividers: true)
                    }
                }
            }

        default:
            englishCandidates = []
            candidateBar.set(pinyin: [], items: [])
        }
    }

    // MARK: - 上下文

    private func currentWord() -> String {
        let context = delegate?.keyboardContextBefore() ?? ""
        var result = ""
        for ch in context.reversed() {
            if ch.isLetter { result = String(ch) + result } else { break }
        }
        return result
    }

    private func updateShiftAutomatically() {
        guard currentLayer == .letters, shiftState != 2 else { return }
        let context = delegate?.keyboardContextBefore() ?? ""
        var lastChar: Character? = nil
        for ch in context.reversed() {
            if ch == " " { continue }
            lastChar = ch
            break
        }
        let shouldShift = (lastChar == nil) || lastChar == "\n" || lastChar == "." || lastChar == "!"
            || lastChar == "?" || lastChar == ":"
        let newState = shouldShift ? 1 : 0
        if shiftState != newState {
            shiftState = newState
            updateShiftUI()
        }
    }

    /// 只更新键面文字 / 图标，不重建视图
    private func updateShiftUI() {
        let isLetters = (currentLayer == .letters)
        for button in keyButtons {
            switch button.action {
            case .text(let text):
                if isLetters, text.count == 1, text.allSatisfy({ $0.isLetter }) {
                    button.setTitle(shiftState > 0 ? text.uppercased() : text.lowercased())
                }
            case .shift:
                button.setSymbol(shiftState == 2 ? "capslock.fill" : "shift.fill")
            default:
                break
            }
        }
    }

    /// 宿主换了输入框，"发送/换行/确认"文案与配色跟着变
    func refreshReturnKeyLabel() {
        let desired: KeySpec = (currentLayer == .chinese)
            ? confirmSpec()
            : returnSpec(primaryWhenCustom: true)
        let desiredPrimary = (desired.style == .primary)
        for button in keyButtons where button.action == .newline {
            if (button.currentStyle == .primary) != desiredPrimary {
                reloadKeys()
                return
            }
            button.setTitle(desired.label)
        }
    }

    /// 文档内容变化（光标移动、外部输入）时同步联想
    func syncFromDocument() {
        refreshReturnKeyLabel()
        guard currentLayer == .letters else { return }
        updateShiftAutomatically()
        refreshBar()
    }

    func reloadForNewDocument() {
        composition = ""
        groups = []
        groupIndex = 0
        lastWord = ""
        if currentLayer == .letters {
            updateShiftAutomatically()
        }
        refreshBar()
    }
}
