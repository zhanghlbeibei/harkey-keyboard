# -*- coding: utf-8 -*-
"""把 Rime 拼音词库 / 英文词频表 预处理成键盘运行时可 mmap 的紧凑文本格式。

输出（Keyboard/Resources/）:
  pyidx.txt      digits\tword\tfreq   digits = 每个音节先做模糊音归一化再转九宫格数字，空格分隔
  abbrev.txt     digits\tword\tfreq   digits = 每个音节首字母直接转九宫格数字（简拼）
  syllables.txt  syllable\tweight
  en.txt         word\tfreq           按 word 升序

为什么要转成数字键：
  九宫格本身就是"数字 → 音节"的多对一，把词库也压成数字键后，模糊音（zh/z、ang/an、
  eng/en、ing/in、ch/c、sh/s）和全拼/混拼在同一个 key 上自然汇合，不需要额外变体膨胀。
"""
import os
import sys
from collections import defaultdict

SRC_PY = os.environ.get("PY_SRC", r"C:\Users\Haron\AppData\Local\Temp\py.yaml")
SRC_EN = os.environ.get("EN_SRC", r"C:\Users\Haron\AppData\Local\Temp\en10k.txt")
OUT = os.environ.get("OUT_DIR", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Keyboard", "Resources"))

# 九宫格映射
T9 = {}
for _letters, _digit in (("abc", "2"), ("def", "3"), ("ghi", "4"), ("jkl", "5"),
                         ("mno", "6"), ("pqrs", "7"), ("tuv", "8"), ("wxyz", "9")):
    for _ch in _letters:
        T9[_ch] = _digit
T9["v"] = "8"  # ü 的常见写法

# 模糊音归一化：声母 zh/ch/sh → z/c/s；韵母长优先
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


def parse_pinyin_dict(path):
    entries = {}
    with open(path, encoding="utf-8") as f:
        started = False
        for line in f:
            line = line.rstrip("\n")
            if not started:
                if line.strip() == "...":
                    started = True
                continue
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            word = parts[0].strip()
            syl = parts[1].strip().lower()
            freq = 1
            if len(parts) >= 3:
                try:
                    freq = int(float(parts[2]))
                except ValueError:
                    freq = 1
            if not word or not syl:
                continue
            if len(word) > 8:
                continue
            syls = [s for s in syl.split() if s]
            if not syls or len(syls) != len(word):
                # 拼音音节数与字数不一致的词条直接丢掉，避免错位
                continue
            key = " ".join(syls)
            k = (key, word)
            if k not in entries or entries[k] < freq:
                entries[k] = freq
    return entries


def main():
    entries = parse_pinyin_dict(SRC_PY)
    print("parsed entries:", len(entries))

    # 全拼键（模糊音归一化 + 九宫格数字）
    full = {}
    # 简拼键（首字母九宫格数字）
    abbrev = {}
    syl_weight = defaultdict(int)

    skipped = 0
    for (key, word), freq in entries.items():
        syls = key.split(" ")
        full_digits = []
        abbrev_digits = []
        ok = True
        for s in syls:
            f = fuzzy(s)
            d = digits_of(f)
            a = T9.get(f[0], "")
            if not d or not a:
                ok = False
                break
            full_digits.append(d)
            abbrev_digits.append(a)
            syl_weight[s] += freq
        if not ok:
            skipped += 1
            continue

        fkey = " ".join(full_digits)
        old = full.get((fkey, word), 0)
        if freq > old:
            full[(fkey, word)] = freq

        akey = "".join(abbrev_digits)
        old = abbrev.get((akey, word), 0)
        # 简拼是"少打几个键"，同分时略降权，让全拼结果排在前面
        weighted = max(1, int(freq * 0.9))
        if weighted > old:
            abbrev[(akey, word)] = weighted

    print("skipped (非纯拼音):", skipped)

    os.makedirs(OUT, exist_ok=True)

    full_rows = sorted(full.items(), key=lambda kv: (kv[0][0], -kv[1]))
    with open(os.path.join(OUT, "pyidx.txt"), "w", encoding="utf-8", newline="\n") as f:
        for (k, word), freq in full_rows:
            f.write("%s\t%s\t%d\n" % (k, word, freq))
    print("pyidx rows:", len(full_rows))

    # 简拼只保留 2~5 个音节（单字没必要做简拼，长句简拼几乎没人用）
    abbrev_rows = []
    for (k, word), freq in abbrev.items():
        if len(k) < 2 or len(k) > 5:
            continue
        abbrev_rows.append(((k, word), freq))
    abbrev_rows.sort(key=lambda kv: (kv[0][0], -kv[1]))
    with open(os.path.join(OUT, "abbrev.txt"), "w", encoding="utf-8", newline="\n") as f:
        for (k, word), freq in abbrev_rows:
            f.write("%s\t%s\t%d\n" % (k, word, freq))
    print("abbrev rows:", len(abbrev_rows))

    with open(os.path.join(OUT, "syllables.txt"), "w", encoding="utf-8", newline="\n") as f:
        for s, w in sorted(syl_weight.items(), key=lambda kv: -kv[1]):
            f.write("%s\t%d\n" % (s, w))
    print("syllables:", len(syl_weight))

    # 英文
    words = []
    with open(SRC_EN, encoding="utf-8") as f:
        for line in f:
            w = line.strip()
            if not w or not w.isalpha() or not w.isascii():
                continue
            words.append(w.lower())
    seen = set()
    uniq = []
    for w in words:
        if w in seen:
            continue
        seen.add(w)
        uniq.append(w)
    n = len(uniq)
    with open(os.path.join(OUT, "en.txt"), "w", encoding="utf-8", newline="\n") as f:
        for ranked in sorted(((w, n - i) for i, w in enumerate(uniq)), key=lambda kv: kv[0]):
            f.write("%s\t%d\n" % ranked)
    print("english words:", n)

    for name in ("pyidx.txt", "abbrev.txt", "syllables.txt", "en.txt"):
        p = os.path.join(OUT, name)
        print(name, round(os.path.getsize(p) / 1024.0, 1), "KB")


if __name__ == "__main__":
    main()
