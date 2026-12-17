#!/usr/bin/env python3
"""単体テストが「アプリのソースの文字」を照らす試験を、これ以上増やさない見張り（札 #961・#816）。

アプリの Swift の書き方（関数の呼び方、修飾子の並び、文字列の並び）を `AppSources.text/code` で読んで
`contains` で照らす試験は、実装を直すたびに壊れ、動きの不具合は見つけない。値や動きで確かめる試験に替える。

数え方（2026-12-17 判断）:
  (b) 壊れやすい試験 = `Tests/JourneyPhotoTests/*.swift` の中の `AppSources.text(` / `AppSources.code(` のうち、
      `Sources/JourneyPhoto` の Swift の実装を読むもの。ファイルごとの回数を `Tools/source-reading-baseline.json` の
      `files` に置く。**ここより増えたら NG**（新しいファイルが入ったときも NG）。
  (a) 残してよい検査は数えない:
      - 設定・資料・ワークフロー・UI テストなど、`Sources/JourneyPhoto` の外のファイルを読む検査（整合の検査）
      - 名前に `Wording`・`Sweep`・`Separator` を含む試験関数（画面の言葉の決まりを全体で見張る検査）
      - `AppSources.swiftFiles()` で全ファイルを走る検査（規約の見張り。`keep` に理由つきで置いたファイル）
      - `keep` に置いたファイル（理由つき）。新しく足すときは、なぜ値で確かめられないかを理由に書く

使い方:
  python3 Tools/check-test-source-reading.py            # 見張る（増えたら終了コード 1）
  python3 Tools/check-test-source-reading.py --update   # 基準値を今の数に書き直す（減らしたときに使う）
  python3 Tools/check-test-source-reading.py --root DIR # 別の作業ツリーの数を出す（前後の比べ用）
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEFAULT_ROOT = HERE.parent
BASELINE_NAME = "Tools/source-reading-baseline.json"
TESTS_DIR = "Tests/JourneyPhotoTests"

# 画面の言葉の決まりを全体で見張る試験関数（(a)）
WORDING_FUNC = re.compile(r"Wording|Sweep|Separator")
FUNC = re.compile(r"^[ \t]*(?:@\w+[ \t]+)*(?:private |fileprivate |static |nonisolated )*func (\w+)", re.M)
CALL = re.compile(r"AppSources\.(?:text|code)\(\s*(\"[^\"]*\"|[^,)\n]*)")
DIRECT = re.compile(r"(?:String|Data)\(contentsOf(?:File)?:")


def func_spans(text: str) -> list[tuple[int, str]]:
    """(開始位置, 関数名)。最初の関数より前は関数名が空（クラスの頭にある読み込み）"""
    return [(m.start(), m.group(1)) for m in FUNC.finditer(text)]


def count_file(text: str) -> int:
    """このファイルの (b) の数（Swift の実装を読む回数。言葉の見張りの関数は除く）"""
    spans = func_spans(text)
    total = 0
    for m in CALL.finditer(text):
        arg = m.group(1).strip()
        if arg.startswith('"') and not arg.startswith('"Sources/JourneyPhoto'):
            continue  # 設定・資料・UI テストなど、実装の外を読む整合の検査
        owner = ""
        for start, name in spans:
            if start <= m.start():
                owner = name
            else:
                break
        if WORDING_FUNC.search(owner):
            continue
        total += 1
    # `AppSources` を通さず、実装の元のファイルを直に読むもの
    for m in DIRECT.finditer(text):
        owner = ""
        end = len(text)
        for i, (start, name) in enumerate(spans):
            if start <= m.start():
                owner = name
                end = spans[i + 1][0] if i + 1 < len(spans) else len(text)
            else:
                break
        body = text[m.start():end]
        if "Sources/JourneyPhoto" in body or "#filePath" in body:
            if not WORDING_FUNC.search(owner):
                total += 1
    return total


def scan(root: Path, keep: set[str]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for path in sorted((root / TESTS_DIR).glob("*.swift")):
        if path.name == "AppSources.swift" or path.name in keep:
            continue
        n = count_file(path.read_text(encoding="utf-8"))
        if n:
            counts[path.name] = n
    return counts


def main(argv: list[str]) -> int:
    root = DEFAULT_ROOT
    update = "--update" in argv
    if "--root" in argv:
        root = Path(argv[argv.index("--root") + 1]).resolve()
    baseline_path = DEFAULT_ROOT / BASELINE_NAME
    baseline = json.loads(baseline_path.read_text(encoding="utf-8")) if baseline_path.exists() else {"files": {}, "keep": {}}
    keep = set(baseline.get("keep", {}))
    counts = scan(root, keep)
    total = sum(counts.values())

    if "--root" in argv and not update:
        print(f"source-reading: ファイル {len(counts)}、読む回数 {total}（{root}）")
        return 0

    if update:
        baseline["files"] = counts
        baseline_path.write_text(json.dumps(baseline, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(f"source-reading: 基準値を書き直した（ファイル {len(counts)}、読む回数 {total}）")
        return 0

    allowed: dict[str, int] = baseline.get("files", {})
    ng: list[str] = []
    for name, n in counts.items():
        base = allowed.get(name)
        if base is None:
            ng.append(f"NG {name}: 実装のソースを読む試験が新しく入った（{n} 回）。値や動きで確かめる試験にする。"
                      f"どうしても文字でしか見張れない整合の検査なら、`{BASELINE_NAME}` の keep に理由を書く")
        elif n > base:
            ng.append(f"NG {name}: 実装のソースを読む回数が増えた（{base} → {n}）。値や動きで確かめる試験にする")
    for name in sorted(allowed):
        if name not in counts:
            print(f"info {name}: もう実装を読まない。`--update` で基準値から外してよい")
        elif counts[name] < allowed[name]:
            print(f"info {name}: 減った（{allowed[name]} → {counts[name]}）。`--update` で基準値を下げる")
    if ng:
        print("\n".join(ng))
        print(f"source-reading: NG {len(ng)} 件（ファイル {len(counts)}、読む回数 {total}、基準 {sum(allowed.values())}）")
        return 1
    print(f"source-reading: OK（ファイル {len(counts)}、読む回数 {total}、基準 {sum(allowed.values())}）")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
