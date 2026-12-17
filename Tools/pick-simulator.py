#!/usr/bin/env python3
"""その場にある いちばん新しい iPhone シミュレータの名前を出す。

**機種名を CI に直書きしない。** `xcode: latest` は Xcode が上がるたびに
入っているシミュレータが入れ替わる。消えた機種を指すと
「そんな行き先は無い」でテストの段が落ちる——原因が分かりにくく、
しかも直すたびにまた古くなる。
"""
import json
import os
import re
import subprocess
import sys


def available_iphones(payload):
    return [device["name"]
            for devices in payload.get("devices", {}).values()
            for device in devices
            if device.get("isAvailable") and device.get("name", "").startswith("iPhone")]


def newest(names):
    """「iPhone 17 Pro Max」> 「iPhone 17 Pro」> 「iPhone 17」> 「iPhone 16」。

    数字が読めない名前（iPhone SE など）は 0 扱いで後ろに回す。
    """
    def key(name):
        found = re.search(r"\d+", name)
        return (int(found.group()) if found else 0, "Pro" in name, len(name))
    return sorted(names, key=key)[-1] if names else ""


def runtime_version(runtime):
    """「com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4」→ (27, 2)。iOS でなければ None"""
    found = re.search(r"\.iOS-(\d+)-(\d+)", runtime)
    return (int(found.group(1)), int(found.group(2))) if found else None


def udid_for(name, payload):
    """その名前のシミュレータを1台に決めて UDID を返す（無ければ None）。

    2026-12-04 判断（run 2149 の Mac の重さの記録）: 同じ名前のシミュレータが iOS ごとに2台ある。名前で渡すと、
    `simctl boot` と xcodebuild（`-destination name=`）が別の台を起こし、大型の段で2台、中型の段で3台が同時に動いて、
    ランナーが応答しなくなった（負荷 900、スワップ）。名前を使う所は全部、ここで決めた1台の UDID で渡す。
    起動済みの台を先に（段をまたいで同じ台になる）、次に新しい iOS、次に UDID の順で選ぶ"""
    found = []
    for runtime, devices in payload.get("devices", {}).items():
        version = runtime_version(runtime)
        if version is None:
            continue
        for d in devices:
            if d.get("isAvailable") and d.get("name") == name:
                found.append((d.get("state") == "Booted", version, runtime, d["udid"]))
    return max(found)[3] if found else None


def is_udid(text):
    return re.fullmatch(r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}", text) is not None


def main():
    # UDID をそのまま渡されたら、一覧を取らずに返す（起こしたあとの `simctl list` は数分戻らないことがある・札 #961）
    if len(sys.argv) == 3 and sys.argv[1] == "--udid" and is_udid(sys.argv[2]):
        print(sys.argv[2])
        return 0
    # 環境変数 `SIM_UDID`（`.github/actions/mac-test-part` が起こす前に1回だけ決める）があれば、それを返す。
    # シミュレーターを起こしたあとの `simctl list` は 196 秒戻らなかった（run 49945886508）。名前→UDID の決め方はここ1か所
    # `SIM_UDID_FOR` は、その UDID を決めたときの機種名。違う名前を頼まれたら使わない（別の機種の段で取り違えない）
    if len(sys.argv) == 3 and sys.argv[1] == "--udid" and is_udid(os.environ.get("SIM_UDID", "")) \
            and os.environ.get("SIM_UDID_FOR") == sys.argv[2]:
        print(os.environ["SIM_UDID"])
        return 0
    raw = subprocess.run(["xcrun", "simctl", "list", "devices", "available", "-j"],
                         capture_output=True, text=True, check=True).stdout
    # `--udid <名前>`: その名前の1台の UDID（UDID を渡せばそのまま返す）。シミュレータを名前で扱う所は全部これを通す
    if len(sys.argv) == 3 and sys.argv[1] == "--udid":
        if is_udid(sys.argv[2]):
            print(sys.argv[2])
            return 0
        udid = udid_for(sys.argv[2], json.loads(raw))
        if not udid:
            print(f"シミュレータ「{sys.argv[2]}」がありません。", file=sys.stderr)
            return 1
        print(udid)
        return 0
    name = newest(available_iphones(json.loads(raw)))
    if not name:
        print("使える iPhone シミュレータが見つかりませんでした。", file=sys.stderr)
        return 1
    print(name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
