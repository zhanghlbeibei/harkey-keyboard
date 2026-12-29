# -*- coding: utf-8 -*-
"""把 Rime 拼音词库 / 英文词频表 预处理成键盘运行时可 mmap 的紧凑文本格式。

输出（Keyboard/Resources/）:
  pinyin.txt     key\tword\tfreq        key = 音节用空格连接，按 key 升序、同 key 内 freq 降序
  syllables.txt  syllable\tweight
  en.txt         word\tfreq            按 word 升序
"""
import os
import sys
from collections import defaultdict

SRC_PY = os.environ.get("PY_SRC", r"C:\Users\Haron\AppData\Local\Temp\py.yaml")
SRC_EN = os.environ.get("EN_SRC", r"C:\Users\Haron\AppData\Local\Temp\en10k.txt")
OUT = os.environ.get("OUT_DIR", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Keyboard", "Resources"))

FUZZY = [("zh", "z"), ("ch", "c"), ("sh", "s")]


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


def fuzzy_variants(syls):
    """zh/ch/sh 模糊音：生成同一数字序列的别名键。"""
    variants = {tuple(syls)}
    for old, new in FUZZY:
        current = list(variants)
        for v in current:
            if any(s.startswith(old) for s in v):
                variants.add(tuple(new + s[len(old):] if s.startswith(old) else s for s in v))
    return variants


def main():
    entries = parse_pinyin_dict(SRC_PY)
    print("parsed entries:", len(entries))

    merged = {}
    for (key, word), freq in entries.items():
        merged[(key, word)] = max(merged.get((key, word), 0), freq)
        for var in fuzzy_variants(key.split(" ")):
            if len(var) != len(key.split(" ")):
                continue
            vkey = " ".join(var)
            if vkey == key:
                continue
            f = max(1, int(freq * 0.9))
            merged[(vkey, word)] = max(merged.get((vkey, word), 0), f)

    rows = sorted(merged.items(), key=lambda kv: (kv[0][0], -kv[1]))
    print("rows after fuzzy alias:", len(rows))

    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "pinyin.txt"), "w", encoding="utf-8", newline="\n") as f:
        for (key, word), freq in rows:
            f.write("%s\t%s\t%d\n" % (key, word, freq))

    syl_weight = defaultdict(int)
    for (key, word), freq in merged.items():
        for s in key.split(" "):
            syl_weight[s] += freq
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

    for name in ("pinyin.txt", "syllables.txt", "en.txt"):
        p = os.path.join(OUT, name)
        print(name, round(os.path.getsize(p) / 1024.0, 1), "KB")


if __name__ == "__main__":
    main()
