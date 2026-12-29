import Foundation

/// 中文九宫格拼音引擎：数字串 -> 多套音节切分 -> 候选词分组
///
/// 词库侧（见 tools/build_dict.py）已经把每条词条压成"模糊音归一化后的九宫格数字键"，
/// 所以 zh/z、ch/c、sh/s、ang/an、eng/en、ing/in 在同一个 key 上自然汇合：
/// 输 zong 和输 zhong 拿到的是同一批候选。
/// 另外备了一份"首字母数字键"索引，用来做简拼（nh -> 你好，wsm -> 为什么）。
final class ChineseEngine {

    struct Group {
        var display: String
        var candidates: [String]
    }

    private let store = PinyinStore()
    private let abbrevStore = PinyinStore()
    private var digitIndex: [String: [String]] = [:]
    private var ready = false

    /// 模糊音：声母 zh/ch/sh -> z/c/s
    private static let initialFuzzy: [(String, String)] = [("zh", "z"), ("ch", "c"), ("sh", "s")]
    /// 模糊音：韵母，长优先
    private static let finalFuzzy: [(String, String)] = [
        ("iang", "ian"), ("uang", "uan"), ("ang", "an"), ("eng", "en"), ("ing", "in")
    ]

    func warmUp() {
        loadIfNeeded()
    }

