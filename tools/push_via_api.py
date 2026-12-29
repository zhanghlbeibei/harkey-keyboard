# -*- coding: utf-8 -*-
"""通过 GitHub REST API 推送仓库（api.github.com 可用，github.com 的 git 通道被污染时用这个）

用法（在你自己的 PowerShell 里，token 不要贴到聊天里）：
    $env:GITHUB_TOKEN = "ghp_xxxxxxxx"
    python tools\\push_via_api.py

需要 token 权限：repo + workflow（workflow 是必须的，否则 .github/workflows 推不上去）
"""

import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request

TOKEN = os.environ.get("GITHUB_TOKEN", "").strip()
OWNER = os.environ.get("GH_OWNER", "zhanghlbeibei")
REPO = os.environ.get("GH_REPO", "harkey-keyboard")
BRANCH = "main"
MSG = "HarKey keyboard: 5-column Chinese 9-key grid, local pinyin engine, no network"

SKIP_DIRS = {".git", "build", "Payload", "DerivedData", "xcuserdata"}
SKIP_EXT = {".ipa"}
EXEC_EXT = {".sh"}

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API = "https://api.github.com"


def call(method, path, payload=None):
    url = API + path
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    last = None
    for attempt in range(1, 4):
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", "Bearer " + TOKEN)
        req.add_header("Accept", "application/vnd.github+json")
        req.add_header("X-GitHub-Api-Version", "2022-11-28")
        req.add_header("User-Agent", "harkey-push")
        if data:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                body = r.read()
                return r.status, json.loads(body) if body else {}
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", "replace")
            # 5xx / 429 重试，4xx 直接报错
            if e.code >= 500 or e.code == 429:
                last = "%s %s -> %s %s" % (method, path, e.code, body[:300])
                time.sleep(3 * attempt)
                continue
            raise RuntimeError("%s %s -> %s %s" % (method, path, e.code, body[:400]))
        except Exception as e:  # 网络中断/超时也重试
            last = "%s %s -> %s" % (method, path, e)
            time.sleep(3 * attempt)
    raise RuntimeError("重试 3 次仍失败：" + str(last))


def collect_files():
    out = []
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            ext = os.path.splitext(name)[1].lower()
            if ext in SKIP_EXT:
                continue
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, ROOT).replace(os.sep, "/")
            if rel.startswith("_"):
                continue
            out.append((rel, full))
    out.sort()
    return out


def main():
    if not TOKEN:
        sys.exit("没有 GITHUB_TOKEN 环境变量，先执行：$env:GITHUB_TOKEN = \"ghp_xxx\"")

    status, repo = call("GET", "/repos/%s/%s" % (OWNER, REPO))
    branch = repo.get("default_branch") or BRANCH
    print("仓库：%s（%s）  默认分支：%s" % (repo["full_name"], "私有" if repo["private"] else "公开", branch))

    # 现有分支 head（空仓库会 404）
    head = None
    try:
        _, ref = call("GET", "/repos/%s/%s/git/ref/heads/%s" % (OWNER, REPO, branch))
        head = ref["object"]["sha"]
        print("已有 head：", head[:10])
    except RuntimeError:
        head = None

    files = collect_files()
    print("待推送文件：%d 个" % len(files))

    # Git Data API 在空仓库上会返回 409「Git Repository is empty」，
    # 先用 Contents API 写一个 README 造出首个提交（后面整棵树会覆盖它）
    if head is None:
        readme = dict(files).get("README.md")
        if not readme:
            sys.exit("找不到 README.md，无法引导空仓库")
        with open(readme, "rb") as f:
            readme_b64 = base64.b64encode(f.read()).decode("ascii")
        call("PUT", "/repos/%s/%s/contents/README.md" % (OWNER, REPO),
             {"message": "chore: init repository", "content": readme_b64})
        _, ref = call("GET", "/repos/%s/%s/git/ref/heads/%s" % (OWNER, REPO, branch))
        head = ref["object"]["sha"]
        print("已引导空仓库，初始提交：", head[:10])

    entries = []
    for i, (rel, full) in enumerate(files, 1):
        with open(full, "rb") as f:
            content = base64.b64encode(f.read()).decode("ascii")
        _, blob = call("POST", "/repos/%s/%s/git/blobs" % (OWNER, REPO),
                       {"content": content, "encoding": "base64"})
        mode = "100755" if os.path.splitext(rel)[1].lower() in EXEC_EXT else "100644"
        entries.append({"path": rel, "mode": mode, "type": "blob", "sha": blob["sha"]})
        if i % 5 == 0 or i == len(files):
            print("  blob %d/%d  %s" % (i, len(files), rel))

    _, tree = call("POST", "/repos/%s/%s/git/trees" % (OWNER, REPO), {"tree": entries})
    print("tree：", tree["sha"][:10])

    _, commit = call("POST", "/repos/%s/%s/git/commits" % (OWNER, REPO),
                     {"message": MSG, "tree": tree["sha"], "parents": [head]})
    print("commit：", commit["sha"][:10])

    call("PATCH", "/repos/%s/%s/git/refs/heads/%s" % (OWNER, REPO, branch),
         {"sha": commit["sha"], "force": False})
    print("已更新分支", branch)

    print("\n完成：https://github.com/%s/%s" % (OWNER, REPO))
    print("Actions 会自动开始跑 Build unsigned IPA")


if __name__ == "__main__":
    main()
