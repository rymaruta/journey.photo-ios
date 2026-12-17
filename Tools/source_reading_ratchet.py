#!/usr/bin/env python3
"""単体テストが「アプリのソースの文字」を照らす試験を、これ以上増やさない見張り（札 #961・#816）。

アプリの Swift の書き方（関数の呼び方、修飾子の並び、文字列の並び）を `AppSources.text/code` で読んで
`contains` で照らす試験は、実装を直すたびに壊れ、動きの不具合は見つけない。値や動きで確かめる試験に替える。

数え方（2026-12-17 判断）:
  (b) 壊れやすい試験 = `Tests/JourneyPhotoTests/*.swift` の中の `AppSources.text(` / `AppSources.code(` のうち、
      `Sources/...` の実装を読むもの（`"Sources/"` で始まる文字、`"Sources/" + "JourneyPhoto/…"` のように分けた書き方、
      文字でない引数も数える）。注記の行（`//`）は数えない。
      - 読む補助関数（`func source(_ path:)` や `let read = { … }`）を作ったら、その補助関数を呼ぶ所も1回ずつ数える
        （包んで数を減らさせない）。
      - ファイルごとの回数を `Tools/source-reading-baseline.json` の `files` に置く。
  (a) 数えないもの:
      - 設定・資料・ワークフロー・UI テストなど、`Sources/` の外のファイルを読む検査（整合の検査）
      - `keep` に載せたファイル。**理由つき**（どの不具合、どの審査の決まり、どの全体の見張りか）。
        関数名では外さない（名前に Wording などを付けても数から外れない）。

比べ方（A の UI テストの見張りと同じ）: **増えたら NG。減っても NG**（減らした PR が `--update` で基準を下げる）。
`--update` は数を**下げるときだけ**基準を書き直し、増えているときは拒む。

使い方:
  python3 Tools/source_reading_ratchet.py            # 見張る（NG があれば終了コード 1）
  python3 Tools/source_reading_ratchet.py --update   # 下げるときだけ基準を書き直す
  python3 Tools/source_reading_ratchet.py --root DIR # 別の作業ツリーの数を出す（前後の比べ用）
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "Tools" / "source-reading-baseline.json"
TESTS_DIR = "Tests/JourneyPhotoTests"

FUNC = re.compile(r"^[ \t]*(?:@\w+[ \t]+)*(?:private |fileprivate |static |nonisolated )*func (\w+)", re.M)
CALL = re.compile(r"AppSources\.(?:text|code)\(\s*([^\n]*)")
CLOSURE_HELPER = re.compile(r"(?:let|var)\s+(\w+)\s*(?::[^=\n]+)?=\s*\{[^\n]*AppSources\.(?:text|code)\(")
DIRECT = re.compile(r"(?:String|Data)\(contentsOf(?:File)?:")


def _is_implementation_read(arg: str) -> bool:
    """呼び出しの最初の引数が、実装（`Sources/…`）を読むものか。文字でない引数も実装として数える"""
    arg = arg.strip()
    if arg.startswith('"'):
        return arg[1:].startswith("Sources")
    return True


def _strip_comments(text: str) -> str:
    return "\n".join("" if line.lstrip().startswith("//") else line for line in text.split("\n"))


def count_file(text: str) -> int:
    """このファイルの (b) の数"""
    text = _strip_comments(text)
    spans = [(m.start(), m.group(1)) for m in FUNC.finditer(text)]

    def owner_of(pos: int) -> tuple[str, int]:
        owner, end = "", len(text)
        for i, (start, name) in enumerate(spans):
            if start <= pos:
                owner = name
                end = spans[i + 1][0] if i + 1 < len(spans) else len(text)
            else:
                break
        return owner, end

    total = 0
    helpers: set[str] = set()
    for m in CALL.finditer(text):
        if not _is_implementation_read(m.group(1)):
            continue
        total += 1
        owner, _ = owner_of(m.start())
        if owner and not owner.startswith("test"):
            helpers.add(owner)
    for m in CLOSURE_HELPER.finditer(text):
        helpers.add(m.group(1))
    # 読む補助関数を呼ぶ所も1回ずつ数える（定義 `func name(` は数えない）
    for name in helpers:
        calls = len(re.findall(r"(?<![\w.])" + re.escape(name) + r"\(", text))
        defs = len(re.findall(r"func " + re.escape(name) + r"\b", text))
        total += max(0, calls - defs)
    # `AppSources` を通さず、実装の元のファイルを直に読むもの
    for m in DIRECT.finditer(text):
        owner, end = owner_of(m.start())
        body = text[m.start():end]
        if "Sources/JourneyPhoto" in body or "#filePath" in body:
            total += 1
    return total


def load_baseline() -> dict:
    if BASELINE.exists():
        return json.loads(BASELINE.read_text(encoding="utf-8"))
    return {"files": {}, "keep": {}}


def scan(root: Path, keep: set[str]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for path in sorted((root / TESTS_DIR).glob("*.swift")):
        if path.name == "AppSources.swift" or path.name in keep:
            continue
        n = count_file(path.read_text(encoding="utf-8"))
        if n:
            counts[path.name] = n
    return counts


def compare(counts: dict[str, int], baseline: dict) -> list[str]:
    """基準値との食い違い（増えても減っても NG）"""
    allowed: dict[str, int] = baseline.get("files", {})
    out: list[str] = []
    for name, reason in baseline.get("keep", {}).items():
        if not str(reason).strip():
            out.append(f"source-reading: keep の {name} に理由が無い。どの不具合・審査の決まりを守るかを書く")
    for name, n in sorted(counts.items()):
        base = allowed.get(name)
        if base is None:
            out.append(f"source-reading: {name} が実装のソースを読む試験を新しく持った（{n} 回）。値や動きで確かめる試験にする。"
                       f"文字でしか守れない不具合・審査・安全の配線なら `Tools/source-reading-baseline.json` の keep に理由を書く")
        elif n > base:
            out.append(f"source-reading: {name} の実装を読む回数が増えた（{base} → {n}）。値や動きで確かめる試験にする")
        elif n < base:
            out.append(f"source-reading: {name} の実装を読む回数が減った（{base} → {n}）。"
                       f"`python3 Tools/source_reading_ratchet.py --update` で基準値を下げる")
    for name in sorted(allowed):
        if name not in counts:
            out.append(f"source-reading: {name} はもう実装を読まない（基準 {allowed[name]}）。"
                       f"`python3 Tools/source_reading_ratchet.py --update` で基準値から外す")
    return out


def check(root: Path = ROOT) -> list[str]:
    baseline = load_baseline()
    return compare(scan(root, set(baseline.get("keep", {}))), baseline)


def update(root: Path = ROOT) -> tuple[bool, str]:
    """下げるときだけ書き直す。増えている所があれば書かず (False, 理由)"""
    baseline = load_baseline()
    counts = scan(root, set(baseline.get("keep", {})))
    allowed = baseline.get("files", {})
    ups = [f"{n}（{allowed.get(n)} → {c}）" if n in allowed else f"{n}（新しく {c}）"
           for n, c in sorted(counts.items()) if c > allowed.get(n, 0)]
    if ups:
        return False, "増えているので基準を書き直さない: " + "、".join(ups)
    baseline["files"] = counts
    BASELINE.write_text(json.dumps(baseline, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return True, f"基準値を下げた（ファイル {len(counts)}、読む回数 {sum(counts.values())}）"


def main(argv: list[str]) -> int:
    if "--root" in argv:
        root = Path(argv[argv.index("--root") + 1]).resolve()
        counts = scan(root, set(load_baseline().get("keep", {})))
        print(f"source-reading: ファイル {len(counts)}、読む回数 {sum(counts.values())}（{root}）")
        return 0
    if "--update" in argv:
        ok, message = update()
        print(f"source-reading: {message}")
        return 0 if ok else 1
    messages = check()
    if messages:
        print("\n".join(messages))
        return 1
    base = load_baseline()
    print(f"source-reading: OK（ファイル {len(base.get('files', {}))}、読む回数 {sum(base.get('files', {}).values())}）")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
