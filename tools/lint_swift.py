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

checks = []
checks.append(("ChineseEngine.groups 存在", "func groups(forDigits" in engine))
checks.append(("中/英切换有 ABC 标签", 'label: "ABC", style: .function' in root_view))
checks.append(("KeyButton 有 onLongPress", "var onLongPress" in keybutton))
checks.append(("KeyButton.setSymbol 带 pointSize", "func setSymbol(_ name: String, pointSize: CGFloat = 19)" in keybutton))
checks.append(("网格 5 列（中文层）", "KeyGrid(cells: cells, columns: 5, rows: 4)" in root_view))
for name, value in checks:
    print(("OK   " if value else "FAIL "), name)
    if not value:
        ok = False

# 拼接/残留检查
for path in files:
    src = open(path, encoding="utf-8").read()
    for bad in ["KeyRow", "spec.width", "Result(", "Theme.divider"]:
        if bad in src:
            print("STALE", os.path.basename(path), "->", bad)
            ok = False

print("ALL OK" if ok else "HAS FAILURES")
sys.exit(0 if ok else 1)
