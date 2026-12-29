# -*- coding: utf-8 -*-
"""把工程目录打成 zip（包含 .github 等隐藏目录）"""
import os
import zipfile

base = r"C:\Users\Haron\Doubao\chats\2026-12-29\new-chat-1"
src = os.path.join(base, "HarKey")
out = os.path.join(base, "HarKey-九格输入法工程.zip")

skip_dirs = {".git", "build", "DerivedData", "Payload", "xcuserdata"}
skip_ext = {".ipa"}

if os.path.exists(out):
    os.remove(out)

count = 0
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for root, dirs, files in os.walk(src):
        dirs[:] = [d for d in dirs if d not in skip_dirs]
        for name in files:
            if os.path.splitext(name)[1] in skip_ext:
                continue
            path = os.path.join(root, name)
            rel = os.path.relpath(path, src)
            z.write(path, os.path.join("HarKey", rel))
            count += 1

print("zipped files:", count)
print("size:", round(os.path.getsize(out) / 1024.0 / 1024.0, 2), "MB")

with zipfile.ZipFile(out) as z:
    names = z.namelist()
    for key in ["HarKey/.github/workflows/build-ipa.yml",
                "HarKey/codemagic.yaml",
                "HarKey/azure-pipelines.yml",
                "HarKey/.gitattributes",
                "HarKey/scripts/build-ipa.sh",
                "HarKey/project.yml",
                "HarKey/Keyboard/Resources/pyidx.txt",
                "HarKey/Keyboard/Resources/abbrev.txt",
                "HarKey/Support/Keyboard-Info.plist",
                "HarKey/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"]:
        print(("OK   " if key in names else "MISS "), key)
