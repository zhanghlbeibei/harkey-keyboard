# -*- coding: utf-8 -*-
"""校验 project.yml / workflow / plist / Contents.json 的语法"""
import glob
import json
import os
import plistlib

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

ok = True

try:
    import yaml
except ImportError:
    yaml = None
    print("pyyaml 未安装，跳过 YAML 校验")

if yaml:
    for p in [
        "project.yml",
        ".github/workflows/build-ipa.yml",
        "codemagic.yaml",
        "azure-pipelines.yml",
    ]:
        try:
            with open(p, encoding="utf-8") as f:
                data = yaml.safe_load(f)
            print("YAML OK  ", p, "->", list(data.keys()) if isinstance(data, dict) else type(data))
        except Exception as e:
            ok = False
            print("YAML FAIL", p, e)

for p in ["Support/App-Info.plist", "Support/Keyboard-Info.plist"]:
    try:
        with open(p, "rb") as f:
            d = plistlib.load(f)
        print("PLIST OK ", p, "keys=", len(d))
    except Exception as e:
        ok = False
        print("PLIST FAIL", p, e)

for p in glob.glob("**/Contents.json", recursive=True):
    try:
        json.load(open(p, encoding="utf-8"))
        print("JSON OK  ", p)
    except Exception as e:
        ok = False
        print("JSON FAIL", p, e)

print("ALL OK" if ok else "HAS FAILURES")
