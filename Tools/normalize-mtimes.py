#!/usr/bin/env python3
"""ファイルの更新時刻を、中身から決める（2026-12-17・札 #961・Mac の試験の待ち時間）。

    python3 Tools/normalize-mtimes.py [<置き場>]      # 省略は、この道具のあるリポジトリ

**なぜ**: `actions/checkout` で作った作業ツリーは、どのファイルの更新時刻も「その回に取り出した時刻」になる。
Xcode は、入力の更新時刻が控え（DerivedData）に残した時刻と違うと、そのファイルを組み直す。
控えを戻しても全部の Swift を組み直していた（run 49934426221 の記録: アプリ 9.0 分・単体テスト 8.9 分・UI テスト 4.7 分。
パッケージの部品だけが控えのまま使われ、アプリ側は全ファイルが `SwiftCompile` に並んだ）。
更新時刻を「中身のハッシュ」から決めれば、同じ中身のファイルはいつの回でも同じ時刻になり、
変わったファイルだけが組み直される。中身が変われば時刻も変わるので、古い組み立てを使い回す心配はない。

- 時刻は 2017-07-14 から約 6 年分の範囲（未来にならない）。同じ中身は必ず同じ時刻
- `.git` と `build` と `node_modules` は触らない。`JourneyPhoto.xcodeproj`（XcodeGen が作る）は触る
  （作り直されるたびに時刻が替わると、プロジェクトが変わった扱いになるため）
- 控えを書く回（main の TestFlight）と、読む回（PR・枝）の両方でそろえて呼ぶ。片方だけでは当たらない
"""
import hashlib
import os
import sys

BASE = 1_500_000_000
SPAN = 200_000_000
SKIP = {".git", "build", "node_modules", ".build", ".swiftpm"}


def stamp(path):
    digest = hashlib.sha1()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return BASE + int.from_bytes(digest.digest()[:8], "big") % SPAN


def normalize(root):
    count = 0
    for folder, names, files in os.walk(root):
        names[:] = [n for n in names if n not in SKIP]
        for name in files:
            path = os.path.join(folder, name)
            if os.path.islink(path) or not os.path.isfile(path):
                continue
            seconds = stamp(path)
            if os.stat(path).st_mtime_ns != seconds * 1_000_000_000:
                os.utime(path, ns=(seconds * 1_000_000_000, seconds * 1_000_000_000))
            count += 1
    return count


def main(argv):
    root = argv[1] if len(argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    print(f"更新時刻を中身から決めました: {normalize(os.path.abspath(root))} ファイル")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
