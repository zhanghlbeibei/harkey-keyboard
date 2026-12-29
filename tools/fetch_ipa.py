# -*- coding: utf-8 -*-
"""用 API 下载 Actions 产物里的未签名 IPA，并校验包结构

用法（同一个 PowerShell 窗口，token 还在）：
    python tools\\fetch_ipa.py
"""

import hashlib
import io
import json
import os
import sys
import urllib.parse
import urllib.request
import zipfile

TOKEN = os.environ.get("GITHUB_TOKEN", "").strip()
OWNER = os.environ.get("GH_OWNER", "zhanghlbeibei")
REPO = os.environ.get("GH_REPO", "harkey-keyboard")
API = "https://api.github.com"
ARTIFACT = "HarKey-unsigned-ipa"

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_ZIP = os.path.join(ROOT, "HarKey-unsigned.zip")   # 外层：GitHub 打的 artifact zip
OUT_IPA = os.path.join(ROOT, "HarKey-unsigned.ipa")


class StripAuthOnRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is None:
            return None
        if urllib.parse.urlsplit(req.full_url).netloc != urllib.parse.urlsplit(newurl).netloc:
            new.remove_header("Authorization")
            new.remove_header("authorization")
        return new


OPENER = urllib.request.build_opener(StripAuthOnRedirect)


def api(path):
    req = urllib.request.Request(API + path)
    req.add_header("Authorization", "Bearer " + TOKEN)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("User-Agent", "harkey-fetch")
    with OPENER.open(req, timeout=60) as r:
        return json.loads(r.read())


def download(url, dest):
    req = urllib.request.Request(url)
    req.add_header("Authorization", "Bearer " + TOKEN)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("User-Agent", "harkey-fetch")
    with OPENER.open(req, timeout=600) as r, open(dest, "wb") as f:
        total = int(r.headers.get("Content-Length") or 0)
        done = 0
        while True:
            chunk = r.read(65536)
            if not chunk:
                break
            f.write(chunk)
            done += len(chunk)
            if total:
                pct = done * 100 // total
                sys.stdout.write("\r  下载 %d%%  %.1f/%.1f MB" % (pct, done / 1048576, total / 1048576))
                sys.stdout.flush()
    print()
    return done


def main():
    if not TOKEN:
        sys.exit("没有 GITHUB_TOKEN，先执行：$env:GITHUB_TOKEN = \"ghp_xxx\"")

    arts = api("/repos/%s/%s/actions/artifacts?per_page=20" % (OWNER, REPO))["artifacts"]
    arts = [a for a in arts if a["name"] == ARTIFACT and not a["expired"]]
    if not arts:
        sys.exit("没找到未过期的产物 %s，等一下再试（构建刚结束时可能还没归档完）" % ARTIFACT)
    art = sorted(arts, key=lambda a: a["created_at"])[-1]
    print("产物：%s  %d 字节  创建于 %s" % (art["name"], art["size_in_bytes"], art["created_at"]))

    print("下载中……")
    n = download(art["archive_download_url"], OUT_ZIP)
    print("外层 zip：%s  %.2f MB" % (OUT_ZIP, n / 1048576))

    # artifacts 是「zip 里再包一层 ipa」
    with zipfile.ZipFile(OUT_ZIP) as z:
        names = z.namelist()
        print("压缩包内容：", ", ".join(names))
        ipa_name = next((x for x in names if x.lower().endswith(".ipa")), None)
        if not ipa_name:
            sys.exit("压缩包里没有 .ipa，实际内容见上")
        data = z.read(ipa_name)
    with open(OUT_IPA, "wb") as f:
        f.write(data)
    print("IPA：%s  %.2f MB  sha256=%s" % (OUT_IPA, len(data) / 1048576, hashlib.sha256(data).hexdigest()[:16]))

    print("\n=== IPA 结构校验 ===")
    ok = True
    with zipfile.ZipFile(io.BytesIO(data)) as ipa:
        entries = ipa.namelist()
        must = [
            "Payload/HarKey.app/Info.plist",
            "Payload/HarKey.app/HarKey",
            "Payload/HarKey.app/PlugIns/HarKeyKeyboard.appex/Info.plist",
            "Payload/HarKey.app/PlugIns/HarKeyKeyboard.appex/HarKeyKeyboard",
            "Payload/HarKey.app/PlugIns/HarKeyKeyboard.appex/pyidx.txt",
            "Payload/HarKey.app/PlugIns/HarKeyKeyboard.appex/abbrev.txt",
        ]
        for m in must:
            hit = m in entries
            ok = ok and hit
            print(("  OK    " if hit else "  MISS  ") + m)
        exts = [e for e in entries if e.endswith(".appex")]
        print("  扩展包出现在第 %d 个位置" % (entries.index(exts[0]) if exts else -1))
        print("  文件总数：%d" % len(entries))
        # 解出扩展的 Info.plist 检查关键字段
        try:
            import plistlib
            info = plistlib.loads(ipa.read("Payload/HarKey.app/PlugIns/HarKeyKeyboard.appex/Info.plist"))
            print("  扩展 Bundle ID：%s" % info.get("CFBundleIdentifier"))
            ext = info.get("NSExtension") or {}
            print("  PrincipalClass：%s" % ((ext.get("NSExtensionPrincipalClass")) or "-"))
            print("  RequestsOpenAccess：%s" % ((ext.get("NSExtensionAttributes") or {}).get("RequestsOpenAccess")))
        except Exception as e:
            print("  读 Info.plist 失败：%s" % e)

    if ok:
        print("\n包结构完整，可以拿去签名安装：%s" % OUT_IPA)
    else:
        print("\n包结构不完整，别急着装，把上面的 MISS 告诉我")


if __name__ == "__main__":
    main()
