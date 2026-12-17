#!/usr/bin/env python3
"""UI テストの壊れやすい書き方の数を数え、基準値と食い違ったら見つける（札 #961・2026-12-17）。

2026-12-17 に、長押しのメニューを閉じる決め打ちの座標が 375pt の iPhone SE ではメニューの中に入り、
「一覧」が押せずに落ちた。UI テストの `Thread.sleep`・座標の決め打ち・長い待ちは、画面の大きさと時間のずれで落ちる元になる。
数えるのは次の5つ（行の頭が `//` の注記は数えない）:

  sleep     `Thread.sleep` / `sleep(` / `usleep(`（決まった時間を眠る。条件を待つ `JPUITestCase.pollUntil` などに替える）
  offset    `withNormalizedOffset`（画面の割合で決め打ちした座標。部品の枠から出した点か `dismissOverlay` に替える）
  longWait  `timeout: 30` 以上（上限を延ばして通した待ち。待つ条件を絞る）
  namedWait `timeout:` に数でなく名前（定数、式）を渡す所（`timeout: timeout` の受け渡しと型の宣言は除く。中の数は数えられないので、
            増やすときは定数の値が 30 秒未満かを自分で見る）
  allow     `ui-ratchet:allow`（数えない印。1行に1つ。試験の本文では「測る窓」など、眠る理由を同じ行に書く）

基準値は `Tools/ui-test-ratchet.json`（1ファイル1行 `"ファイル": [sleep, offset, longWait, namedWait, allow]`）。
**増えたら NG。減っても NG**（減らした PR が `python3 Tools/ui_test_ratchet.py --write` で基準値を下げる。
1ファイル1行で合計は保存しないので、別の担当の PR と行がぶつからない）。
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UI_DIR = ROOT / "UITests"
BASELINE = ROOT / "Tools" / "ui-test-ratchet.json"

KEYS = ("sleep", "offset", "longWait", "namedWait", "allow")
METRICS = {
    "sleep": re.compile(r"\bThread\.sleep\b|(?<![\w.])u?sleep\("),
    "offset": re.compile(r"\bwithNormalizedOffset\b"),
}
_TIMEOUT = re.compile(r"\btimeout:\s*(\d+(?:\.\d+)?)")
# `timeout:` に名前や式を渡す所。型の宣言（`timeout: TimeInterval`）と、受け取った値の受け渡し（`timeout: timeout`）は除く
_NAMED_TIMEOUT = re.compile(r"\btimeout:\s*(?!TimeInterval\b|timeout\b)[A-Za-z_(]")
LONG_WAIT_SECONDS = 30
ALLOW_MARK = "ui-ratchet:allow"
NAMES = {"sleep": "決まった時間の眠り（Thread.sleep）",
         "offset": "座標の決め打ち（withNormalizedOffset）",
         "longWait": f"{LONG_WAIT_SECONDS}秒以上の待ち（timeout:）",
         "namedWait": "名前や式で渡した待ち（timeout: 定数）",
         "allow": "数えない印（ui-ratchet:allow）"}


def count_text(text):
    """1つのファイルの中身から5つの数を出す。行の頭が `//` の行は数えない。
    印（`ui-ratchet:allow`）のある行は、印の数だけ数え、ほかの数には入れない"""
    counts = dict.fromkeys(KEYS, 0)
    for line in text.splitlines():
        if line.lstrip().startswith("//"):
            continue
        if ALLOW_MARK in line:
            counts["allow"] += line.count(ALLOW_MARK)
            continue
        for key, pattern in METRICS.items():
            counts[key] += len(pattern.findall(line))
        counts["longWait"] += sum(1 for v in _TIMEOUT.findall(line) if float(v) >= LONG_WAIT_SECONDS)
        counts["namedWait"] += len(_NAMED_TIMEOUT.findall(line))
    return counts


def count_files(ui_dir=UI_DIR):
    """`UITests` の下の Swift ファイルごとの数（全部 0 のファイルは入れない）。キーは UITests からの相対の道"""
    result = {}
    for path in sorted(Path(ui_dir).rglob("*.swift")):
        counts = count_text(path.read_text(encoding="utf-8"))
        if any(counts.values()):
            result[str(path.relative_to(ui_dir))] = counts
    return result


def totals(current):
    """表示のときだけ出す合計（基準値のファイルには入れない）"""
    return {k: sum(c.get(k, 0) for c in current.values()) for k in KEYS}


def compare(current, baseline):
    """基準値と食い違うものを返す: (増えた NG の一覧, 減った NG の一覧)。**どちらも NG**。
    減った分は、その PR が `--write` で基準値を下げる（下げ忘れると、別のところで増やせる余りになるため）"""
    grown, shrunk = [], []
    for name in sorted(set(current) | set(baseline)):
        now = current.get(name, {})
        was = baseline.get(name, {})
        for key in KEYS:
            n, b = now.get(key, 0), was.get(key, 0)
            if n > b:
                grown.append(f"UITests/{name} の{NAMES[key]}が {b} から {n} に増えました。"
                             f"条件を待つ道具（JPUITestCase の pollUntil、waitUntilStill、dismissOverlay など）で書き直してください"
                             f"（基準値は Tools/ui-test-ratchet.json）")
            elif n < b:
                shrunk.append(f"UITests/{name} の{NAMES[key]}が {b} から {n} に減りました。"
                              f"基準値を下げてください: python3 Tools/ui_test_ratchet.py --write")
    return grown, shrunk


def load_baseline(path=BASELINE):
    """基準値を {ファイル: {キー: 数}} で返す（ファイルには 1 ファイル 1 行の配列で入っている）"""
    files = json.loads(Path(path).read_text(encoding="utf-8")).get("files", {})
    return {name: dict(zip(KEYS, values)) for name, values in files.items()}


def write_baseline(current, path=BASELINE):
    """1ファイル1行で書く（別の担当の PR と行がぶつからない）。合計は保存しない"""
    lines = [f"    {json.dumps(name, ensure_ascii=False)}: [{', '.join(str(current[name].get(k, 0)) for k in KEYS)}]"
             for name in sorted(current)]
    note = ("UI テストの壊れやすい書き方の数の基準値（札 #961）。1ファイル1行 [" + ", ".join(KEYS)
            + "]。増えても減っても Tools/check-config.py が NG にする。"
              "減らした PR は `python3 Tools/ui_test_ratchet.py --write` で下げる。手で上げない")
    text = ('{\n  "note": ' + json.dumps(note, ensure_ascii=False) + ',\n  "files": {\n'
            + ",\n".join(lines) + "\n  }\n}\n")
    Path(path).write_text(text, encoding="utf-8")
    return totals(current)


def check():
    """NG の一覧（増えた分、減った分の順）。基準値のファイルが無ければ NG"""
    if not BASELINE.exists():
        return [f"{BASELINE.relative_to(ROOT)} がありません（`python3 Tools/ui_test_ratchet.py --write` で作る）"]
    grown, shrunk = compare(count_files(), load_baseline())
    return grown + shrunk


if __name__ == "__main__":
    if "--write" in sys.argv:
        print("基準値を書きました", write_baseline(count_files()))
    else:
        print("いまの数", totals(count_files()))
        problems = check()
        for m in problems:
            print("NG ", m)
        sys.exit(1 if problems else 0)
