import Foundation

/// 拼音词库（内存映射 + 二分查找，避免键盘扩展一次性把 1.7MB 词库解析成对象）
/// 数据格式：每行 `key\tword\tfreq\n`，key 为空格分隔的音节，全局按 key 升序、同 key 内 freq 降序。
final class PinyinStore {

    struct Hit {
        let word: String
        let freq: Int
    }

    private var data: Data?
    private var offsets: [Int] = []
    private(set) var isLoaded = false

    func load(resource: String = "pinyin") {
        guard !isLoaded else { return }
        guard let url = Bundle(for: PinyinStore.self).url(forResource: resource, withExtension: "txt"),
              let d = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return
        }
        data = d

        var offs: [Int] = []
        offs.reserveCapacity(100_000)
        d.withUnsafeBytes { raw in
            guard let p = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let n = raw.count
            offs.append(0)
            var i = 0
            while i < n {
                if p[i] == 10 && i + 1 < n {
                    offs.append(i + 1)
                }
                i += 1
            }
        }
        offsets = offs
        isLoaded = true
    }

    // MARK: - 底层字节操作

    private func withBytes(_ body: (UnsafePointer<UInt8>, Int) -> Void) {
        guard let d = data else { return }
        d.withUnsafeBytes { raw in
            guard let p = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            body(p, raw.count)
        }
    }

    /// key 与给定字节串的整体比较
    private func compareKey(line: Int, to bytes: [UInt8]) -> Int {
        var result = 0
        let start = offsets[line]
        let lineEnd = line + 1 < offsets.count ? offsets[line + 1] : (data?.count ?? 0)
        withBytes { p, _ in
            var keyEnd = lineEnd
            var i = start
            while i < lineEnd {
                if p[i] == 9 {
                    keyEnd = i
                    break
                }
                i += 1
            }
            i = start
            var j = 0
            while i < keyEnd && j < bytes.count {
                if p[i] < bytes[j] {
                    result = -1
                    return
                }
                if p[i] > bytes[j] {
                    result = 1
                    return
                }
                i += 1
                j += 1
            }
            if i == keyEnd && j == bytes.count {
                result = 0
            } else if i == keyEnd {
                result = -1
            } else {
                result = 1
            }
        }
        return result
    }

    /// 0 = key 以给定字节串开头；-1 = key 小于；1 = key 大于且不共享前缀
    private func prefixCompare(line: Int, to bytes: [UInt8]) -> Int {
        var result = 1
        let start = offsets[line]
        let lineEnd = line + 1 < offsets.count ? offsets[line + 1] : (data?.count ?? 0)
        withBytes { p, _ in
            var keyEnd = lineEnd
            var i = start
            while i < lineEnd {
                if p[i] == 9 {
                    keyEnd = i
                    break
                }
                i += 1
            }
            i = start
            var j = 0
            while j < bytes.count {
                if i >= keyEnd {
                    result = -1
                    return
                }
                if p[i] < bytes[j] {
                    result = -1
                    return
                }
                if p[i] > bytes[j] {
                    result = 1
                    return
                }
                i += 1
                j += 1
            }
            result = 0
        }
        return result
    }

    private func record(at line: Int) -> (key: String, word: String, freq: Int)? {
        let start = offsets[line]
        let lineEnd = line + 1 < offsets.count ? offsets[line + 1] : (data?.count ?? 0)
        var key = ""
        var word = ""
        var freq = 0
        var ok = false
        withBytes { p, _ in
            var keyEnd = lineEnd
            var i = start
            while i < lineEnd {
                if p[i] == 9 {
                    keyEnd = i
                    break
                }
                i += 1
            }
            var wordEnd = lineEnd
            var k = keyEnd + 1
            while k < lineEnd {
                if p[k] == 9 {
                    wordEnd = k
                    break
                }
                k += 1
            }
            guard keyEnd > start, wordEnd > keyEnd else { return }
            key = String(decoding: UnsafeBufferPointer(start: p + start, count: keyEnd - start), as: UTF8.self)
            word = String(decoding: UnsafeBufferPointer(start: p + keyEnd + 1, count: wordEnd - keyEnd - 1), as: UTF8.self)
            var value = 0
            var m = wordEnd + 1
            while m < lineEnd {
                let c = p[m]
                if c < 48 || c > 57 { break }
                value = value * 10 + Int(c - 48)
                m += 1
            }
            freq = value
            ok = true
        }
        guard ok else { return nil }
        return (key, word, freq)
    }

    // MARK: - 查询

    func exactLookup(key: String, limit: Int) -> [Hit] {
        guard isLoaded, !key.isEmpty else { return [] }
        let bytes = Array(key.utf8)
        var lo = 0
        var hi = offsets.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if compareKey(line: mid, to: bytes) < 0 {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        var hits: [Hit] = []
        var i = lo
        while i < offsets.count && hits.count < limit {
            let cmp = compareKey(line: i, to: bytes)
            if cmp != 0 { break }
            if let rec = record(at: i) {
                hits.append(Hit(word: rec.word, freq: rec.freq))
            }
            i += 1
        }
        return hits
    }

    /// 前缀查询（用于末音节还没输完的情况），按词频取前 limit 个
    func prefixLookup(prefix: String, limit: Int) -> [Hit] {
        guard isLoaded, !prefix.isEmpty else { return [] }
        let bytes = Array(prefix.utf8)
        var lo = 0
        var hi = offsets.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if prefixCompare(line: mid, to: bytes) < 0 {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        var hits: [Hit] = []
        var i = lo
        var scanned = 0
        while i < offsets.count && scanned < 900 {
            let cmp = prefixCompare(line: i, to: bytes)
            if cmp > 0 { break }
            if cmp == 0, let rec = record(at: i) {
                hits.append(Hit(word: rec.word, freq: rec.freq))
            }
            i += 1
            scanned += 1
        }
        if hits.count > limit {
            hits.sort { $0.freq > $1.freq }
            return Array(hits.prefix(limit))
        }
        return hits
    }
}
