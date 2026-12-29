import Foundation

/// 英文引擎：词频词典（前缀联想 + 拼写纠正）
final class EnglishEngine {

    private var words: [String] = []
    private var freqs: [Int] = []
    private var wordSet: Set<String> = []
    private(set) var isLoaded = false

    func loadIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let url = Bundle(for: EnglishEngine.self).url(forResource: "en", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        var ws: [String] = []
        var fs: [Int] = []
        ws.reserveCapacity(12_000)
        fs.reserveCapacity(12_000)
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard parts.count == 2, let f = Int(parts[1]) else { continue }
            ws.append(String(parts[0]))
            fs.append(f)
        }
        words = ws
        freqs = fs
        wordSet = Set(ws)
    }

    private func index(of word: String) -> Int? {
        var lo = 0
        var hi = words.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if words[mid] < word {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        if lo < words.count && words[lo] == word { return lo }
        return nil
    }

    func isWord(_ word: String) -> Bool {
        loadIfNeeded()
        return wordSet.contains(word.lowercased())
    }

    /// 前缀联想，按词频排序
    func suggestions(prefix: String, limit: Int = 3) -> [String] {
        loadIfNeeded()
        let p = prefix.lowercased()
        guard !p.isEmpty else { return [] }

        var lo = 0
        var hi = words.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if words[mid] < p {
                lo = mid + 1
            } else {
                hi = mid
            }
        }

        var found: [(String, Int)] = []
        var i = lo
        var scanned = 0
        while i < words.count && scanned < 600 && found.count < 200 {
            let w = words[i]
            if !w.hasPrefix(p) { break }
            if w != p { found.append((w, freqs[i])) }
            i += 1
            scanned += 1
        }
        found.sort { $0.1 > $1.1 }
        return found.prefix(limit).map { $0.0 }
    }

    /// 拼写纠正：编辑距离 1（必要时 2）内词频最高的词
    func autocorrect(_ word: String) -> String? {
        loadIfNeeded()
        let w = word.lowercased()
        guard w.count >= 3, w.count <= 14 else { return nil }
        if wordSet.contains(w) { return nil }

        var candidates = Set<String>()
        for variant in edits1(w) where wordSet.contains(variant) {
            candidates.insert(variant)
        }
        if candidates.isEmpty && w.count <= 6 {
            for first in edits1(w) {
                for second in edits1(first) where wordSet.contains(second) {
                    candidates.insert(second)
                }
            }
        }
        guard !candidates.isEmpty else { return nil }

        var best: String? = nil
        var bestFreq = -1
        for c in candidates {
            guard let idx = index(of: c) else { continue }
            if freqs[idx] > bestFreq {
                bestFreq = freqs[idx]
                best = c
            }
        }
        return best
    }

    private let alphabet = Array("abcdefghijklmnopqrstuvwxyz")

    private func edits1(_ word: String) -> Set<String> {
        let chars = Array(word)
        var out = Set<String>()
        out.reserveCapacity(200)
        for i in 0...chars.count {
            if i < chars.count {
                var deleted = chars
                deleted.remove(at: i)
                out.insert(String(deleted))
                if i < chars.count - 1 {
                    var swapped = chars
                    swapped.swapAt(i, i + 1)
                    out.insert(String(swapped))
                }
                for letter in alphabet {
                    var replaced = chars
                    replaced[i] = letter
                    out.insert(String(replaced))
                }
            }
            for letter in alphabet {
                var inserted = chars
                inserted.insert(letter, at: i)
                out.insert(String(inserted))
            }
            if out.count > 4000 { break }
        }
        return out
    }
}
