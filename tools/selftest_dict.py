# -*- coding: utf-8 -*-
"""用 Python 复刻 ChineseEngine 的候选算法，验证词库索引（全拼 / 模糊音 / 简拼）是否真的能出词。
用途：本地没有 Swift 编译器，先在这里把同一套 lattice + 二分查找 + 打分跑通，
      再按完全相同的逻辑改 Keyboard/ChineseEngine.swift。
运行：python tools\\selftest_dict.py [数字串 ...]
"""
import bisect
import os
import sys

RES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Keyboard", "Resources")

T9 = {}
for _letters, _digit in (("abc", "2"), ("def", "3"), ("ghi", "4"), ("jkl", "5"),
                         ("mno", "6"), ("pqrs", "7"), ("tuv", "8"), ("wxyz", "9")):
    for _ch in _letters:
        T9[_ch] = _digit
T9["v"] = "8"

INITIAL_FUZZY = (("zh", "z"), ("ch", "c"), ("sh", "s"))
FINAL_FUZZY = (("iang", "ian"), ("uang", "uan"), ("ang", "an"), ("eng", "en"), ("ing", "in"))


def fuzzy(syllable):
    s = syllable
    for old, new in INITIAL_FUZZY:
        if s.startswith(old):
            s = new + s[len(old):]
            break
    for old, new in FINAL_FUZZY:
        if s.endswith(old):
            s = s[:-len(old)] + new
            break
    return s


def digits_of(syllable):
    out = []
    for ch in syllable:
        d = T9.get(ch)
        if d is None:
            return ""
        out.append(d)
    return "".join(out)


class Store:
    """严格照 PinyinStore.swift 的等价行为：按字节升序，同 key 内 freq 降序"""

    def __init__(self, name):
        self.keys = []
        self.rows = []
        path = os.path.join(RES, name)
        with open(path, "rb") as f:
            for line in f.read().split(b"\n"):
                if not line:
                    continue
                parts = line.split(b"\t")
                if len(parts) < 3:
                    continue
                self.keys.append(parts[0].decode("utf-8"))
                self.rows.append((parts[1].decode("utf-8"), int(parts[2])))

    def exact(self, key, limit):
        lo = bisect.bisect_left(self.keys, key)
        hits = []
        i = lo
        while i < len(self.keys) and len(hits) < limit:
            if self.keys[i] != key:
                break
            hits.append(self.rows[i])
            i += 1
        return hits

    def prefix(self, prefix, limit, max_scan=900):
        lo = bisect.bisect_left(self.keys, prefix)
        hits = []
        i = lo
        scanned = 0
        while i < len(self.keys) and scanned < max_scan:
            if not self.keys[i].startswith(prefix):
                break
            hits.append(self.rows[i])
            i += 1
            scanned += 1
        if len(hits) > limit:
            hits.sort(key=lambda r: -r[1])
            hits = hits[:limit]
        return hits


