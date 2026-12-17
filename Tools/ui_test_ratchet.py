#!/usr/bin/env python3
"""UI テストの壊れやすい書き方の数を数え、基準値より増えたら見つける（札 #961・2026-12-17）。

2026-12-17 に、長押しのメニューを閉じる決め打ちの座標が 375pt の iPhone SE ではメニューの中に入り、
「一覧」が押せずに落ちた。UI テストの `Thread.sleep`・座標の決め打ち・長い待ちは、画面の大きさと時間のずれで落ちる元になる。
数えるのは次の3つ（行の頭が `//` の注記は数えない）:

  sleep    `Thread.sleep` / `sleep(` / `usleep(`（決まった時間を眠る。条件を待つ `JPUITestCase.pollUntil` に替える）
  offset   `withNormalizedOffset`（画面の割合で決め打ちした座標。部品の枠から出した点か `dismissOverlay` に替える）
  longWait `timeout: 30` 以上（上限を延ばして通した待ち。待つ条件を絞る）

道具の中でどうしても要る1行（画面の左上を原点にして、部品の枠から出した点へ寄せる所など）には、同じ行に
`ui-ratchet:allow` と書くと数えない。試験の本文には使わない。
基準値は `Tools/ui-test-ratchet.json`。**どのファイルでも、どの数でも、基準値より増えたら NG。**
減らしたら、同じ PR で基準値も下げる（`python3 Tools/ui_test_ratchet.py --write`）。
下げ忘れは NG にしない（別の担当の PR と基準値のファイルがぶつかって止まるのを避けるため）が、案内を出す。
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UI_DIR = ROOT / "UITests"
BASELINE = ROOT / "Tools" / "ui-test-ratchet.json"

METRICS = {
    "sleep": re.compile(r"\bThread\.sleep\b|(?<![\w.])u?sleep\("),
    "offset": re.compile(r"\bwithNormalizedOffset\b"),
}
_TIMEOUT = re.compile(r"\btimeout:\s*(\d+(?:\.\d+)?)")
LONG_WAIT_SECONDS = 30
ALLOW_MARK = "ui-ratchet:allow"
NAMES = {"sleep": "決まった時間の眠り（Thread.sleep）",
         "offset": "座標の決め打ち（withNormalizedOffset）",
         "longWait": f"{LONG_WAIT_SECONDS}秒以上の待ち（timeout:）"}


def count_text(text):
    """1つのファイルの中身から3つの数を出す。行の頭が `//` の行は数えない"""
    counts = {"sleep": 0, "offset": 0, "longWait": 0}
    for line in text.splitlines():
        if line.lstrip().startswith("//") or ALLOW_MARK in line:
            continue
        for key, pattern in METRICS.items():
            counts[key] += len(pattern.findall(line))
        counts["longWait"] += sum(1 for v in _TIMEOUT.findall(line) if float(v) >= LONG_WAIT_SECONDS)
    return counts


def count_files(ui_dir=UI_DIR):
    """`UITests` の下の Swift ファイルごとの数（全部 0 のファイルは入れない）。キーは UITests からの相対の道"""
    result = {}
    for path in sorted(Path(ui_dir).rglob("*.swift")):
        counts = count_text(path.read_text(encoding="utf-8"))
        if any(counts.values()):
            result[str(path.relative_to(ui_dir))] = counts
    return result


def compare(current, baseline):
    """基準値より増えたものを (NG の文の一覧, 減った所の案内の一覧) で返す"""
    problems, shrunk = [], []
    for name in sorted(set(current) | set(baseline)):
        now = current.get(name, {})
        was = baseline.get(name, {})
        for key in METRICS.keys() | {"longWait"}:
            n, b = now.get(key, 0), was.get(key, 0)
            if n > b:
                problems.append(f"UITests/{name} の{NAMES[key]}が {b} から {n} に増えました。"
                                f"条件を待つ道具（JPUITestCase の pollUntil など）で書き直してください"
                                f"（基準値は Tools/ui-test-ratchet.json）")
            elif n < b:
                shrunk.append(f"UITests/{name} の{NAMES[key]}が {b} から {n} に減りました")
    return problems, shrunk


def load_baseline(path=BASELINE):
    return json.loads(Path(path).read_text(encoding="utf-8")).get("files", {})


def write_baseline(current, path=BASELINE):
    total = {k: sum(c[k] for c in current.values()) for k in ("sleep", "offset", "longWait")}
    doc = {"note": "UI テストの壊れやすい書き方の数の基準値（札 #961）。増えると Tools/check-config.py が NG にする。"
                   "減らしたら `python3 Tools/ui_test_ratchet.py --write` で下げる。手で上げない",
           "total": total, "files": current}
    Path(path).write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return total


def check():
    """(NG の一覧, 案内の一覧)。基準値のファイルが無ければ NG"""
    if not BASELINE.exists():
        return [f"{BASELINE.relative_to(ROOT)} がありません（`python3 Tools/ui_test_ratchet.py --write` で作る）"], []
    return compare(count_files(), load_baseline())


if __name__ == "__main__":
    if "--write" in sys.argv:
        print("基準値を書きました", write_baseline(count_files()))
    else:
        total = {k: sum(c[k] for c in count_files().values()) for k in ("sleep", "offset", "longWait")}
        print("いまの数", total)
        problems, shrunk = check()
        for m in problems:
            print("NG ", m)
        for m in shrunk:
            print("減:", m)
        sys.exit(1 if problems else 0)
