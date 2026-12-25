#!/usr/bin/env python3
"""Xcode が時間切れのテストに添付する Spindump から、アプリの主スレッドの積みだけをログに出す（札 #776）。

    python3 Tools/spindump-main.py <xcresulttool が取り出したフォルダ>…

2026-12-25: アプリが数分固まって落ちた回で、見張り（`Tools/hang-sample.sh`）の sample も lldb も時間切れになり、
何をしていて固まったのかが読めなかった。同じ回の xcresult には Spindump（全部のプロセスの積み・数万行）が入っているのに、
ログには名前しか出ていなかった。主スレッドの分だけなら百行ほどで、関数の名前しか載らないので、公開のログに出してよい。

**落とさない。** 読めなければ、その旨を1行出して 0 で終わる。
"""
import pathlib
import re
import sys

APP = "JourneyPhoto"
MAX_LINES = 160
PREFIX = "measured [spindump] "

PROCESS = re.compile(r"^Process:\s+(\S+)")
THREAD = re.compile(r"^\s*Thread\s+0x[0-9a-f]+", re.I)


def is_app(name):
    """アプリ本体か（UI テストを流す側の `JourneyPhotoUITests-Runner` は数えない）"""
    return name == APP


def main_thread(text, limit=MAX_LINES):
    """アプリのプロセスの主スレッドの行。無ければ空"""
    out, inside, on = [], False, False
    for line in text.splitlines():
        process = PROCESS.match(line)
        if process:
            if on:
                break
            inside = is_app(process.group(1))
            continue
        if not inside:
            continue
        if THREAD.match(line):
            if on:
                break
            on = "com.apple.main-thread" in line
        if on and line.strip():
            out.append(line.rstrip())
            if len(out) >= limit:
                break
    return out


def spindumps(folder):
    """取り出したフォルダの中の Spindump（ファイル名は機械向けなので、manifest.json の名前で探す）"""
    import json
    manifest = pathlib.Path(folder) / "manifest.json"
    if not manifest.exists():
        return []
    found = []
    for test in json.loads(manifest.read_text()):
        for a in test.get("attachments", []):
            name = a.get("suggestedHumanReadableName") or ""
            path = pathlib.Path(folder) / a["exportedFileName"]
            if "spindump" in name.lower() and path.exists():
                found.append((test.get("testIdentifier") or "?", path))
    return found


def main(folders):
    for folder in folders:
        try:
            for test, path in spindumps(folder):
                lines = main_thread(path.read_text(errors="replace"))
                print(f"{PREFIX}{test}: " + (f"主スレッドの積み {len(lines)} 行" if lines else "アプリの主スレッドが見つからない"))
                for line in lines:
                    print(PREFIX + line[:300])
        except Exception as error:  # 読めなくてもテストの結果は変えない
            print(f"{PREFIX}読めませんでした: {error}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
