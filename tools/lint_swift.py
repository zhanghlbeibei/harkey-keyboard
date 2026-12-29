# -*- coding: utf-8 -*-
"""结构检查：括号配平 + 关键 API 残留检查（Swift 的轻量替代品，不能替代编译）"""
import glob
import os
import re
import sys

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
files = sorted(glob.glob(os.path.join(root, "Keyboard", "*.swift"))) + \
        sorted(glob.glob(os.path.join(root, "App", "*.swift")))

pairs = {")": "(", "]": "[", "}": "{"}
ok = True

for path in files:
    with open(path, encoding="utf-8") as f:
        src = f.read()
    stack = []
    i, n, line, state = 0, len(src), 1, "normal"
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
        if state == "string":
            if c == "\\":
                i += 2
                continue
            if c == '"':
                state = "normal"
            i += 1
            continue
        if state == "line":
            if c == "\n":
                state = "normal"
            i += 1
            continue
        if state == "block":
            if c == "*" and i + 1 < n and src[i + 1] == "/":
                state = "normal"
                i += 2
                continue
            i += 1
            continue
        if c == '"':
            state = "string"
            i += 1
            continue
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            state = "line"; i += 2; continue
        if c == "/" and i + 1 < n and src[i + 1] == "*":
            state = "block"; i += 2; continue
        if c in "([{":
            stack.append((c, line))
        elif c in ")]}":
            if not stack or stack[-1][0] != pairs[c]:
                print("BALANCE FAIL %s:%d 错配 %s" % (os.path.basename(path), line, c))
                ok = False
            else:
                stack.pop()
        i += 1
    if stack:
        for ch, ln in stack:
            print("BALANCE FAIL %s:%d 未闭合 %s" % (os.path.basename(path), ln, ch))
        ok = False

# 关键签名交叉检查
root_view = open(os.path.join(root, "Keyboard", "KeyboardRootView.swift"), encoding="utf-8").read()
keybutton = open(os.path.join(root, "Keyboard", "KeyButton.swift"), encoding="utf-8").read()
engine = open(os.path.join(root, "Keyboard", "ChineseEngine.swift"), encoding="utf-8").read()
candbar = open(os.path.join(root, "Keyboard", "CandidateBar.swift"), encoding="utf-8").read()
layouts = open(os.path.join(root, "Keyboard", "KeyboardLayouts.swift"), encoding="utf-8").read()

checks = []
checks.append(("ChineseEngine.groups 存在", "func groups(forDigits" in engine))
checks.append(("中/英切换有 ABC 标签", 'label: "ABC", style: .function' in root_view))
checks.append(("KeyButton 有 onLongPress", "var onLongPress" in keybutton))
checks.append(("KeyButton.setSymbol 带 pointSize", "func setSymbol(_ name: String, pointSize: CGFloat = 19)" in keybutton))
checks.append(("网格 5 列（中文层）", "KeyGrid(cells: cells, columns: 5, rows: 4)" in root_view))
checks.append(("候选栏两行 API", "func set(pinyin: [String]" in candbar))
checks.append(("候选子视图复用池", "private var chips: [CandidateChip]" in candbar))
checks.append(("中文层有 分隔 键", 'label: "分隔"' in root_view))
checks.append(("中文层有 选定 键", 'label: "选定"' in root_view))
checks.append(("中文层无翻页键", ".pageCandidates, symbol" not in root_view))
checks.append(("回车键支持实心蓝", "case primary" in layouts))
checks.append(("候选计算走后台队列", "workQueue.async" in root_view))
checks.append(("候选计算带序号丢弃", "guard generation == self.barGeneration" in root_view))
checks.append(("模糊音归一化", "func fuzzySyllable" in engine))
checks.append(("词库走数字索引", 'load(resource: "pyidx")' in engine))
checks.append(("简拼索引", 'load(resource: "abbrev")' in engine))
checks.append(("用户词典参与排序", "userBoost" in engine))
checks.append(("选词写入用户词典", "recordUserWord" in root_view))
checks.append(("英文层有中/英键", 'label: "中/英", style: .function, fontSize: 18' in root_view))
checks.append(("符号层用中文标点", '"、", "；", "：", "？"' in root_view))
checks.append(("九宫格长按出数字", "longPressText" in layouts and "longPressText" in root_view))
checks.append(("按键触感", "KeyHaptics.fire()" in keybutton))
build_sh = open(os.path.join(root, "scripts", "build-ipa.sh"), encoding="utf-8").read()
checks.append(("构建号用时间戳", 'CURRENT_PROJECT_VERSION="$BUILD_NUMBER"' in build_sh))
checks.append(("用户词典文件存在", os.path.exists(os.path.join(root, "Keyboard", "ChineseLexicon.swift"))))
for res in ("pyidx.txt", "abbrev.txt", "syllables.txt", "en.txt"):
    p = os.path.join(root, "Keyboard", "Resources", res)
    checks.append(("资源 %s 存在" % res, os.path.exists(p) and os.path.getsize(p) > 0))
checks.append(("旧词库已移除", not os.path.exists(os.path.join(root, "Keyboard", "Resources", "pinyin.txt"))))
for name, value in checks:
    print(("OK   " if value else "FAIL "), name)
    if not value:
        ok = False

# 拼接/残留检查
for path in files:
    src = open(path, encoding="utf-8").read()
    for bad in ["KeyRow", "spec.width", "Result(", "contentEdgeInsets"]:
        if bad in src:
            print("STALE", os.path.basename(path), "->", bad)
            ok = False

print("ALL OK" if ok else "HAS FAILURES")
sys.exit(0 if ok else 1)
