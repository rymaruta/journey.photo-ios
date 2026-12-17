#!/usr/bin/env python3
"""控えを使った組みで、変えていないファイルだけを「組み直さない」ようにする（2026-12-17・札 #961・Mac の試験の待ち時間）。

    python3 Tools/normalize-mtimes.py save [<置き場>]      # 控えを作る回: 組んだ後に、各ファイルの印（sha1）と更新時刻を控えの中に残す
    python3 Tools/normalize-mtimes.py restore [<置き場>]   # 控えを戻した後: 印が同じファイルだけ、残した更新時刻に戻す

**なぜ**: `actions/checkout` で作った作業ツリーは、どのファイルの更新時刻も「その回に取り出した時刻」になる。
Xcode は入力の更新時刻が控え（DerivedData）に残した時刻と違うと、そのファイルを組み直す。
控えを戻しても、アプリ側の全 Swift を組み直していた（run 49934426221 の記録: アプリ 9.0 分・単体テスト 8.9 分・UI テスト 4.7 分）。

**安全の作り（2026-12-17 の見直し）**: 前の版は、中身のハッシュから時刻を作っていたので、変えたファイルの時刻が
控えの組み立てより古くなることがあり、Xcode が「更新時刻が新しいか」で見る道があると、**変更を見落として古い組みで試験が通る**危険があった。
いまの作りは、時刻を戻すのは**中身の印が保存したときと同じファイルだけ**。ほかは（変えたファイル、新しいファイル、
マニフェストに無いファイル）checkout した時刻のまま、つまり控えの組み立てより必ず新しい。
Xcode の判定が「更新時刻が一致するか」でも「新しいか」でも、変えたファイルは組み直される。

- 保存した時刻が今より新しい（時計のずれ）ファイルは戻さない。戻すと、あとで変えたファイルの方が古く見える
- `.git`・`build`・`node_modules` とシンボリックリンクは触らない
- マニフェストが無い・壊れている・版が違うときは、何もしない（今までどおり全部組み直し）。警告を1行出す
- マニフェストは `~/Library/Developer/Xcode/DerivedData/JourneyPhoto-*/Build/` に置く（控えの path に含まれるので、控えと一緒に保存・復元される）
- **確かめた物は Swift のソースだけ**（実験 run 49945886508 と、変えた値を見る試験。札 #961）。画像・plist・strings・フォントなどの扱いは確かめていない
  （どれも「印が同じなら時刻を戻す、違えば今の時刻」の同じ規則）
"""
import glob
import hashlib
import json
import os
import sys
import time

VERSION = 1
MANIFEST_NAME = "source-manifest.json"
SKIP = {".git", "build", "node_modules", ".build", ".swiftpm"}


def digest(path):
    h = hashlib.sha1()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def files(root):
    for folder, names, found in os.walk(root):
        names[:] = [n for n in names if n not in SKIP]
        for name in found:
            path = os.path.join(folder, name)
            if os.path.islink(path) or not os.path.isfile(path):
                continue
            yield os.path.relpath(path, root), path


def build_manifest(root):
    entries = {}
    for rel, path in files(root):
        try:
            entries[rel] = [digest(path), os.stat(path).st_mtime_ns]
        except OSError:
            continue  # 読めない・途中で消えたファイルは記録しない（戻すときは「記録に無い」扱いで、今の時刻のまま）
    return {"version": VERSION, "files": entries}


def manifest_paths(derived):
    """DerivedData の JourneyPhoto-* の下の Build（控えの path に含まれる所）"""
    return [os.path.join(d, "Build", MANIFEST_NAME) for d in sorted(glob.glob(os.path.join(derived, "JourneyPhoto-*")))
            if os.path.isdir(os.path.join(d, "Build"))]


def save(root, derived):
    manifest = build_manifest(root)
    targets = manifest_paths(derived)
    for target in targets:
        with open(target, "w", encoding="utf-8") as handle:
            json.dump(manifest, handle)
    return len(manifest["files"]), len(targets)


def load(derived):
    found = [p for p in manifest_paths(derived) if os.path.isfile(p)]
    if not found:
        return None
    found.sort(key=os.path.getmtime, reverse=True)
    try:
        with open(found[0], encoding="utf-8") as handle:
            data = json.load(handle)
        if data.get("version") != VERSION or not isinstance(data.get("files"), dict):
            return None
        return data["files"]
    except (OSError, ValueError, AttributeError):
        return None


def restore(root, derived, now_ns=None):
    """印が同じファイルだけ、保存した時刻に戻す。戻した数と、触らなかった数を返す（マニフェストが使えなければ None）"""
    saved = load(derived)
    if saved is None:
        return None
    now_ns = time.time_ns() if now_ns is None else now_ns
    restored = left = 0
    for rel, path in files(root):
        entry = saved.get(rel)
        try:
            same = (isinstance(entry, list) and len(entry) == 2 and isinstance(entry[1], int)
                    and entry[1] <= now_ns and digest(path) == entry[0])
        except OSError:
            same = False
        if same:
            os.utime(path, ns=(entry[1], entry[1]))
            restored += 1
        else:
            left += 1
    return restored, left


def main(argv):
    if len(argv) < 2 or argv[1] not in ("save", "restore"):
        print("使い方: normalize-mtimes.py save|restore [<置き場>]", file=sys.stderr)
        return 2
    root = os.path.abspath(argv[2] if len(argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    derived = os.environ.get("JP_DERIVED_DATA", os.path.expanduser("~/Library/Developer/Xcode/DerivedData"))
    if argv[1] == "save":
        count, targets = save(root, derived)
        if targets == 0:
            print("::warning::DerivedData に JourneyPhoto-* の Build が無いので、更新時刻の記録を残せませんでした")
        print(f"更新時刻の記録を残しました: {count} ファイル・{targets} か所")
        return 0
    result = restore(root, derived)
    if result is None:
        print("::warning::更新時刻の記録が無い・壊れている・版が違うので、全部のファイルを新しい扱いにします（全部組み直し）")
        return 0
    print(f"更新時刻を戻しました: 同じ中身 {result[0]} ファイル・戻さない {result[1]} ファイル")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