    private func loadIfNeeded() {
        guard !ready else { return }
        store.load(resource: "pyidx")
        abbrevStore.load(resource: "abbrev")
        guard let url = Bundle(for: ChineseEngine.self).url(forResource: "syllables", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            ready = true
            return
        }
        var map: [String: [String]] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard let first = parts.first else { continue }
            let syllable = String(first)
            let digits = ChineseEngine.t9Digits(syllable)
            guard !digits.isEmpty else { continue }
            map[digits, default: []].append(syllable)
        }
        digitIndex = map
        ready = true
    }

    /// 模糊音归一化（词库构建与查询必须用同一套规则）
    static func fuzzySyllable(_ syllable: String) -> String {
        var result = syllable
        for (old, new) in initialFuzzy {
            if result.hasPrefix(old) {
                result = new + String(result.dropFirst(old.count))
                break
            }
        }
        for (old, new) in finalFuzzy {
            if result.hasSuffix(old) {
                result = String(result.dropLast(old.count)) + new
                break
            }
        }
        return result
    }

    /// 音节 -> 词库 key 片段（模糊音归一化后再转九宫格数字）
    static func keyDigits(_ syllable: String) -> String {
        return t9Digits(fuzzySyllable(syllable))
    }

    static func t9Digits(_ text: String) -> String {
        var out = ""
        for ch in text.lowercased() {
            switch ch {
            case "a", "b", "c": out.append("2")
            case "d", "e", "f": out.append("3")
            case "g", "h", "i": out.append("4")
            case "j", "k", "l": out.append("5")
            case "m", "n", "o": out.append("6")
            case "p", "q", "r", "s": out.append("7")
            case "t", "u", "v": out.append("8")
            case "w", "x", "y", "z": out.append("9")
            default: return ""
            }
        }
        return out
    }

    /// 第 0 组是"全部切分合并后的最优候选"，之后每组对应一套具体切分（供「选拼音」键切换）
    /// userBoost：用户词典快照（拼音数字键 -> 词 -> 次数），用于把用户选过的词顶到前面
    func groups(forDigits digits: String,
                limit: Int = 9,
                maxGroups: Int = 6,
                userBoost: [String: [String: Int]] = [:]) -> [Group] {
        loadIfNeeded()
        guard !digits.isEmpty else { return [] }

        let chars = Array(digits)
        var paths: [[String]] = []
        var partialFlags: [Bool] = []
        let maxPaths = 80
        let maxSyllables = 9

        func dfs(_ start: Int, _ acc: [String]) {
            if paths.count >= maxPaths { return }
            if start == chars.count {
                if !acc.isEmpty {
                    paths.append(acc)
                    partialFlags.append(false)
                }
                return
            }
            if acc.count >= maxSyllables { return }

            let remaining = chars.count - start
            let rest = String(chars[start...])

            // 末音节还没输完：只在前面已有确定音节时去猜，避免"输两位就把长词顶上来了"
            if !acc.isEmpty {
                var partials: [String] = []
                for (key, syllables) in digitIndex where key.count > rest.count && key.hasPrefix(rest) {
                    partials.append(contentsOf: syllables.prefix(2))
                }
                for syllable in partials.prefix(8) {
                    paths.append(acc + [syllable])
                    partialFlags.append(true)
                }
            }

            var options: [(String, Int)] = []
            var length = min(remaining, 6)
            while length >= 1 {
                let sub = String(chars[start..<(start + length)])
                if let syllables = digitIndex[sub] {
                    for syllable in syllables.prefix(6) {
                        options.append((syllable, length))
                    }
                }
                length -= 1
            }
            for (syllable, consume) in options {
                dfs(start + consume, acc + [syllable])
            }
        }

        dfs(0, [])

        var mergedScores: [String: Double] = [:]
        var bestPathDisplay = digits
        var bestPathScore = -1.0
        var perPathGroups: [Group] = []

        for (index, path) in paths.enumerated() {
            guard index < partialFlags.count else { continue }

            var keyParts: [String] = []
            var broken = false
            for syllable in path {
                let d = ChineseEngine.keyDigits(syllable)
                if d.isEmpty {
                    broken = true
                    break
                }
                keyParts.append(d)
            }
            if broken { continue }
            let key = keyParts.joined(separator: " ")

            let isPartial = partialFlags[index]
            let hits = isPartial
                ? store.prefixLookup(prefix: key, limit: 20)
                : store.exactLookup(key: key, limit: 20)
            let discount: Double = isPartial ? 0.5 : (index == 0 ? 1.0 : (index < 3 ? 0.85 : 0.7))

            var localScores: [String: Double] = [:]
            var localBest = -1.0
            for hit in hits {
                if hit.word.isEmpty { continue }
                let bonus = 1.0 + 0.08 * Double(hit.word.count)
                let score = Double(hit.freq) * bonus * discount
                if score > (localScores[hit.word] ?? -1) {
                    localScores[hit.word] = score
                }
                if score > (mergedScores[hit.word] ?? -1) {
                    mergedScores[hit.word] = score
                }
                if score > localBest { localBest = score }
            }

            // 用户词典：这个拼音键上你选过的词，直接给到最高权重
            if let boost = userBoost[key] {
                for (word, count) in boost {
                    let score = 400_000.0 + Double(max(count, 1)) * 20_000.0
                    if score > (localScores[word] ?? -1) {
                        localScores[word] = score
                    }
                    if score > (mergedScores[word] ?? -1) {
                        mergedScores[word] = score
                    }
                    if score > localBest { localBest = score }
                }
            }

            let display = path.joined(separator: "'")
            if localBest > bestPathScore {
                bestPathScore = localBest
                bestPathDisplay = display
            }
            if !localScores.isEmpty {
                let sorted = localScores.sorted { $0.value > $1.value }.prefix(limit).map { $0.key }
                perPathGroups.append(Group(display: display, candidates: sorted))
            }
        }

        // 简拼：拿输入的数字串直接查首字母索引（nh -> 你好 / 976 -> 为什么）
        if digits.count >= 2 && digits.count <= 5 {
            var seen = Set<String>()
            func absorb(_ hits: [PinyinStore.Hit], weight: Double) {
                for hit in hits {
                    if hit.word.isEmpty || seen.contains(hit.word) { continue }
                    seen.insert(hit.word)
                    let score = Double(hit.freq) * weight * (1.0 + 0.05 * Double(hit.word.count))
                    if score > (mergedScores[hit.word] ?? -1) {
                        mergedScores[hit.word] = score
                    }
                }
            }
            absorb(abbrevStore.exactLookup(key: digits, limit: 12), weight: 0.7)
            if digits.count >= 3 {
                absorb(abbrevStore.prefixLookup(prefix: digits, limit: 12), weight: 0.6)
            }
        }

        var result: [Group] = []
        let merged = mergedScores.sorted { $0.value > $1.value }.prefix(limit).map { $0.key }
        if !merged.isEmpty {
            result.append(Group(display: bestPathDisplay, candidates: merged))
        }

        var seenDisplay = Set(result.map { $0.display })
        for group in perPathGroups {
            if result.count >= maxGroups { break }
            if seenDisplay.contains(group.display) { continue }
            seenDisplay.insert(group.display)
            result.append(group)
        }
        return result
    }
}
