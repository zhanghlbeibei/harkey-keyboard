# -*- coding: utf-8 -*-
"""查 GitHub Actions 最新运行状态，失败时打印失败步骤和日志尾部；支持一键重跑

用法（同一个 PowerShell 窗口，token 还在）：
    python tools\\check_run.py            # 只看状态
    python tools\\check_run.py --rerun    # 失败或被取消时重跑一次
    python tools\\check_run.py --trigger  # 直接手动触发一次（不管之前有没有运行）
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

TOKEN = os.environ.get("GITHUB_TOKEN", "").strip()
OWNER = os.environ.get("GH_OWNER", "zhanghlbeibei")
REPO = os.environ.get("GH_REPO", "harkey-keyboard")
API = "https://api.github.com"


class StripAuthOnRedirect(urllib.request.HTTPRedirectHandler):
    """GitHub 的日志接口会 302 到 Azure Blob，跟随时必须去掉 Authorization，否则 401"""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is None:
            return None
        old_host = urllib.parse.urlsplit(req.full_url).netloc
        new_host = urllib.parse.urlsplit(newurl).netloc
        if old_host != new_host:
            new.remove_header("Authorization")
            new.remove_header("authorization")
        return new


OPENER = urllib.request.build_opener(StripAuthOnRedirect)


def call(path, raw=False, method="GET", payload=None):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("Authorization", "Bearer " + TOKEN)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("X-GitHub-Api-Version", "2022-11-28")
    req.add_header("User-Agent", "harkey-check")
    if data:
        req.add_header("Content-Type", "application/json")
    with OPENER.open(req, timeout=60) as r:
        body = r.read()
        return body.decode("utf-8", "replace") if raw else (json.loads(body) if body else {})


def show_runs(runs):
    for run in runs:
        print("运行 #%s  状态=%s  结论=%s  触发=%s  尝试=%s  提交=%s  时间=%s"
              % (run["run_number"], run["status"], run["conclusion"] or "-",
                 run.get("event", "-"), run.get("run_attempt", "-"),
                 run["head_sha"][:8], run["created_at"]))
        print("  %s" % run["html_url"])


def show_steps(run):
    jobs = call("/repos/%s/%s/actions/runs/%s/jobs" % (OWNER, REPO, run["id"]))["jobs"]
    bad = False
    for job in jobs:
        print("\n[任务] %s  结论=%s  开始=%s  结束=%s"
              % (job["name"], job["conclusion"] or "-", job.get("started_at"), job.get("completed_at")))
        if not job["steps"]:
            print("  （没有任何步骤记录，说明它在排队阶段就被取消了）")
        for step in job["steps"]:
            c = step["conclusion"]
            mark = "OK  " if c == "success" else ("SKIP" if c == "skipped" else (c or "?").upper())
            print("  %-6s %s" % (mark, step["name"]))
        if job["conclusion"] != "success":
            bad = True
            print("  机器标签：%s  分配的 runner：%s" % (job.get("labels"), job.get("runner_name") or "（没分配到）"))
            print("  --- 日志尾部 ---")
            try:
                log = call("/repos/%s/%s/actions/jobs/%s/logs" % (OWNER, REPO, job["id"]), raw=True)
                lines = [l for l in log.splitlines() if l.strip()]
                for line in lines[-80:]:
                    print("  " + line[:400])
            except Exception as e:
                print("  取日志失败（%s）" % e)
                print("  手动打开：%s" % job["html_url"])
    if bad:
        print_annotations(run)
    return bad


def print_annotations(run):
    """GitHub 把「为什么没跑」写在 check-run 的 annotations 里"""
    print("\n=== GitHub 给出的原因 ===")
    found = False
    try:
        detail = call("/repos/%s/%s/actions/runs/%s" % (OWNER, REPO, run["id"]))
        suite = detail.get("check_suite_id")
        data = {}
        if suite:
            data = call("/repos/%s/%s/check-suites/%s/check-runs" % (OWNER, REPO, suite))
    except Exception as e:
        print("  取 check-runs 失败（%s）" % e)
        data = {}
    for cr in data.get("check_runs", []):
        out = cr.get("output") or {}
        title = out.get("title") or ""
        summary = out.get("summary") or ""
        if title or summary:
            found = True
            print("  [%s] %s" % (cr.get("name"), title))
            for line in summary.splitlines():
                if line.strip():
                    print("    " + line.strip()[:300])
        for ann in (out.get("annotations") or []):
            found = True
            print("  ! %s %s" % (ann.get("annotation_level"), (ann.get("message") or "")[:400]))
        try:
            anns = call("/repos/%s/%s/check-runs/%s/annotations" % (OWNER, REPO, cr["id"]))
            for ann in anns:
                found = True
                print("  !! %s: %s" % (ann.get("annotation_level"), (ann.get("message") or "")[:400]))
        except Exception:
            pass
    if not found:
        print("  （没有返回任何原因文本，需要网页看运行页顶部的黄条提示）")


def macprobe():
    """用矩阵一次性探测多个 macOS 标签，哪个能跑起来就用哪个"""
    import base64
    import time
    labels = ["macos-latest", "macos-15", "macos-15-large", "macos-26"]
    yml = (
        "name: macprobe\n"
        "on: workflow_dispatch\n"
        "jobs:\n"
        "  probe:\n"
        "    strategy:\n"
        "      fail-fast: false\n"
        "      matrix:\n"
        "        os: [%s]\n"
        "    runs-on: ${{ matrix.os }}\n"
        "    steps:\n"
        "      - run: |\n"
        "          sw_vers\n"
        "          xcodebuild -version\n"
    ) % ", ".join(labels)
    path = "/repos/%s/%s/contents/.github/workflows/macprobe.yml" % (OWNER, REPO)
    payload = {"message": "chore: probe macOS runner labels",
               "content": base64.b64encode(yml.encode("utf-8")).decode("ascii")}
    try:
        cur = call(path)
        payload["sha"] = cur["sha"]
        print("macprobe 已存在，覆盖更新")
    except Exception:
        print("创建 macprobe")
    call(path, method="PUT", payload=payload)
    print("已提交 macprobe.yml，探测标签：%s" % ", ".join(labels))
    for i in range(1, 6):
        try:
            call("/repos/%s/%s/actions/workflows/macprobe.yml/dispatches" % (OWNER, REPO),
                 method="POST", payload={"ref": "main"})
            print("已触发 macprobe（矩阵 4 个任务，每个任务各自判定标签是否可用）")
            break
        except Exception as e:
            print("  触发失败（第 %d 次）：%s" % (i, e))
            time.sleep(8)
    print("\nmacOS 机器启动要 2-5 分钟，之后执行：python tools\\check_run.py")


def probe():
    """放一个 ubuntu 探针工作流：用来区分「账号级限制」还是「macOS 机器不给分配」"""
    import base64
    yml = (
        "name: probe\n"
        "on: workflow_dispatch\n"
        "jobs:\n"
        "  probe:\n"
        "    runs-on: ubuntu-latest\n"
        "    steps:\n"
        "      - run: echo \"ubuntu runner ok\"\n"
    )
    path = "/repos/%s/%s/contents/.github/workflows/probe.yml" % (OWNER, REPO)
    payload = {"message": "chore: add ubuntu probe",
               "content": base64.b64encode(yml.encode("utf-8")).decode("ascii")}
    try:
        cur = call(path)
        payload["sha"] = cur["sha"]
        print("探测文件已存在，覆盖更新")
    except Exception:
        print("创建探测文件")
    call(path, method="PUT", payload=payload)
    print("已提交 .github/workflows/probe.yml（ubuntu-latest，只 echo 一行）")

    # 立刻触发探针（新工作流刚提交时索引可能有几秒延迟，重试几次）
    import time
    for i in range(1, 6):
        try:
            call("/repos/%s/%s/actions/workflows/probe.yml/dispatches" % (OWNER, REPO),
                 method="POST", payload={"ref": "main"})
            print("已触发 probe 工作流（ubuntu-latest）")
            break
        except Exception as e:
            print("  触发失败（第 %d 次）：%s" % (i, e))
            time.sleep(8)
    print("等 60 秒后执行：python tools\\check_run.py")


def main():
    args = set(sys.argv[1:])
    if not TOKEN:
        sys.exit("没有 GITHUB_TOKEN，先执行：$env:GITHUB_TOKEN = \"ghp_xxx\"")

    if "--macprobe" in args:
        macprobe()
        return

    if "--probe" in args:
        probe()
        return

    if "--trigger" in args:
        call("/repos/%s/%s/actions/workflows/build-ipa.yml/dispatches" % (OWNER, REPO),
             method="POST", payload={"ref": "main"})
        print("已手动触发 Build unsigned IPA（分支 main），等 30 秒再看状态。")
        return

    # --wf 名字 只保留指定工作流的运行（例如 --wf macprobe）
    wf = None
    argv = sys.argv[1:]
    if "--wf" in argv:
        i = argv.index("--wf")
        if i + 1 < len(argv):
            wf = argv[i + 1].lower()

    runs = call("/repos/%s/%s/actions/runs?per_page=20" % (OWNER, REPO))["workflow_runs"]
    if wf:
        runs = [r for r in runs if wf in (r.get("name") or "").lower()]
    if not runs:
        print("没有匹配的运行记录。可以手动触发一次：")
        print("  python tools\\check_run.py --trigger")
        return

    show_runs(runs)
    latest = runs[0]

    if latest["status"] != "completed":
        print("\n最新这次还在跑（%s）。等两分钟再执行一次本脚本。" % latest["status"])
        return

    bad = show_steps(latest)

    if bad and "--rerun" in args:
        print("\n重跑中……")
        try:
            call("/repos/%s/%s/actions/runs/%s/rerun" % (OWNER, REPO, latest["id"]), method="POST")
            print("已提交重跑请求，等 3 分钟后执行 python tools\\check_run.py 看结果。")
        except Exception as e:
            print("重跑失败（%s），改用手动触发试试：python tools\\check_run.py --trigger" % e)
    elif bad:
        print("\n结论不是 success。加 --rerun 可以重跑一次：python tools\\check_run.py --rerun")
    else:
        print("\n全部成功。运行页面底部 Artifacts 里下载 HarKey-unsigned-ipa。")


if __name__ == "__main__":
    main()
