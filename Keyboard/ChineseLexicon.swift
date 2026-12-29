import Foundation

/// 中文用户词典：记住你真正上屏过的词，下次同一个拼音数字键把它顶到前面。
/// 只存「拼音数字键 -> 词 -> 次数」，条数有上限；数据写在键盘扩展自己的容器里（不需要 App Group）。
/// 写入跟 Predictor 一样做防抖，避免每次选词都同步落盘。
final class ChineseLexicon {

    private var map: [String: [String: Int]] = [:]
    private let defaultsKey = "harkey.lexicon.v1"
    private let maxKeys = 400
    private let maxWordsPerKey = 8

    private var dirty = false
    private var pendingCount = 0
    private var flushTimer: Timer?
    private let idleDelay: TimeInterval = 2.0
    private let maxPending = 6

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
        for (key, value) in raw {
            guard let words = value as? [String: Any] else { continue }
            var counts: [String: Int] = [:]
            for (word, count) in words {
                if let number = count as? NSNumber {
                    counts[word] = number.intValue
                }
            }
            if !counts.isEmpty {
                parsed[key] = counts
            }
        }
        map = parsed
    }

    private func save() {
        let snapshot = map
        let key = defaultsKey
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: []) else { return }
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// 给候选引擎用的快照：值类型，跨线程传不会有竞争
    func snapshot() -> [String: [String: Int]] {
        return map
    }

    func record(key: String, word: String) {
        guard !key.isEmpty, !word.isEmpty, word.count <= 8 else { return }
        var words = map[key] ?? [:]
        words[word] = (words[word] ?? 0) + 1
        if words.count > maxWordsPerKey {
            let kept = words.sorted { $0.value > $1.value }.prefix(maxWordsPerKey)
            words = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        map[key] = words

        if map.count > maxKeys {
            let keptKeys = map.sorted { total($0.value) > total($1.value) }.prefix(maxKeys)
            map = Dictionary(uniqueKeysWithValues: keptKeys.map { ($0.key, $0.value) })
        }

        dirty = true
        pendingCount += 1
        if pendingCount >= maxPending {
            flush()
        } else {
            flushTimer?.invalidate()
            flushTimer = Timer.scheduledTimer(withTimeInterval: idleDelay, repeats: false) { [weak self] _ in
                self?.flush()
            }
        }
    }

    func flush() {
        flushTimer?.invalidate()
        flushTimer = nil
        guard dirty else { return }
        dirty = false
        pendingCount = 0
        save()
    }

    private func total(_ dict: [String: Int]) -> Int {
        var sum = 0
        for value in dict.values { sum += value }
        return sum
    }
}
