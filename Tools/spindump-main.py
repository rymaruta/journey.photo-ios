#!/usr/bin/env python3
"""Xcode が時間切れのテストに添付する Spindump から、アプリの主スレッドの積みだけをログに出す（札 #776）。

    python3 Tools/spindump-main.py <xcresulttool が取り出したフォルダ>…

2026-12-25: アプリが数分固まって落ちた回で、見張り（`Tools/hang-sample.sh`）の sample も lldb も時間切れになり、
何をしていて固まったのかが読めなかった。同じ回の xcresult には Spindump（全部のプロセスの積み・数万行）が入っているのに、
ログには名前しか出ていなかった。主スレッドの分だけなら百行ほどで、関数の名前しか載らないので、公開のログに出してよい。

2026-12-27: 積みは 160 行で切るので、426 標本のうち初めの 16 標本ほどしか読めなかった。切る前の主スレッド全体から、
**アプリの関数ごとの標本数**を多い順に足して出す（どの画面の計算が何標本に出ているかが、その場で分かる）。

**落とさない。** 読めなければ、その旨を1行出して 0 で終わる。
"""
import pathlib
import re
import sys

APP = "JourneyPhoto"
MAX_LINES = 160
MAX_FUNCTIONS = 30
PREFIX = "measured [spindump] "

PROCESS = re.compile(r"^Process:\s+(\S+)")
THREAD = re.compile(r"^\s*Thread\s+0x[0-9a-f]+", re.I)

# 積みの1行: 字下げ、標本数、関数、`(アプリの入れ物 + 位置)`。Debug の組み立てでは入れ物が `JourneyPhoto.debug.dylib` になる
FRAME = re.compile(r"^(\s*)\*?(\d+)\s+(.+)$")
GRAPH = re.compile(r"LayoutDescriptor|make_layout|drain_queue|TypeDescriptorCache|AttributeGraph")
APP_FRAME = re.compile(r"^(.*?)(?: \+ \d+)? \(JourneyPhoto(?:\.debug\.dylib)? \+ \d+\)")


def is_app(name):
    """アプリ本体か（UI テストを流す側の `JourneyPhotoUITests-Runner` は数えない）"""
    return name == APP


def main_thread(text, limit=MAX_LINES):
    """アプリのプロセスの主スレッドの行（`limit` が None なら全部）。無ければ空"""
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
            if limit is not None and len(out) >= limit:
                break
    return out


def graph_threads(text, limit=MAX_LINES):
    """アプリの、主スレッドの外で AttributeGraph の仕事をしている糸（糸の頭と、当たった行だけ・2026-12-28）。
    型の比べ方の表を裏で作っている最中かを見る"""
    out, inside, head, kept = [], False, None, False
    for line in text.splitlines():
        process = PROCESS.match(line)
        if process:
            inside, head = is_app(process.group(1)), None
        elif inside and THREAD.match(line):
            head, kept = (None if "com.apple.main-thread" in line else line.rstrip()), False
        elif inside and head and GRAPH.search(line):
            out += [line.rstrip()] if kept else [head, line.rstrip()]
            kept = True
    return out[:limit]


def app_functions(lines):
    """[(関数, 標本数)] を多い順に。標本数は、その関数が積みのどこかに居た標本の数
    （自分を呼び直した分は、いちばん外の1つだけ数える）"""
    totals, stack = {}, []
    for line in lines:
        frame = FRAME.match(line)
        if not frame:
            continue
        indent, count = len(frame.group(1)), int(frame.group(2))
        while stack and stack[-1][0] >= indent:
            stack.pop()
        app = APP_FRAME.match(frame.group(3))
        name = app.group(1) if app else None
        if name and all(outer != name for _, outer in stack):
            totals[name] = totals.get(name, 0) + count
        stack.append((indent, name))
    return sorted(totals.items(), key=lambda item: (-item[1], item[0]))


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
                whole = main_thread(path.read_text(errors="replace"), limit=None)
                lines = whole[:MAX_LINES]
                print(f"{PREFIX}{test}: " + (f"主スレッドの積み {len(lines)} 行" if lines else "アプリの主スレッドが見つからない"))
                for line in lines:
                    print(PREFIX + line[:300])
                for line in graph_threads(path.read_text(errors="replace")):
                    print(f"{PREFIX}graph {line[:300]}")
                functions = app_functions(whole)
                if functions:
                    print(f"{PREFIX}アプリの関数ごとの標本数（主スレッド全体 {len(whole)} 行、{len(functions)} 種類のうち多い順）")
                for name, count in functions[:MAX_FUNCTIONS]:
                    print(f"{PREFIX}{count:>6}  {name[:240]}")
        except Exception as error:  # 読めなくてもテストの結果は変えない
            print(f"{PREFIX}読めませんでした: {error}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
