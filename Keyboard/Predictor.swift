import Foundation

/// 本地学习模型：记录用户在键盘上实际输入的词对，用于下一词预测。
/// 数据存在键盘扩展自己的容器里（不需要 App Group，自签名也能用）。
final class Predictor {

    private var map: [String: [String: Int]] = [:]
    private let defaultsKey = "harkey.bigram.v1"
    private let maxPrevs = 400
    private let maxNextsPerPrev = 16

    init() {
        load()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let raw = object as? [String: Any] else {
            return
        }
        var parsed: [String: [String: Int]] = [:]
        for (prev, value) in raw {
            guard let nexts = value as? [String: Any] else { continue }
            var counts: [String: Int] = [:]
            for (word, count) in nexts {
                if let number = count as? NSNumber {
                    counts[word] = number.intValue
                }
            }
            if !counts.isEmpty {
                parsed[prev] = counts
            }
        }
        map = parsed
    }

    private func save() {
        guard let data = try? JSONSerialization.data(withJSONObject: map, options: []) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    func record(previous: String?, word: String) {
        let rawPrev = (previous ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawWord = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !rawPrev.isEmpty, !rawWord.isEmpty, rawPrev != rawWord else { return }
        var nexts = map[rawPrev] ?? [:]
        nexts[rawWord] = (nexts[rawWord] ?? 0) + 1
        if nexts.count > maxNextsPerPrev {
            let sorted = nexts.sorted { $0.value > $1.value }.prefix(maxNextsPerPrev)
            nexts = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
        }
        map[rawPrev] = nexts
        if map.count > maxPrevs {
            let sorted = map.sorted { total($0.value) > total($1.value) }.prefix(maxPrevs)
            map = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
        }
        save()
    }

    private func total(_ dict: [String: Int]) -> Int {
        var sum = 0
        for value in dict.values { sum += value }
        return sum
    }

    func nextWords(after previous: String?, limit: Int = 3) -> [String] {
        guard let prev = previous?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !prev.isEmpty, let nexts = map[prev], !nexts.isEmpty else {
            return []
        }
        return nexts.sorted { $0.value > $1.value }.prefix(limit).map { $0.key }
    }
}
