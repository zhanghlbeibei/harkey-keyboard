import Foundation

/// 中文九宫格拼音引擎：数字串 -> 多套音节切分 -> 候选词分组
final class ChineseEngine {

    struct Group {
        var display: String
        var candidates: [String]
    }

    private let store = PinyinStore()
    private var digitIndex: [String: [String]] = [:]
    private var ready = false

    func warmUp() {
        loadIfNeeded()
    }

    private func loadIfNeeded() {
        guard !ready else { return }
        store.load()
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
    func groups(forDigits digits: String, limit: Int = 24, maxGroups: Int = 6) -> [Group] {
        loadIfNeeded()
        guard !digits.isEmpty else { return [] }

        let chars = Array(digits)
        var paths: [[String]] = []
        var partialFlags: [Bool] = []

        func dfs(_ start: Int, _ acc: [String]) {
            if paths.count >= 40 { return }
            if start == chars.count {
                if !acc.isEmpty {
                    paths.append(acc)
                    partialFlags.append(false)
                }
                return
            }
            if acc.count >= 7 { return }
            let remaining = chars.count - start

            // 末音节还没输完：剩余数字是某个音节数字的前缀
            var partials: [String] = []
            let rest = String(chars[start...])
            for (key, syllables) in digitIndex where key.count > rest.count && key.hasPrefix(rest) {
                for syllable in syllables.prefix(2) {
                    partials.append(syllable)
                }
            }
            for syllable in partials.prefix(5) {
                paths.append(acc + [syllable])
                partialFlags.append(true)
            }

            var options: [(String, Int)] = []
            var length = min(remaining, 6)
            while length >= 1 {
                let sub = String(chars[start..<(start + length)])
                if let syllables = digitIndex[sub] {
                    for syllable in syllables.prefix(4) {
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
            let key = path.joined(separator: " ")
            let hits = partialFlags[index]
                ? store.prefixLookup(prefix: key, limit: 20)
                : store.exactLookup(key: key, limit: 20)
            let discount: Double = index == 0 ? 1.0 : (index < 3 ? 0.85 : 0.7)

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

        var result: [Group] = []
        let merged = mergedScores.sorted { $0.value > $1.value }.prefix(limit).map { $0.key }
        if !merged.isEmpty {
            result.append(Group(display: bestPathDisplay, candidates: merged))
        }

        var seen = Set(result.map { $0.display })
        for group in perPathGroups {
            if result.count >= maxGroups { break }
            if seen.contains(group.display) { continue }
            seen.insert(group.display)
            result.append(group)
        }
        return result
    }
}