def load_syllables():
    table = {}
    with open(os.path.join(RES, "syllables.txt"), encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if not parts or not parts[0]:
                continue
            syl = parts[0]
            d = digits_of(syl)
            if d:
                table.setdefault(d, []).append(syl)
    return table


FULL = Store("pyidx.txt")
ABBREV = Store("abbrev.txt")
DIGITS = load_syllables()


def groups(digits, limit=9, max_groups=6, max_paths=80, max_syl=9):
    if not digits:
        return []
    chars = list(digits)
    paths = []
    partials_flag = []

    def dfs(start, acc):
        if len(paths) >= max_paths:
            return
        if start == len(chars):
            if acc:
                paths.append(tuple(acc))
                partials_flag.append(False)
            return
        if len(acc) >= max_syl:
            return
        rest = "".join(chars[start:])
        # 末音节没输完：只在已经敲定前面音节的情况下去猜（acc 为空时纯猜一个长词，噪声太大）
        seen_partial = []
        if acc:
            for key, syls in DIGITS.items():
                if len(key) > len(rest) and key.startswith(rest):
                    seen_partial.extend(syls[:2])
        for syl in seen_partial[:8]:
            paths.append(tuple(acc + [syl]))
            partials_flag.append(True)
        options = []
        length = min(len(chars) - start, 6)
        while length >= 1:
            sub = "".join(chars[start:start + length])
            if sub in DIGITS:
                for syl in DIGITS[sub][:6]:
                    options.append((syl, length))
            length -= 1
        for syl, consume in options:
            dfs(start + consume, acc + [syl])

    dfs(0, [])

    merged = {}
    best_display, best_score = digits, -1.0
    per_path = []
    for index, path in enumerate(paths):
        key = " ".join(digits_of(fuzzy(s)) for s in path)
        if not key or "  " in key:
            continue
        hits = FULL.prefix(key, 20) if partials_flag[index] else FULL.exact(key, 20)
        if partials_flag[index]:
            # 末音节是"猜"的，权重压低，别把用户没输完的长词顶到前面
            discount = 0.5
        else:
            discount = 1.0 if index == 0 else (0.85 if index < 3 else 0.7)
        local = {}
        local_best = -1.0
        for word, freq in hits:
            score = freq * (1.0 + 0.08 * len(word)) * discount
            if score > local.get(word, -1):
                local[word] = score
            if score > merged.get(word, -1):
                merged[word] = score
            if score > local_best:
                local_best = score
        display = "'".join(path)
        if local_best > best_score:
            best_score, best_display = local_best, display
        if local:
            ranked = sorted(local.items(), key=lambda kv: -kv[1])[:limit]
            per_path.append((display, [w for w, _ in ranked]))

    # 简拼：输入的数字串直接去首字母索引里查（精确命中优先，3 位以上才吃前缀）
    abbrev_words = []
    if 2 <= len(digits) <= 5:
        seen = set()
        hits = [(w, f, 0.7) for w, f in ABBREV.exact(digits, 12)]
        if len(digits) >= 3:
            hits += [(w, f, 0.6) for w, f in ABBREV.prefix(digits, 12)]
        for word, freq, weight in hits:
            if word in seen:
                continue
            seen.add(word)
            score = freq * weight * (1.0 + 0.05 * len(word))
            if score > merged.get(word, -1):
                merged[word] = score
            abbrev_words.append((word, score))

    result = []
    ranked = sorted(merged.items(), key=lambda kv: -kv[1])[:limit]
    if ranked:
        result.append((best_display, [w for w, _ in ranked]))
    seen_display = {result[0][0]} if result else set()
    for display, words in per_path:
        if len(result) >= max_groups:
            break
        if display in seen_display:
            continue
        seen_display.add(display)
        result.append((display, words))
    return result, abbrev_words


SAMPLES = [
    ("64", "打 ni（期望 你 / 你好）"),
    ("64426", "打 nihao（期望 你好 第一）"),
    ("426", "打 hao（期望 好）"),
    ("9664", "打 zong（期望 总 / 中：zhong 的模糊音）"),
    ("94664", "打 zhong（期望 中）"),
    ("644", "打 nih 未输完（期望 你好 出现）"),
    ("976", "简拼 wsm（期望 为什么）"),
    ("2497", "简拼 bhys（期望 不好意思）"),
    ("66", "简拼 nm（期望 你们 / 那么）"),
    ("934743663", "全拼 weishenme（期望 为什么）"),
]


def main():
    inputs = sys.argv[1:]
    samples = [(d, "自定义") for d in inputs] if inputs else SAMPLES
    for digits, note in samples:
        result, abbrev_words = groups(digits)
        top = result[0][1] if result else []
        print("\n=== %s  (%s)" % (digits, note))
        print("   top9:", " ".join(top))
        if abbrev_words:
            print("   简拼命中:", " ".join(w for w, _ in sorted(abbrev_words, key=lambda kv: -kv[1])[:6]))
        if len(result) > 1:
            print("   选拼音组:", " | ".join("%s: %s" % (d, " ".join(ws[:4])) for d, ws in result[1:4]))


if __name__ == "__main__":
    main()
