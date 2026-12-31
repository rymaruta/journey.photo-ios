#!/usr/bin/env python3
"""設定ファイルの形と、ファイルをまたいだ約束を確かめる。

Xcode が無い環境で踏みやすいのは「設定の食い違い」で、しかも**ビルドは通って
実行時に落ちる**（`AppConfig` は値が欠けていたら `fatalError` で止める）。
機械で見られるところは見る:

  1. project.yml が YAML として読めて、必要なキーがある
  2. PrivacyInfo.xcprivacy が plist として読める
  3. Assets の Contents.json が JSON として読めて、参照する画像が在る
  4. **AppConfig が読む Info.plist のキーが、project.yml に全部ある**
  5. **project.yml が参照する $(VAR) が、prod と staging の両方にある**
     ——片方だけだと、その構成のビルドが起動直後に落ちる
"""
import json
import plistlib
import re
import sys
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# **Web 側の置き場は差し替えられる。** `Tools/verify.sh` は
# `check-api-parity.py` に `PHOTO_GALLERY` を渡せるのに、こちらは
# 隣の `../photo-gallery` 固定だった——別の作業枝を出しているときに
# 「サーバーにその設定が無い」と誤って赤くなる。**同じ口を見る**
WEB = Path(os.environ.get("PHOTO_GALLERY") or (ROOT.parent / "photo-gallery")).resolve()
errors = []


def fail(message):
    errors.append(message)


# ---- 1. project.yml -------------------------------------------------------
project_text = (ROOT / "project.yml").read_text(encoding="utf-8")
try:
    import yaml  # type: ignore
    project = yaml.safe_load(project_text)
except ModuleNotFoundError:
    project = None
    print("[skip] PyYAML が無いので project.yml の構造検査は飛ばす（文字列の検査だけ行う）")

if project is not None:
    for key in ("name", "targets", "schemes", "packages"):
        if key not in project:
            fail(f"project.yml に {key} がありません")
    target = (project.get("targets") or {}).get("JourneyPhoto")
    if not target:
        fail("project.yml に JourneyPhoto ターゲットがありません")
    else:
        configs = target.get("configFiles") or {}
        for build in ("Debug", "Release"):
            path = configs.get(build)
            if not path:
                fail(f"configFiles に {build} がありません")
            elif not (ROOT / path).exists():
                fail(f"{build} の xcconfig が見つかりません: {path}")

# ---- 2. プライバシーマニフェスト -------------------------------------------
privacy_path = ROOT / "Sources/JourneyPhoto/Resources/PrivacyInfo.xcprivacy"
try:
    privacy = plistlib.loads(privacy_path.read_bytes())
except Exception as e:  # noqa: BLE001
    privacy = {}
    fail(f"PrivacyInfo.xcprivacy を plist として読めません: {e}")
else:
    for key in ("NSPrivacyTracking", "NSPrivacyCollectedDataTypes", "NSPrivacyAccessedAPITypes"):
        if key not in privacy:
            fail(f"PrivacyInfo.xcprivacy に {key} がありません")

# ---- 3. アセットカタログ ---------------------------------------------------
for contents in (ROOT / "Sources/JourneyPhoto/Assets.xcassets").rglob("Contents.json"):
    try:
        data = json.loads(contents.read_text(encoding="utf-8"))
    except Exception as e:  # noqa: BLE001
        fail(f"{contents.relative_to(ROOT)} が JSON として読めません: {e}")
        continue
    for image in data.get("images", []):
        name = image.get("filename")
        if name and not (contents.parent / name).exists():
            fail(f"{contents.relative_to(ROOT)} が参照する {name} がありません")

# ---- 4. AppConfig が読むキー ----------------------------------------------
app_config = (ROOT / "Sources/JourneyPhoto/Config/AppConfig.swift").read_text(encoding="utf-8")
needed_plist_keys = set(re.findall(r'require(?:URL)?\("([^"]+)"\)', app_config))
for key in sorted(needed_plist_keys):
    if key not in project_text:
        fail(f"AppConfig が読む Info.plist のキー {key} が project.yml にありません")

# ---- 5. xcconfig の変数 ----------------------------------------------------
used_vars = set(re.findall(r"\$\(([A-Z0-9_]+)\)", project_text))
# Xcode が自前で持つ変数は対象外
builtin = {"PRODUCT_NAME", "EXECUTABLE_NAME", "SRCROOT", "PROJECT_DIR", "TARGET_NAME",
           "DEVELOPMENT_LANGUAGE"}
# **project.yml の settings で定義している変数も対象外。**
# 版番号のように、xcconfig ではなくビルド設定側に置くものがある
builtin |= set(re.findall(r"^\s+([A-Z][A-Z0-9_]+):", project_text, re.MULTILINE))
for name in ("Production", "Staging"):
    text = (ROOT / f"Config/{name}.xcconfig").read_text(encoding="utf-8")
    defined = set(re.findall(r"^\s*([A-Z0-9_]+)\s*=", text, re.MULTILINE))
    for var in sorted(used_vars - builtin - defined):
        fail(f"{name}.xcconfig に {var} がありません（この構成のビルドは起動直後に落ちます）")

# ---- 6. 権限を求める文が2言語そろっているか -------------------------------
#
# **ここが片方だけだと、その言語の端末に別の言語のダイアログが出る。**
# 画面の文字は `check-swift-refs.js` が見張っているが、OS が出す文は
# InfoPlist.strings 側なので、ここで見る。
usage_keys = {k for k in project_text.split() if k.startswith("NS") and k.endswith("UsageDescription:")}
usage_keys = {k.rstrip(":") for k in usage_keys}
strings_dir = ROOT / "Sources/JourneyPhoto/Resources"
for lang in ("ja", "en"):
    path = strings_dir / f"{lang}.lproj" / "InfoPlist.strings"
    if not path.exists():
        fail(f"{lang}.lproj/InfoPlist.strings がありません")
        continue
    text = path.read_text(encoding="utf-8")
    for key in sorted(usage_keys):
        if f'"{key}"' not in text:
            fail(f"{lang}.lproj/InfoPlist.strings に {key} がありません"
                 f"（この言語の端末に別の言語のダイアログが出ます）")

# ---- 7. 版番号が1か所か -----------------------------------------------------
#
# **Info.plist に直の値を書かない。** ビルド設定と食い違っても気づけず、
# TestFlight は同じビルド番号を受け付けないので毎回はねられる。
for key, setting in (("CFBundleShortVersionString", "MARKETING_VERSION"),
                     ("CFBundleVersion", "CURRENT_PROJECT_VERSION")):
    line = next((l for l in project_text.splitlines() if l.strip().startswith(f"{key}:")), "")
    if f"$({setting})" not in line:
        fail(f"project.yml の {key} は $({setting}) にしてください"
             f"（直の値だとビルド設定と食い違い、TestFlight にはねられます）: {line.strip()}")

# ---- 7.5 SWIFT_VERSION が Xcode の受け取る値か ------------------------------
#
# **ツールチェーンの版（5.9・6.0.3）ではなく「言語モード」を書く欄。**
# Xcode が受けるのは 4.0 / 4.2 / 5.0 / 6.0 だけで、それ以外は
#   error: SWIFT_VERSION '5.9' is unsupported
# で**ビルドの最初に落ちる**。手元（swift build）は project.yml を読まないので
# 気づけない＝CI で初めて分かる種類の間違い。
ALLOWED_SWIFT_VERSIONS = {"4.0", "4.2", "5.0", "6.0"}
for found in re.findall(r'SWIFT_VERSION:\s*"?([0-9.]+)"?', project_text):
    if found not in ALLOWED_SWIFT_VERSIONS:
        fail(f"project.yml の SWIFT_VERSION（{found}）は Xcode が受け取りません"
             f"（言語モードを書く欄です。使えるのは "
             f"{' / '.join(sorted(ALLOWED_SWIFT_VERSIONS))}）")

# ---- 8. Bundle ID が CI と揃っているか -------------------------------------
#
# **ずれていると署名が通らない。** しかも気づくのは CI で10分待ったあと。
# ID を取り替える場面（誰かに取られていた）で必ず踏む。
codemagic_path = ROOT / "codemagic.yaml"
if codemagic_path.exists():
    codemagic_text = codemagic_path.read_text(encoding="utf-8")
    prod = (ROOT / "Config/Production.xcconfig").read_text(encoding="utf-8")
    m = re.search(r"^\s*JP_BUNDLE_ID\s*=\s*(\S+)", prod, re.MULTILINE)
    bundle_id = m.group(1) if m else ""
    for key in ("bundle_identifier", "BUNDLE_ID"):
        for found in re.findall(rf"{key}:\s*(\S+)", codemagic_text):
            if found != bundle_id:
                fail(f"codemagic.yaml の {key}（{found}）が "
                     f"Production.xcconfig の JP_BUNDLE_ID（{bundle_id}）と違います"
                     f"（署名が通らず、CI で10分待ったあとに落ちます）")

# ---- 9. ビルド番号の段が、仮の値に戻っていないか ---------------------------
#
# **`APP_APPLE_ID` は CI が Bundle ID から引く**（`Tools/app-apple-id.sh`）。
# 仮の数字（`0000000000`）が書き戻されると、**その数字のアプリ**を探しに行き、
# 他人のアプリの枠を見に行くか、意味の分からない失敗になる。
if codemagic_path.exists():
    if "0000000000" in codemagic_text:
        fail("codemagic.yaml に仮の APP_APPLE_ID（0000000000）が残っています"
             "（空にすると Bundle ID から自動で引きます）")

# ---- 10. 通知の文面が、両方の言語に在るか -----------------------------------
#
# **片方だけだと、iOS は鍵の文字列をそのまま通知に出す**
# （「NOTIF_LIKE」と書かれた通知が届く）。サーバーは鍵しか送らないので
# （`api-user/src/notify.ts` の `LOC_KEYS`）、ここが唯一の文面。
notif_keys = {}
for lang in ("ja", "en"):
    path = ROOT / f"Sources/JourneyPhoto/Resources/{lang}.lproj/Localizable.strings"
    if not path.exists():
        fail(f"{lang}.lproj/Localizable.strings がありません（通知の文面がそこにしか無い）")
        continue
    text = path.read_text(encoding="utf-8")
    notif_keys[lang] = set(re.findall(r'"(NOTIF_[A-Z_]+)"\s*=', text))

if len(notif_keys) == 2:
    for lang, other in (("ja", "en"), ("en", "ja")):
        for key in sorted(notif_keys[lang] - notif_keys[other]):
            fail(f"通知の文面 {key} が {other}.lproj にありません"
                 f"（その言語の端末に「{key}」という文字列が通知として届きます）")
    # サーバーが送る鍵と揃っているか（写し間違いを黙って通さない）
    server = WEB / "api-user" / "src" / "notify.ts"
    if server.exists():
        sent = set(re.findall(r'"(NOTIF_[A-Z_]+)"', server.read_text(encoding="utf-8")))
        for key in sorted(sent - notif_keys["ja"]):
            fail(f"サーバーが送る通知の鍵 {key} が Localizable.strings にありません")
    else:
        # **黙って飛ばさない。** CI は photo-gallery を取ってこないので
        # ここは必ず飛ぶ——「見張っている」と書いたまま見ていない、を作らない
        print("--  サーバー側の鍵との突き合わせは飛ばした（photo-gallery が隣に無い）")

# ---- 11. プッシュの環境が、サーバーの送り先と揃っているか -------------------
#
# **ここがずれると、宛先が消える。** 端末のトークンはビルドの
# `aps-environment` で sandbox / production のどちらかに決まる。
# サーバー（`deploy-api.yml` の `apnsHost`）が別の側へ送ると APNs は
# `400 BadDeviceToken` を返し、`apns.ts` はそれを「無効な宛先」と判じて
# **消す**——「許可したのに二度と届かない」という、いちばん追いにくい
# 壊れ方になる。
APS_ENVIRONMENTS = {}
for name in ("Debug", "Release"):
    path = ROOT / f"Sources/JourneyPhoto/JourneyPhoto.{name}.entitlements"
    if not path.exists():
        fail(f"{name} の entitlements がありません（プッシュの環境を決める唯一の場所）")
        continue
    try:
        APS_ENVIRONMENTS[name] = plistlib.loads(path.read_bytes()).get("aps-environment")
    except Exception as e:  # noqa: BLE001
        fail(f"{path.name} を plist として読めません: {e}")

expected = {"Debug": "development", "Release": "production"}
for name, want in expected.items():
    got = APS_ENVIRONMENTS.get(name)
    if name in APS_ENVIRONMENTS and got != want:
        fail(f"{name} の aps-environment が {got}（{want} のはず）"
             f"——サーバーの送り先とずれると、APNs の 400 で宛先が消えます")

# project.yml が構成ごとに entitlements を指しているか。
#
# **名前が出てくるかだけでは見張れない。** Debug と Release を入れ替えても
# 「両方の名前がある」ので素通りする——それは、この検査が防ごうとしている
# 事故（Release を development で署名し、本番の APNs へ送って宛先が消える）
# そのもの。構成ごとの割り当てを見る。
assigned = {}
try:
    import yaml  # 手元にはある。CI（macOS ランナー）に無ければ下の綴りで見る
    configs = (yaml.safe_load(project_text).get("targets", {})
               .get("JourneyPhoto", {}).get("settings", {}).get("configs", {}))
    assigned = {name: (configs.get(name) or {}).get("CODE_SIGN_ENTITLEMENTS")
                for name in expected}
except ImportError:
    for name in expected:
        found = re.search(rf"^\s*{name}:\s*\n\s*CODE_SIGN_ENTITLEMENTS:\s*(\S+)",
                          project_text, re.MULTILINE)
        assigned[name] = found.group(1) if found else None

for name in expected:
    want = f"Sources/JourneyPhoto/JourneyPhoto.{name}.entitlements"
    if assigned.get(name) != want:
        fail(f"project.yml の {name} が {want} を指していません"
             f"（いまは {assigned.get(name)}）"
             f"——入れ替わると、その環境で端末の宛先が消えます")

workflow = WEB / ".github" / "workflows" / "deploy-api.yml"
if not workflow.exists():
    # §10 と同じ理由で、**黙って飛ばさない**（CI では必ず飛ぶ）
    print("--  サーバーの送り先との突き合わせは飛ばした（photo-gallery が隣に無い）")
if workflow.exists():
    text = workflow.read_text(encoding="utf-8")
    # 本番は production の APNs、staging は sandbox
    if "apnsHost=api.push.apple.com" not in text:
        fail("deploy-api.yml が本番の APNs（api.push.apple.com）を指していません")
    if "apnsHost=api.sandbox.push.apple.com" not in text:
        fail("deploy-api.yml が staging の APNs（sandbox）を指していません")

# ---- アプリアイコン（App Store が弾く形になっていないか）------------------
#
# **透明を持った PNG は App Store が受け取らない**（`Invalid Bundle ... alpha
# channel`）。アイコンは `Tools/make-brand-assets.cjs` が透明なしで書くが、
# 手で差し替えたり別の道具で書き出したりすると簡単に混ざる。13分かけて
# アップロードの段で知るより、ここで落とす。
#
# PNG の頭（IHDR）だけ読む。Pillow はこの作業環境に無い。
icon = ROOT / "Sources/JourneyPhoto/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
if not icon.exists():
    fail(f"{icon.relative_to(ROOT)} がありません（App Store に出すアイコン）")
else:
    head = icon.read_bytes()[:33]
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        fail(f"{icon.name} が PNG として読めません")
    else:
        width = int.from_bytes(head[16:20], "big")
        height = int.from_bytes(head[20:24], "big")
        color_type = head[25]
        if (width, height) != (1024, 1024):
            fail(f"{icon.name} が {width}x{height} です（1024x1024 が要る）")
        # 4 = 灰色＋透明・6 = RGB＋透明。3（パレット）は tRNS で透明を持ちうる
        if color_type in (4, 6):
            fail(f"{icon.name} が透明を持っています（App Store が弾きます）。"
                 "`Tools/make-brand-assets.cjs` で作り直してください")
        elif color_type == 3 and b"tRNS" in icon.read_bytes()[:4096]:
            fail(f"{icon.name} がパレットの透明（tRNS）を持っています（App Store が弾きます）")

# ---- ワークフローの鍵の重複 -----------------------------------------------
#
# **同じ段に `env:` を2つ書くと、GitHub はワークフローごと読めなくなる**
# （`'env' is already defined`・実行ボタンを押した瞬間に落ちる）。ところが
# PyYAML は重複を**黙って後勝ち**で読むので、`yaml.safe_load` の検査は
# 素通りした（`7a4ed12` で実際に main を壊した）。重複を拒む読み方で読む。
try:
    import yaml  # type: ignore

    class _StrictLoader(yaml.SafeLoader):
        pass

    def _no_duplicates(loader, node, deep=False):
        seen = set()
        for key_node, _ in node.value:
            key = loader.construct_object(key_node, deep=deep)
            if key in seen:
                raise yaml.constructor.ConstructorError(
                    None, None, f"鍵 {key!r} が重複しています", key_node.start_mark)
            seen.add(key)
        return loader.construct_mapping(node, deep)

    _StrictLoader.add_constructor(
        yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _no_duplicates)
    for path in [*sorted((ROOT / ".github" / "workflows").glob("*.y*ml")),
                 ROOT / "codemagic.yaml", ROOT / "project.yml"]:
        if not path.exists():
            continue
        try:
            yaml.load(path.read_text(encoding="utf-8"), Loader=_StrictLoader)
        except yaml.YAMLError as e:
            fail(f"{path.relative_to(ROOT)} を読めません（GitHub / XcodeGen も弾きます）: {e}")
except ModuleNotFoundError:
    print("[skip] PyYAML が無いのでワークフローの鍵の重複は見ない")

# ---- 同梱の書体 -----------------------------------------------------------
# **名前を1字でも違えると、iOS は黙ってシステム書体で描く**（落ちもしない・
# ビルドも通る）。見出しが明朝にならないまま気づけないので、ここで3つを揃える:
#   project.yml の UIAppFonts ／ Resources/Fonts/ の実物 ／ JPFont が引く名前
FONTS_DIR = ROOT / "Sources/JourneyPhoto/Resources/Fonts"
listed = re.findall(r"""^\s+-\s+["']?([^\s"']+\.(?:ttf|otf))["']?\s*$""",
                    project_text.split("UIAppFonts:", 1)[1].split("CFBundleDevelopmentRegion", 1)[0],
                    re.M) if "UIAppFonts:" in project_text else []
if not listed:
    fail("project.yml の UIAppFonts が空です（見出しの明朝が出ません）")
for name in listed:
    if not (FONTS_DIR / name).exists():
        fail(f"UIAppFonts の {name} が Resources/Fonts/ にありません")
for stray in sorted(p.name for p in FONTS_DIR.glob("*.[ot]tf")):
    if stray not in listed:
        fail(f"Resources/Fonts/{stray} が UIAppFonts に載っていません（同梱されても使えない）")
jpfont = (ROOT / "Sources/JourneyPhoto/Core/Design/JPFont.swift").read_text(encoding="utf-8")
for ps in re.findall(r'static let \w+Name = "([^"]+)"', jpfont):
    # この repo はファイル名＝PostScript 名にしてある（`Tools/make-display-font.py`）
    if f"{ps}.ttf" not in listed and f"{ps}.otf" not in listed:
        fail(f"JPFont が引く {ps} に当たる書体が UIAppFonts にありません")
# **書体の名前を Sources に直に書かない**（`.custom("…"` ・ `UIFont(name: "…"`）。名前は
# JPFont の `*Name` か `TextOverlay.Face.fontName` に置き、上と下で突き合わせる。直に書くと
# 同梱していない名前でも黙ってシステム書体に落ち、ここで気づけない（2026-10-02: Plex を外したとき
# レビューで、`mono` を `.custom("IBMPlexMono-Regular"…` に戻しても何も落ちないと分かった）
for swift in sorted((ROOT / "Sources").rglob("*.swift")):
    for m in re.finditer(r'(?:\.custom\(|UIFont\(name:)\s*"([^"]+)"', swift.read_text(encoding="utf-8")):
        fail(f"{swift.relative_to(ROOT)}: 書体の名前 {m.group(1)} を直に書いています（JPFont の *Name に置く）")
# ストーリーの文字の書体（`TextOverlay.Face.fontName`）も同じく突き合わせる
overlay_src = (ROOT / "Sources/JourneyPhoto/Core/Text/TextOverlay.swift").read_text(encoding="utf-8")
face_block = overlay_src.split("var fontName: String? {", 1)[1].split("\n        }\n", 1)[0] \
    if "var fontName: String? {" in overlay_src else ""
face_names = re.findall(r'return "([^"]+)"', face_block)
if not face_names:
    fail("TextOverlay.Face.fontName が読めません（ストーリーの書体を突き合わせられない）")
# **どの iPhone にも入っている書体**（同梱しない・2026-09-29 に足した3つ）。ここに無い名前は
# 同梱が要る。**名前は Linux では確かめられない**——違っていても端末の太字に落ちるだけで
# 割れはしないが、実機で確かめること（`TextOverlay.Face` の注記）
IOS_SYSTEM_FONTS = {"HiraMaruProN-W4", "AmericanTypewriter-Bold", "SnellRoundhand-Bold"}
for ps in face_names:
    if ps in IOS_SYSTEM_FONTS:
        continue
    if f"{ps}.ttf" not in listed and f"{ps}.otf" not in listed:
        fail(f"ストーリーの文字が引く {ps} に当たる書体が UIAppFonts にありません")
for lic in ("OFL-ShipporiMincho.txt", "OFL-KleeOne.txt",
            "OFL-YuseiMagic.txt", "OFL-HachiMaruPop.txt"):
    if not (FONTS_DIR / lic).exists():
        fail(f"書体のライセンス {lic} がありません（OFL は同梱が条件）")

# **`$名前` の直後に全角文字を置かない**（`${名前}` と書く）。
# macOS の /bin/bash（3.2）は `$MARKETING（` の「（」のバイトまで名前として
# 読み、`set -u` の下で「unbound variable」で止まる。Linux の bash では
# 起きないので手元では気づけない（TestFlight run #92 がここで落ちた）
# 2026-12-17: `.github/actions/*/action.yml` も見る（`$built（` で PR の検証の UI テストが止まった）
for shell_file in sorted([*(ROOT / ".github/workflows").glob("*.yml"), *(ROOT / ".github/actions").glob("*/action.yml"),
                          *(ROOT / "Tools").glob("*.sh"),
                          ROOT / "codemagic.yaml"]):
    if not shell_file.exists():
        continue
    for number, line in enumerate(shell_file.read_text(encoding="utf-8").splitlines(), 1):
        if re.search(r"\$[A-Za-z_][A-Za-z0-9_]*[^\x00-\x7F]", line):
            fail(f"{shell_file.relative_to(ROOT)}:{number} の変数の直後に全角文字（${{名前}} と書く）")

# **リリースのたびに版を上げる**（2026-09-26 owner のルール・CLAUDE.md）。
# 上げているのは TestFlight のワークフローなので、その段が消えていないかを見る。
# 消えると、同じ版のまま TestFlight に並び、どのビルドか見分けられなくなる
testflight_yml = ROOT / ".github/workflows/ios-testflight.yml"
if testflight_yml.exists():
    flow = testflight_yml.read_text(encoding="utf-8")
    if "Tools/next-marketing-version.sh" not in flow:
        fail("ios-testflight.yml が表に出る版を上げていません（Tools/next-marketing-version.sh を呼ぶ）")
    if "testflight/" not in flow:
        fail("ios-testflight.yml が出した版の印（testflight/<版> のタグ）を付けていません")

    # **ビルド番号は表に出る版ごとに 1 から数える**（2026-10-18 owner の判断:
    # TestFlight の表示を「1.1.15 (1)」の形に）。版で絞らずに引くと全版通しの番号に戻り、
    # 版を決める前に引くと前の版で絞ってしまう
    number_step = re.search(r"- name: ビルド番号を決める\n(.*?)(?=\n      - name: )", flow, re.S)
    number_text = number_step.group(1) if number_step else ""
    marketing_at = number_text.find("Tools/next-marketing-version.sh")
    latest_at = number_text.find("get-latest-testflight-build-number")
    if latest_at == -1 or not re.search(
            r'get-latest-testflight-build-number "\$APP_APPLE_ID" \\\n\s+--pre-release-version "\$MARKETING"',
            number_text):
        fail("ios-testflight.yml の「ビルド番号を決める」が、その回の版（--pre-release-version \"$MARKETING\"）で絞って引いていません")
    if marketing_at == -1 or latest_at == -1 or marketing_at > latest_at:
        fail("ios-testflight.yml の「ビルド番号を決める」が、表に出る版を決める前にビルド番号を引いています")

# 手元用の `bump-build.sh` も同じ考え（版を変えたら 1・同じ版なら +1）。
# 写しの一時ディレクトリで流して確かめる（本物の project.yml は触らない）
def _bump_build_cases():
    import shutil
    import subprocess
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        tools = Path(tmp, "Tools")
        tools.mkdir()
        for name in ("bump-build.sh", "set-build-number.sh"):
            shutil.copy(ROOT / "Tools" / name, tools / name)
        # 最後に呼ぶ設定の検査は、ここでは空にする（この検査の中から自分を呼ばない）
        (tools / "check-config.py").write_text("", encoding="utf-8")
        (Path(tmp) / "project.yml").write_text(
            '    settings:\n        MARKETING_VERSION: "1.1.14"\n        CURRENT_PROJECT_VERSION: "124"\n',
            encoding="utf-8")

        def bump(*args):
            run = subprocess.run(["bash", str(tools / "bump-build.sh"), *args], capture_output=True, text=True)
            text = (Path(tmp) / "project.yml").read_text(encoding="utf-8")
            version = re.search(r'MARKETING_VERSION: "([0-9.]+)"', text)
            build = re.search(r'CURRENT_PROJECT_VERSION: "([0-9]+)"', text)
            return run.returncode, version and version.group(1), build and build.group(1)

        return [
            ("版を変えると 1", bump("1.1.15"), (0, "1.1.15", "1")),
            ("同じ版をもう一度渡すと +1", bump("1.1.15"), (0, "1.1.15", "2")),
            ("版を渡さないと +1", bump(), (0, "1.1.15", "3")),
            ("次の版でまた 1", bump("1.1.16"), (0, "1.1.16", "1")),
        ]

for label, got, want in _bump_build_cases():
    if got != want:
        fail(f"Tools/bump-build.sh: {label}になりません（版・ビルド番号）: 得たもの {got}・期待 {want}")

# ---- 枝の確認の絞り（`screens`）と「Mac でテスト済み」の数え方 -------------------
# 🔴 **絞った回を「テスト済み」と数えると、全部の UI テストが一度も回らずに main に入る**
# （2026-10-17）。数えるのは ios-testflight.yml の印の段だけで、その段は絞らない回にしか
# 走らない。印の名前・条件・数える側のどれかが崩れたら、ここで止める
MARK = "全部のテストが通った（PR の検証が数える印）"
pr_yml = ROOT / ".github/workflows/ios-pr.yml"
if testflight_yml.exists() and pr_yml.exists():
    import importlib.util as _ilu_reuse
    flow = testflight_yml.read_text(encoding="utf-8")
    pr_flow = pr_yml.read_text(encoding="utf-8")
    # 印の段の `if:` は**完全一致**で見る（`|| …` を足すだけで絞った回にも付く）
    # 単体・UI の段の結果も見る（`id` が消えると outcome は空になり、印が付かない＝安全側。下で id も見る）
    MARK_IF = ("!inputs.submit && (inputs.tests || inputs.storeShots) && steps.scope.outputs.full == 'true'"
               " && steps.unit.outcome == 'success' && steps.ui.outcome == 'success'")
    mark = re.search(r"- name: " + re.escape(MARK) + r"\n\s+if: \$\{\{(.+?)\}\}\s*\n", flow)
    if not mark:
        fail(f"ios-testflight.yml に「{MARK}」の段（if つき）がありません")
    elif mark.group(1).strip() != MARK_IF:
        fail(f"ios-testflight.yml の「{MARK}」の if が変わっています（絞った回にも付きうる）: {mark.group(1).strip()}")
    # **別々の Mac に分けて流す回の印**（2026-10-31・#429）。「まとめ」の job の同じ名前の段で、
    # 単体・先に流す分・分けた組の**全部**が success のときだけ付く。`always()` や `|| …` を足すと、落ちた回にも付く
    # 2026-12-02（札 #811）: 組んだ品はビルドだけの回の物を使い回すことがある（「テスト用ビルドを準備」が skipped）。
    # 先に流す分（単体を含む）が通った＝品があって流れたので、印は先に流す分と分けた組の両方が success のときだけ
    # 2026-12-31: macos-26（Xcode 26）の全部の緑は、配る版と Xcode が違うので数えない
    FINISH_MARK_IF = "needs.pre.result == 'success' && needs.ui.result == 'success' && inputs.runner != 'macos-26'"
    marks = re.findall(r"- name: " + re.escape(MARK) + r"\n\s+if: \$\{\{(.+?)\}\}\s*\n", flow)
    if len(marks) != 2 or marks[1].strip() != FINISH_MARK_IF:
        fail(f"ios-testflight.yml の「まとめ」の「{MARK}」の if が変わっています（分けた組が落ちても付きうる）: {marks[1:]}")
    # 分けた組は、単体と先に流す分の両方を待つ（`needs` に test-build と pre）。job の if は全部の回（split）と
    # 「先に流す分が success」だけ（`always()` や `|| …` を足すと、単体が落ちても分けた組が走る）
    ui_job = re.search(r"^  ui:\n(.*?)(?=^  \w[\w-]*:\n|\Z)", flow, re.M | re.S)
    UI_IF = "${{ !cancelled() && needs.shard-plan.outputs.split == 'true' && needs.pre.result == 'success' }}"
    if not ui_job or "needs: [shard-plan, test-build, pre]" not in ui_job.group(1) \
            or re.findall(r"^    if: (.+)$", ui_job.group(1), re.M) != [UI_IF]:
        fail("ios-testflight.yml の `ui`（分けた組）が、単体テストと先に流す分の両方を待っていません"
             f"（needs: [shard-plan, test-build, pre]・if: {UI_IF}）")
    else:
        # 組の数は `--plan <数>` と matrix で揃える（ずれると、流れない組・空の組ができる）
        parts = re.search(r"part: \[([0-9, ]+)\]", ui_job.group(1))
        plan_n = re.search(r"pick-ui-tests\.py --plan (\d+) ", flow)
        if not parts or not plan_n or [int(x) for x in parts.group(1).split(",")] != list(range(1, int(plan_n.group(1)) + 1)):
            fail("ios-testflight.yml の分けた組の matrix と `pick-ui-tests.py --plan <数>` の数が揃っていません")
    # **どの job を流すかの決め方は1か所**（2026-10-31・見直しの指摘。2026-12-02 に `--jobs` へまとめた・札 #811）。
    # 「UIテストの分割実行を判定」だけが `--jobs` を呼び、`build` の job もその答え（needs.shard-plan.outputs）を読む（式を2つ書くとずれる）
    if len(re.findall(r'pick-ui-tests\.py --jobs "\$\{SUBMIT:-\}" "\$\{STORE_SHOTS:-\}" "\$\{SCREENS:-\}" "\$\{UNIT:-\}" "\$\{RUNNER_KIND:-\}"', flow)) != 1 \
            or "--sharded" in flow or "steps.scope.outputs.sharded" in flow \
            or "if: ${{ needs.shard-plan.outputs.sharded == 'true' && needs.shard-plan.outputs.products-run == '' }}" not in flow \
            or "if: ${{ inputs.screens != 'build' && needs.shard-plan.outputs.build-job == 'true' }}" not in flow:
        fail("ios-testflight.yml の「分けて流すか」が `pick-ui-tests.py --jobs` の1か所で決まっていません")
    # **使い回す品の探し方**（2026-12-02・札 #811。2026-12-31 から終わったテストの回の品も）: 同じ sha・終わった回・品を組む job が
    # success・台の種類と Xcode の版の印が合う・品が消えていない回だけ。確かめは `Tools/test_test_products.py`。
    # ここでは、印の名前が置く側（mac-test-build）と読む側（test-products.py）で同じことと、job の名前がずれていないことを見る
    _tp_spec = _ilu_reuse.spec_from_file_location("test_products", ROOT / "Tools/test-products.py")
    tp_mod = _ilu_reuse.module_from_spec(_tp_spec)
    _tp_spec.loader.exec_module(tp_mod)
    for _name in tp_mod.BUILDER_JOBS:
        if f"    name: {_name}\n" not in flow:
            fail(f"ios-testflight.yml に「{_name}」の job がありません（Tools/test-products.py の BUILDER_JOBS が使い回す品を探せない）")
    _mark_action = (ROOT / ".github/actions/mac-test-build/action.yml").read_text(encoding="utf-8")
    if "name: built-${{ env.JP_RUNNER }}-${{ steps.xcode.outputs.version }}\n" not in _mark_action \
            or not -1 < _mark_action.find("name: test-products\n") < _mark_action.find("name: built-"):
        fail("mac-test-build が、品を置いたあとに台と Xcode の版の印（built-<台>-<版>）を置いていません（違う台の品を使い回しうる）")
    # **台を選ぶ**（2026-12-31）: 組む・試験の4つの job は runs-on と JP_RUNNER を同じ式で決める（決めた2つの台だけ）。
    # 配る `build` の job はいつも xcode-27（App Store Connect は iOS 27 SDK の品しか受け取らない）
    _runner = "${{ inputs.runner == 'macos-26' && 'macos-26' || 'xcode-27' }}"
    for job in ("build", "build-only", "test-build", "pre", "ui"):
        body = re.search(r"^  " + job + r":\n(.*?)(?=^  \w[\w-]*:\n|\Z)", flow, re.M | re.S)
        got = re.findall(r"^    runs-on: (.+)$|^      JP_RUNNER: (.+)$", body.group(1) if body else "", re.M)
        want = [("xcode-27", "")] if job == "build" else [(_runner, ""), ("", _runner)]
        if got != want:
            fail(f"ios-testflight.yml の job「{job}」の台の決め方が違います: {got}（決まり: {want}）")
    # **品が置かれるのを待つ**（2026-12-07・札 #848。PR の検証の UI の台）: 置かれたら返す・組む台が置かずに終わったらやめる・
    # 上限の分が過ぎたらやめる。偽の時計と GitHub で流す
    def wait_case(artifact_after, job_done_after, minutes=60):
        state = {"t": 0.0, "polls": 0, "jobs": 0}

        def api(path):
            if "/artifacts?name=test-products" in path:
                state["polls"] += 1
                placed = artifact_after is not None and state["t"] >= artifact_after
                return {"artifacts": [{"id": 7, "name": "test-products", "expired": False}] if placed else []}
            if "/jobs?per_page=100" in path:
                state["jobs"] += 1
                done = job_done_after is not None and state["t"] >= job_done_after
                return {"jobs": [{"name": "組む・単体テスト", "status": "completed" if done else "in_progress",
                                  "conclusion": "failure" if done else None},
                                 {"name": "UI テスト", "status": "in_progress"}]}
            return {}

        def sleep(seconds):
            state["t"] += seconds
            if state["t"] > (minutes + 5) * 60:
                raise TimeoutError("上限の分を過ぎても待ち続けた")
        import contextlib as _cl
        import io as _io
        try:
            with _cl.redirect_stdout(_io.StringIO()), _cl.redirect_stderr(_io.StringIO()):
                got = tp_mod.wait_for("o/r", "1", "test-products", "組む・単体テスト", minutes, api=api, sleep=sleep,
                                      clock=lambda: state["t"])
        except TimeoutError:
            got = None
        wait_case.last = state
        return got, state["t"]
    placed, waited = wait_case(artifact_after=600, job_done_after=None)
    # job の一覧は WAIT_JOB_EVERY 回に1回だけ（成果物の一覧は毎回）
    placed_polls, placed_jobs = wait_case.last["polls"], wait_case.last["jobs"]
    if tp_mod.WAIT_JOB_EVERY < 2 or placed_jobs != -(-(placed_polls - 1) // tp_mod.WAIT_JOB_EVERY):
        fail(f"Tools/test-products.py wait_for が、job の一覧を {tp_mod.WAIT_JOB_EVERY} 回に1回だけ見ていません: "
             f"成果物 {placed_polls} 回・job {placed_jobs} 回")
    failed, failed_waited = wait_case(artifact_after=None, job_done_after=300)
    late, late_waited = wait_case(artifact_after=None, job_done_after=None, minutes=2)
    raced, _ = wait_case(artifact_after=300, job_done_after=300)
    if placed != [7] or not 600 <= waited < 600 + tp_mod.WAIT_POLL_SECONDS or failed != [] \
            or not 300 <= failed_waited < 300 + tp_mod.WAIT_POLL_SECONDS or late != [] \
            or not 120 <= late_waited <= 120 + tp_mod.WAIT_POLL_SECONDS or raced != [7]:
        fail(f"Tools/test-products.py wait_for が、置かれたら返し・組む台が置かずに終わったら・上限が過ぎたらやめる形になっていません: "
             f"{placed} {waited} {failed} {failed_waited} {late} {late_waited} {raced}")
    # **成果物の一覧を読み損じたら読み直す**（2026-12-10・run 2299 の単体の台が、1回の TLS の切れで ui-plan を「見つかりません」とした）。
    # 読めて0件なら読み直さない。読み損じが続けば上限の回数でやめる
    def list_case(answers):
        calls, slept = [], []

        def api(path):
            calls.append(path)
            return answers[min(len(calls), len(answers)) - 1]
        import contextlib as _cl
        import io as _io
        with _cl.redirect_stdout(_io.StringIO()), _cl.redirect_stderr(_io.StringIO()):
            got = tp_mod.list_artifact("o/r", "1", "ui-plan", api=api, sleep=slept.append)
        return got, len(calls), len(slept)
    plan_art = {"artifacts": [{"id": 9, "name": "ui-plan", "expired": False}, {"id": 8, "name": "ui-plan", "expired": True}]}
    recovered = list_case([None, None, plan_art])
    empty = list_case([{"artifacts": []}])
    down = list_case([None])
    if recovered != ([9], 3, 2) or empty != ([], 1, 0) or down != ([], tp_mod.LIST_TRIES, tp_mod.LIST_TRIES - 1) \
            or tp_mod.LIST_TRIES < 3:
        fail(f"Tools/test-products.py list_artifact が、一覧を読み損じたら読み直し・0件なら読み直さない形になっていません: "
             f"{recovered} {empty} {down}")
    # 成果物の名前はどの回も build-logs（docs/TESTFLIGHT.md・2026-12-02 見直しの指摘）
    if "name: build-logs" not in flow or "part-build" in flow:
        fail("ios-testflight.yml の build の job の成果物の名前が、どの回も build-logs になっていません")
    # **設定の検査は Mac を動かす前に Linux で**（2026-12-02・札 #811）。Mac の job はどれも「UIテストの分割実行を判定」を待つ
    plan_job = re.search(r"^  shard-plan:\n(.*?)(?=^  \w[\w-]*:\n|\Z)", flow, re.M | re.S)
    plan_body = plan_job.group(1) if plan_job else ""
    if "runs-on: ubuntu-latest" not in plan_body or "run: python3 Tools/check-config.py" not in plan_body \
            or flow.count("python3 Tools/check-config.py") != 1:
        fail("ios-testflight.yml の設定の検査（Tools/check-config.py）が、Linux の「UIテストの分割実行を判定」の1か所にありません")
    for job in ("build", "test-build", "pre", "ui"):
        body = re.search(r"^  " + job + r":\n(.*?)(?=^  \w[\w-]*:\n|\Z)", flow, re.M | re.S)
        needs = re.search(r"^    needs: (.+)$", body.group(1), re.M) if body else None
        if not needs or "shard-plan" not in needs.group(1):
            fail(f"ios-testflight.yml の job「{job}」が「UIテストの分割実行を判定」（設定の検査）を待っていません")
    # **ビルドだけの回の品を使い回す**（2026-12-02・札 #811）: ビルドだけの回が包んで置き、テストの回が探して落とす
    only_job = re.search(r"^  build-only:\n(.*?)(?=^  \w[\w-]*:\n|\Z)", flow, re.M | re.S)
    only_body = only_job.group(1) if only_job else ""
    # 2026-12-07（札 #848）: 組む・包む・置くは `.github/actions/mac-test-build` に寄せた。ビルドだけの回は、size の回だけ組まない
    build_action_file = ROOT / ".github/actions/mac-test-build/action.yml"
    build_action_text = build_action_file.read_text(encoding="utf-8") if build_action_file.exists() else ""
    if "uses: ./.github/actions/mac-test-build" not in only_body \
            or "compile: ${{ inputs.size && 'false' || 'true' }}" not in only_body \
            or "python3 Tools/test-products.py pack derived" not in build_action_text or "name: test-products" not in build_action_text \
            or 'python3 Tools/test-products.py reuse "$GITHUB_REPOSITORY" "$GITHUB_SHA"' not in plan_body:
        fail("ios-testflight.yml のビルドだけの回が組んだ品を置いていないか、テストの回がそれを探していません（札 #811・#848）")
    # **更新時刻の記録と復元・機種の UDID**（札 #961）。控えを作る回は組んだ後に `save`、読む側（`mac-test-build`）は `restore`。
    # 片方が欠けると、変えていないファイルも全部組み直し（または古い記録で戻す）になる。UDID は起こす前に1回だけ決めて渡す
    warm_step = re.search(r"- name: 控えを温める.*?(?=\n      - name: )", flow, re.S)
    part_text = (ROOT / ".github/actions/mac-test-part/action.yml").read_text(encoding="utf-8")
    # 順番: 記録の復元（restore）は、プロジェクトを作った（generate）後ろ・組む段より前。`compile: "false"` の回でも害がないよう `if:` を付けない
    at_gen = build_action_text.find("bash Tools/toolchain.sh generate")
    at_restore = build_action_text.find("python3 Tools/normalize-mtimes.py restore")
    at_compile = build_action_text.find("    - name: 組む\n")
    restore_block = build_action_text[max(0, build_action_text.rfind("    - name:", 0, at_restore)):at_restore] if at_restore >= 0 else ""
    if not (-1 < at_gen < at_restore < at_compile) or "if:" in restore_block \
            or not warm_step or "python3 Tools/normalize-mtimes.py save" not in warm_step.group(0) \
            or "bash Tools/xcode-test.sh build" not in warm_step.group(0) \
            or warm_step.group(0).index("xcode-test.sh build") > warm_step.group(0).index("normalize-mtimes.py save") \
            or '|| echo "::warning::' not in warm_step.group(0).split("normalize-mtimes.py save", 1)[1].split("\n", 1)[0]:
        fail("更新時刻の記録の復元（`restore`）は mac-test-build の generate の後・組む段の前に `if:` なしで、保存（`save`）は控えを温める段の組んだ後に落ちても止めない形で要ります（札 #961）")
    udid_lines = [l.strip() for l in part_text.splitlines() if l.strip().startswith("echo ") and "GITHUB_ENV" in l]
    if 'echo "SIM_UDID=$udid" >> "$GITHUB_ENV"' not in udid_lines or 'echo "SIM_UDID_FOR=$device" >> "$GITHUB_ENV"' not in udid_lines \
            or part_text.index('echo "SIM_UDID=$udid"') > part_text.index("boot-simulator.sh start"):
        fail("mac-test-part が、シミュレーターを起こす前に SIM_UDID と SIM_UDID_FOR を `echo … >> $GITHUB_ENV` で書いていません（起こしたあとの機種探しが数分戻らない・札 #961）")
    # **組む台は1つの action**（札 #848）。テスト用ビルドを準備・重さの記録が `mac-test-build` を使い、組んだ Xcode の版を流す台へ渡す
    perf_file = ROOT / ".github/workflows/ios-perf.yml"
    perf_flow = perf_file.read_text(encoding="utf-8") if perf_file.exists() else ""
    for text, file, job in ((flow, "ios-testflight.yml", "test-build"), (perf_flow, "ios-perf.yml", "build")):
        body = re.search(r"^  " + job + r":\n(.*?)(?=^  \w[\w-]*:\n|\Z)", text, re.M | re.S)
        body = body.group(1) if body else ""
        if "      xcode: ${{ steps.build.outputs.xcode }}\n" not in body \
                or not re.search(r"^      - name: .+\n        id: build\n        uses: \./\.github/actions/mac-test-build\n", body, re.M):
            fail(f"{file} の job「{job}」が `.github/actions/mac-test-build` で組み、outputs.xcode に steps.build.outputs.xcode を渡していません（札 #848）")
    # 控えの鍵と path は、`build` の job（Archive して配る台・控えを書く）と action で同じ（ずれると当たらない）
    def cache_parts(text):
        key = re.search(r'run: echo "CACHE_KEY=(xcode-deps-[^"]+)"', text)
        paths = re.search(r"uses: actions/cache/restore@\S+\n\s+with:\n\s+path: \|\n((?:\s+.+\n)+?)\s+key:", text)
        return (key.group(1) if key else None,
                [line.strip() for line in paths.group(1).splitlines() if not line.strip().startswith("#")] if paths else None)
    if None in cache_parts(flow) or cache_parts(flow) != cache_parts(build_action_text):
        fail("ios-testflight.yml の `build` の job と `.github/actions/mac-test-build` で、控えの鍵か path がずれています（当たらなくなる）")
    # 数える側の jq の `select(...)` は**印の名前の完全一致だけ**
    selects = re.findall(r"select\((\.name[^|]*?)\)\s*\|", pr_flow)
    if selects != [f'.name == "{MARK}"']:
        fail(f"ios-pr.yml の「同じコミットが Mac でテスト済みか」の select が印の名前の完全一致だけではありません: {selects}")

    # **落ちても先へ進む段を作らない。** 組む・単体・UI・印のどれかに `continue-on-error` が付くと、
    # 落ちた回でも印まで進み「テスト済み」と数えられる
    def step_block(text, name):
        found = re.search(r"^      - name: " + re.escape(name) + r"\n(.*?)(?=^      - |\Z)", text, re.M | re.S)
        return found.group(1) if found else None
    for text, file, names in [
        (flow, "ios-testflight.yml", ["組む（本物の SwiftUI で型検査される最初の機会）", "単体テスト", "UI テスト（画面の絵）", MARK]),
        (pr_flow, "ios-pr.yml", ["組む", "単体テストの対象を決める", "UIテストの対象を決める"]),
    ]:
        for name in names:
            block = step_block(text, name)
            if block is None:
                fail(f"{file} に「{name}」の段がありません")
            elif "continue-on-error" in block:
                fail(f"{file} の「{name}」に continue-on-error があります（落ちても印まで進む）")
    # 組んだ品は REST で落とし、切れていれば取り直してからほどく（run 2129・札 #811。download-artifact が切れた包みを「成功」で置いた）
    part_text = part_action.read_text(encoding="utf-8") if (part_action := ROOT / ".github/actions/mac-test-part/action.yml").exists() else ""
    unpack_at = part_text.find("python3 Tools/test-products.py unpack")
    if not (-1 < part_text.find("python3 Tools/test-products.py fetch") < unpack_at) or "uses: actions/download-artifact" in part_text:
        fail(".github/actions/mac-test-part/action.yml が、組んだ品を REST で落として確かめてからほどいていません（札 #811）")
    # 分けて流す回のテストの段（組む・組ごとに流す）にも continue-on-error を付けない
    for action in ("mac-test-part", "mac-test-build"):
        action_file = ROOT / f".github/actions/{action}/action.yml"
        if "continue-on-error" in (action_file.read_text(encoding="utf-8") if action_file.exists() else "continue-on-error"):
            fail(f".github/actions/{action}/action.yml が無いか、continue-on-error があります（落ちても印まで進む）")
    for job in ("test-build", "pre", "ui"):
        body = re.search(r"^  " + job + r":\n(.*?)(?=^  \w[\w-]*:\n|\Z)", flow, re.M | re.S)
        if not body or "continue-on-error" in body.group(1):
            fail(f"ios-testflight.yml の job「{job}」が無いか、continue-on-error があります（落ちても印まで進む）")
    # 印が結果を見る段の `id`
    for name, step_id in [("単体テスト", "unit"), ("UI テスト（画面の絵）", "ui")]:
        block = step_block(flow, name) or ""
        if not re.search(r"^        id: " + step_id + r"\n", block, re.M):
            fail(f"ios-testflight.yml の「{name}」に id: {step_id} がありません（印が結果を見られない）")
    # テストを流す道具が、落ちたときに 1 で終わること（0 で終わると段が緑になる）
    runner = (ROOT / "Tools/xcode-test.sh").read_text(encoding="utf-8")
    # **pipefail が無いと** `xcodebuild … | tee | tail` の終了は tail のもの＝いつも 0 になり、
    # 下の `|| { exit 1 }` に来ない
    if not re.search(r"^set -[a-z]*o pipefail\b", runner, re.M):
        fail("Tools/xcode-test.sh に set -euo pipefail（pipefail）がありません（xcodebuild の失敗が tail に隠れる）")
    if not re.search(r'\| tee -a "\$LOG"\s*\|\| \{[^}]*\n\s*exit 1\n\s*\}', runner):
        fail("Tools/xcode-test.sh が xcodebuild の失敗で exit 1 しません")
    # **1本ごとの時間の上限**（2026-10-18・run 233 で起動の詰まりが 72分待ち続けた）。
    # 単体・UI の両方に渡し、全部撮る1本の指定が UI の上限（maximum）を越えないこと
    limits = dict(re.findall(r"^(UNIT_TIME_ALLOWANCE|UNIT_TIME_MAXIMUM|UI_TIME_ALLOWANCE|UI_TIME_MAXIMUM)=(\d+)$",
                             runner, re.M))
    if len(limits) != 4:
        fail(f"Tools/xcode-test.sh に1本ごとの時間の上限（UNIT_/UI_TIME_ALLOWANCE・MAXIMUM）がそろっていません: {limits}")
    else:
        limits = {k: int(v) for k, v in limits.items()}
        if not (60 <= limits["UNIT_TIME_ALLOWANCE"] <= limits["UNIT_TIME_MAXIMUM"]):
            fail(f"単体テストの時間の上限が変です（60 以上・既定 ≤ 頭打ち）: {limits}")
        if not (60 <= limits["UI_TIME_ALLOWANCE"] <= limits["UI_TIME_MAXIMUM"]):
            fail(f"UI テストの時間の上限が変です（60 以上・既定 ≤ 頭打ち）: {limits}")
        shots = (ROOT / "UITests/JourneyPhotoUITests/ScreenshotTests.swift").read_text(encoding="utf-8")
        every = re.search(r"func testCapturesEveryScreen\(\) \{(?:\s*//[^\n]*)*\s*executionTimeAllowance = (\d+)", shots)
        if not every:
            fail("ScreenshotTests.testCapturesEveryScreen が頭で executionTimeAllowance を上げていません"
                 "（実測 362〜462秒で、UI の既定の上限に当たる）")
        elif not (limits["UI_TIME_ALLOWANCE"] < int(every.group(1)) <= limits["UI_TIME_MAXIMUM"]):
            fail(f"testCapturesEveryScreen の executionTimeAllowance（{every.group(1)}）が、"
                 f"UI の既定より大きく頭打ち以下になっていません: {limits}")
        # 実際に xcodebuild へ渡るか（偽の xcodebuild で引数を書き出す）
        import subprocess as _sp
        import tempfile as _tf
        with _tf.TemporaryDirectory() as tmp:
            fake = Path(tmp, "xcodebuild")
            fake.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$FAKE_XCODEBUILD_ARGS"\n', encoding="utf-8")
            fake.chmod(0o755)
            for mode, prefix in (("unit", "UNIT"), ("ui", "UI")):
                args_file = Path(tmp, f"{mode}.args")
                run = _sp.run(["bash", str(ROOT / "Tools/xcode-test.sh"), mode, str(Path(tmp, f"{mode}.xcresult"))],
                              capture_output=True, text=True,
                              env={**os.environ, "PATH": f"{tmp}:{os.environ.get('PATH', '')}",
                                   "DEVICE": "iPhone Test", "XCODE_LOG": str(Path(tmp, "x.log")),
                                   "FAKE_XCODEBUILD_ARGS": str(args_file)})
                got = args_file.read_text(encoding="utf-8").split("\n") if args_file.exists() else []
                want = ["-test-timeouts-enabled", "YES",
                        "-default-test-execution-time-allowance", str(limits[f"{prefix}_TIME_ALLOWANCE"]),
                        "-maximum-test-execution-time-allowance", str(limits[f"{prefix}_TIME_MAXIMUM"])]
                if run.returncode != 0 or not any(got[i:i + len(want)] == want for i in range(len(got))):
                    fail(f"Tools/xcode-test.sh {mode} が xcodebuild に時間の上限を渡していません: "
                         f"{run.returncode} {got} {run.stderr[-300:]}")
    # **単体の前に、シミュレーターが起動しきるのを待って温める**（2026-11-28・札 #610）。
    # 単体の段だけで出ていた lockdown の 120秒待ち・通知の最初の1回の遅さ（理由と数は `Tools/xcode-test.sh`）を避ける。
    # 偽の xcrun・xcodebuild で流し、呼ばれた順に確かめる（単体は温めてから xcodebuild。組む段では起こさない）
    import subprocess as _sp
    import tempfile as _tf
    with _tf.TemporaryDirectory() as tmp:
        calls = Path(tmp, "calls")
        for tool in ("xcrun", "xcodebuild"):
            Path(tmp, tool).write_text(
                '#!/bin/sh\nprintf "%s\\n" "$(basename "$0") $*" >> "$FAKE_CALLS"\n'
                'case "$*" in *"list devices booted"*) echo "    iPhone Test (X) (Booted)";;\n'
                '  *"list devices available -j"*) echo \'{"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-27-2": [{"name": "iPhone Test", "udid": "U1", '
                '"isAvailable": true}]}}\';; esac\n', encoding="utf-8")
            Path(tmp, tool).chmod(0o755)
        products = Path(tmp, "Products")
        Path(products, "Debug-iphonesimulator/JourneyPhoto.app").mkdir(parents=True)
        Path(products, "a.xctestrun").write_text("", encoding="utf-8")
        env = {**os.environ, "PATH": f"{tmp}:{os.environ.get('PATH', '')}", "DEVICE": "iPhone Test",
               "XCODE_LOG": str(Path(tmp, "x.log")), "FAKE_CALLS": str(calls), "WARM_OPEN_SECONDS": "0",
               "XCTESTRUN": str(Path(products, "a.xctestrun"))}
        seen = {}
        # App Store 用の絵の回（`STORE_STATUS_BAR=1`）は単体を流さないので、UI の段でも温める（2026-11-29・run 1939・1944・1949）。
        # いつもの UI の段は単体のあとなので温めない（温め直すと1台 2.5〜7.6 分延びる）
        for key, mode, extra in (("build", "build", {"XCTESTRUN": ""}), ("unit", "unit", {}),
                                 ("ui", "ui", {"STORE_STATUS_BAR": ""}), ("store", "ui", {"STORE_STATUS_BAR": "1"})):
            calls.write_text("", encoding="utf-8")
            args = ["bash", str(ROOT / "Tools/xcode-test.sh"), mode] + ([str(Path(tmp, "u.xcresult"))] if mode != "build" else [])
            run = _sp.run(args, capture_output=True, text=True, timeout=120, env={**env, **extra})
            seen[key] = [line for line in calls.read_text(encoding="utf-8").splitlines()
                         if not line.startswith("xcrun simctl list")]
            if run.returncode != 0:
                fail(f"Tools/xcode-test.sh {key} が偽の xcrun で落ちました: {run.stderr[-300:]}")
        # 組む段の間に起こすと、初めての起動の重い仕事とぶつかって組む段が 3倍に延びた（run 1886）
        if any(line.startswith("xcrun simctl") for line in seen["build"]):
            fail(f"Tools/xcode-test.sh build がシミュレーターに触っています（組む段が延びる・run 1886）: {seen['build']}")
        # 2026-12-02（札 #811）: 単体の温めを外すと通知の最初の1回が 171.8秒に戻った（run 2135）ので、入れて立ち上げる温めは残す
        for key in ("unit", "store"):
            got = seen[key]
            firsts = [next((i for i, line in enumerate(got) if line.startswith(head)), -1)
                      # 名前は1台の UDID に決めて渡す（`pick-simulator.py --udid`・2026-12-04）
                      for head in ("xcrun simctl bootstatus U1", "xcrun simctl install U1",
                                   "xcodebuild ")]
            if -1 in firsts or firsts != sorted(firsts):
                fail(f"Tools/xcode-test.sh {key} が、起動しきるのを待ってアプリを入れてから xcodebuild を呼んでいません: {got}")
        if any(line.startswith("xcrun simctl install") for line in seen["ui"]):
            fail(f"Tools/xcode-test.sh ui が、単体のあとなのに温め直しています（段が延びる）: {seen['ui']}")
    # 配信時の自動選択と、storeShots の絵に要るテストだけの指定を検査する（2026-11-22・札 #604）。
    scope = step_block(flow, "どこまで流すかを決める") or ""
    for required in ('SCREENS="auto"', 'SCREENS="none"',
                     'python3 Tools/store-screenshots.py --only-testing > /tmp/ui-only-testing.txt',
                     'python3 Tools/pick-ui-tests.py --related /tmp/ui-changes.diff'):
        if required not in scope:
            fail(f"ios-testflight.yml のテスト範囲選択が不足しています: {required}")
    # 2026-12-07（札 #847）: PR の検証は全部の UI テストに倒さない（CLAUDE.md「Mac のテストは毎回30分以内」）。
    # 全部は手で `full_ui` を付けた回だけ。関連テストは `--pr` で時間の枠に詰め、UI の段と job に上限を置く
    pr_pick = step_block(pr_flow, "UIテストの対象を決める") or ""
    if "pick-ui-tests.py --related /tmp/pr-ui.diff --pr" not in pr_pick:
        fail("ios-pr.yml の UI テストの選び方が `--related … --pr` ではありません（判定できない変更で全部に倒れる）")
    full_calls = pr_pick.count("pick-ui-tests.py all")
    if full_calls != 1 or pr_pick.find("pick-ui-tests.py all") > pr_pick.find("else"):
        fail("ios-pr.yml が full_ui 以外の道で全部の UI テストを選んでいます")
    # 2026-12-07（札 #848）: 組む台がそのまま単体テストを流し（品を落とさない）、UI の台は組む台と同時に起こして品を待つ。
    # 組む・単体の台は `mac-test-build`（シミュレーターに触らない）→ `mac-test-part`（products: local。組み終わってから起こす）、
    # UI の台は `mac-test-part`（wait-job で組む台が品を置くのを待つ）。組む・単体テストの台は上限 40 分（目標は通しで 30 分。40 分は
    # 時間切れで赤にしないための余白・2026-12-07 判断）、UI の台はその＋15 分（手で `full_ui` を付けた回の UI の台だけ 240 分・
    # project.yml か Package.swift が変わった PR は 60 分）。どの台にも continue-on-error を付けない（落ちても緑に見える）
    def pr_job(name):
        found = re.search(r"^  " + name + r":\n(.*?)(?=^  \w[\w-]*:\n|\Z)", pr_flow, re.M | re.S)
        return found.group(1) if found else ""
    pr_build, pr_ui = pr_job("build"), pr_job("ui")
    # 組む台の上限は「流すテストを決める」が決める（ふだん 40 分・project.yml か Package.swift が変わった PR だけ 60 分）
    if "uses: ./.github/actions/mac-test-build" not in pr_build \
            or "    timeout-minutes: ${{ fromJSON(needs.plan.outputs.build-minutes || '40') }}\n" not in pr_build \
            or "build-minutes: ${{ steps.limit.outputs.minutes }}" not in pr_job("plan") \
            or "needs: [checks, tested, scope, plan]" not in pr_build:
        fail("ios-pr.yml の「組む」の job が、静的な検査を待って `mac-test-build` で組み、上限を「流すテストを決める」から受けていません（札 #848）")
    # 組む台がそのまま単体テストを流す（組んだあとに単体。シミュレーターは組み終わってから起こす）
    build_name = re.search(r"^    name: (.+)$", pr_build, re.M)
    at_build = pr_build.find("uses: ./.github/actions/mac-test-build")
    at_unit = pr_build.find("uses: ./.github/actions/mac-test-part")
    if not (-1 < at_build < at_unit) \
            or not re.search(r"uses: \./\.github/actions/mac-test-part\n\s+with:\n\s+part: unit\n\s+products: local\n", pr_build) \
            or "UNIT_ONLY_TESTING: ${{ needs.plan.outputs.unit }}" not in pr_build:
        fail("ios-pr.yml の「組む・単体テスト」の job が、組んだ台でそのまま単体テストを流していません（品を落とす分だけ延びる・札 #848）")
    # UI の台は組む台と同時に起こし（needs に build を入れない）、組む台の job の名前で品を待つ
    if not build_name or "uses: ./.github/actions/mac-test-part" not in pr_ui or "part: first" not in pr_ui \
            or f"wait-job: {build_name.group(1).strip()}\n" not in pr_ui \
            or "needs: [checks, tested, scope, plan]" not in pr_ui \
            or "timeout-minutes: ${{ inputs.full_ui && 240 || fromJSON(needs.plan.outputs.ui-minutes || '55') }}" not in pr_ui \
            or "ui-minutes: ${{ steps.limit.outputs.ui-minutes }}" not in pr_job("plan") \
            or "actions: read" not in pr_ui:
        fail("ios-pr.yml の UI の job が、組む台と同時に起きて「組む・単体テスト」の品を待ち、上限が組む台の上限＋15 分になっていません（札 #848）")
    # 🔴 **組む台は組み終わるまでシミュレーターに触らない**（組む段と重ねると延びる・run 1886。控えを戻す間に起こして組む前に
    # 起動しきるのを待った形でも、組む段が 12 分 → 25 分を超えて切れた・PR #855 の run 47778285371）。
    # 同じ台で流すときは `mac-test-part` の `products: local` が、組んだあとに起こし始めてから待つ
    if re.search(r"boot-simulator|simctl|warm-simulator", build_action_text) or "boot-simulator" in pr_build:
        fail(".github/actions/mac-test-build/action.yml か「組む・単体テスト」が、組む前にシミュレーターを起こしています（組む段が延びる・札 #848）")
    start_step = step_block(part_text.replace("\n    - name: ", "\n      - name: "), "シミュレーターを起こし始める")
    order = [part_text.find(name) for name in ("name: シミュレーターを起こし始める", "name: シミュレーターの起動を待つ", "name: 流す\n")]
    if start_step is None or "inputs.products" in start_step or -1 in order or order != sorted(order):
        fail(".github/actions/mac-test-part/action.yml が、組んだ台（products: local）でもシミュレーターを起こし始めてから待って流す形になっていません（札 #848）")
    # 上限の決め方を、本物の git の木で流して確かめる（部品の定義が変わったときだけ 60 分・ほかは 40 分）
    limit_block = step_block(pr_flow, "組む台の上限を決める") or ""
    limit_run = re.search(r"        run: \|\n((?:          .*\n|\n)+)", limit_block)
    if not limit_run:
        fail("ios-pr.yml に「組む台の上限を決める」の段がありません（札 #848）")
    else:
        import subprocess as _sp
        import tempfile as _tf
        script = "\n".join(line[10:] for line in limit_run.group(1).splitlines())

        def limit_for(changed):
            with _tf.TemporaryDirectory() as tmp:
                def git(*args):
                    return _sp.run(["git", "-C", tmp, "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
                                   check=True, capture_output=True, text=True).stdout.strip()
                git("init", "-q", "-b", "main")
                for name in ("project.yml", "Package.swift", "Sources.swift"):
                    Path(tmp, name).write_text("a\n", encoding="utf-8")
                git("add", "-A")
                git("commit", "-qm", "base")
                base = git("rev-parse", "HEAD")
                if changed:
                    Path(tmp, changed).write_text("b\n", encoding="utf-8")
                    git("commit", "-qam", "change")
                out = Path(tmp, ".out")
                _sp.run(["bash", "-c", script], cwd=tmp, capture_output=True, text=True, timeout=30,
                        env={**os.environ, "PR_BASE_SHA": base, "GITHUB_OUTPUT": str(out),
                             "GITHUB_STEP_SUMMARY": str(Path(tmp, ".sum"))})
                return " ".join(out.read_text(encoding="utf-8").split()) if out.exists() else ""
        got = {name: limit_for(name) for name in ("project.yml", "Package.swift", "Sources.swift", None)}
        # UI の台はその＋15 分（品を待つ間も上限に数える・札 #848）
        if got != {"project.yml": "minutes=60 ui-minutes=75", "Package.swift": "minutes=60 ui-minutes=75",
                   "Sources.swift": "minutes=40 ui-minutes=55", None: "minutes=40 ui-minutes=55"}:
            fail(f"ios-pr.yml の「組む台の上限を決める」が、部品の定義が変わったときだけ 60 分になっていません: {got}")
    if "          name: ui-plan\n" not in pr_job("plan") or "build/ui-plan/first.txt" not in pr_pick:
        fail("ios-pr.yml の「流すテストを決める」が、UI の一覧を割り振り（ui-plan の first.txt）に置いていません（札 #848）")
    for name in ("plan", "build", "ui"):
        if "continue-on-error" in pr_job(name):
            fail(f"ios-pr.yml の job「{name}」に continue-on-error があります（落ちても緑に見える）")
    # Mac の job の上限は、通常の回で 30 分まで（式の `|| <数>`・既定の `'<数>'`・数だけ のどれも見る）。
    # 例外は「組む・単体テスト」（ふだん 40 分・部品の定義が変わった PR は 60 分）と UI の台（その＋15 分）だけで、
    # どちらも上で式をそのまま見ている（札 #848・2026-12-07 判断）。ほかの Mac の job が 30 分を超えたら止める
    for job in re.findall(r"^  ([\w-]+):\n", pr_flow, re.M):
        body = pr_job(job)
        if "runs-on: xcode-" not in body or job in ("build", "ui"):
            continue
        for limit in re.findall(r"^    timeout-minutes: (.+)$", body, re.M):
            normal = re.findall(r"\|\| '?(\d+)'?\s*\)?\s*\}\}", limit) or re.findall(r"^(\d+)$", limit)
            if not normal or any(int(n) > 30 for n in normal):
                fail(f"ios-pr.yml の job「{job}」の上限が、通常の回で 30 分を超えています: {limit}（CLAUDE.md「Mac のテストは毎回30分以内」）")
    if re.search(r'startswith\("テスト"\)', pr_flow):
        fail("ios-pr.yml が「テスト」で始まる段を数えています（絞った回の単体だけで通った扱いになる）")
    for name in re.findall(r"^      - name: (テスト.*)$", flow, re.M):
        fail(f"ios-testflight.yml の段「{name}」が「テスト」で始まります（古い数え方に拾われる）")
    # main の回の「控えを温める」は、署名用に書き換えたプロジェクトを元に戻してから組む
    warm = step_block(flow, "控えを温める（main の回だけ・シミュレータ向けに組む）") or ""
    warm_order = [warm.find("git checkout -- project.yml"), warm.find("xcodegen generate"),
                  warm.find("Tools/xcode-test.sh build")]
    if -1 in warm_order or warm_order != sorted(warm_order):
        fail("ios-testflight.yml の「控えを温める」が、project.yml を戻して xcodegen し直してから組んでいません")

    import subprocess
    import tempfile
    # 画面の絵の書き出し: 元の拡張子のまま写し、録画・拡張子なしは置かない
    # （`export-screenshots.sh` の中の Python をそのまま取り出して、偽の添付で流す）
    exporter = (ROOT / "Tools/export-screenshots.sh").read_text(encoding="utf-8")
    copy_py = re.search(r"<<'PY'\n(.*?)\nPY\n", exporter, re.S)
    if not copy_py:
        fail("Tools/export-screenshots.sh の添付を写す Python が読めません")
    else:
        with tempfile.TemporaryDirectory() as tmp:
            src, out = Path(tmp, "src"), Path(tmp, "out")
            src.mkdir(); out.mkdir()
            manifest = []
            for exported, name in [("a.png", "10-ホーム_0_X.png"), ("b.txt", "note_0_Y.txt"),
                                   ("c.jpg", "pic"), ("d.mp4", "Screen Recording.mp4"), ("e", "UI Snapshot")]:
                (src / exported).write_bytes(b"x")
                manifest.append({"exportedFileName": exported, "suggestedHumanReadableName": name})
            (src / "manifest.json").write_text(json.dumps([{"attachments": manifest}]), encoding="utf-8")
            subprocess.run([sys.executable, "-I", "-c", copy_py.group(1), str(src), str(out)],
                           capture_output=True, text=True)
            got = sorted(f.name for f in out.iterdir())
            if got != ["10-ホーム_0_X.png", "note_0_Y.txt", "pic.jpg"]:
                fail(f"export-screenshots.sh の写し方が変わっています（元の拡張子のまま・録画は置かない）: {got}")

    picker = ROOT / "Tools/pick-ui-tests.py"
    # 全部（空）のときは UI テストのファイルを読まない（上げる回がファイルの書き方に左右されない）
    nowhere = subprocess.run([sys.executable, str(picker), ""], capture_output=True, text=True,
                             env={**os.environ, "JP_UI_TESTS_DIR": "/nonexistent-ui-tests"})
    if nowhere.returncode != 0 or nowhere.stdout.split() != ["-only-testing:JourneyPhotoUITests"]:
        fail("pick-ui-tests.py が空（全部）でも UI テストのファイルを読んでいます")
    def picked(screens):
        run = subprocess.run([sys.executable, str(picker), screens], capture_output=True, text=True)
        return run.returncode, run.stdout.split()
    code, out = picked("")
    if code != 0 or out != ["-only-testing:JourneyPhotoUITests"]:
        fail(f"pick-ui-tests.py の空（全部）が全部になりません: {code} {out}")
    code, out = picked("なし")
    if code != 0 or out != ["-only-testing:JourneyPhotoUITests/SmokeTests"]:
        fail(f"pick-ui-tests.py の「なし」が起動の見張りだけになりません: {code} {out}")
    code, out = picked("01-同意画面")
    if code != 0 or "-only-testing:JourneyPhotoUITests/ScreenshotTests/testCapturesEveryScreen" not in out \
            or "-only-testing:JourneyPhotoUITests/SmokeTests" not in out:
        fail(f"pick-ui-tests.py が絵の名前（01-同意画面）から撮るテストを選べません: {code} {out}")
    # 小さい画面（375pt）の印: いつもの一覧には混ぜず、`--small` が名指ししたテストだけを出す（2026-11-25）
    code, out = picked("testCapturesSignInLayout, 小さい画面")
    if code != 0 or "-only-testing:JourneyPhotoUITests/ScreenshotTests/testCapturesSignInLayout" not in out:
        fail(f"pick-ui-tests.py が「小さい画面」の印をテストの名前として探しています: {code} {out}")
    small = subprocess.run([sys.executable, str(picker), "--small", "testCapturesSignInLayout, 小さい画面"],
                           capture_output=True, text=True)
    if small.returncode != 0 or small.stdout.split() != ["-only-testing:JourneyPhotoUITests/ScreenshotTests/testCapturesSignInLayout"]:
        fail(f"pick-ui-tests.py --small が名指ししたテストだけを出しません: {small.returncode} {small.stdout.split()}")
    for screens in ("小さい画面", "all, small"):
        if subprocess.run([sys.executable, str(picker), "--small", screens], capture_output=True, text=True).returncode != 2:
            fail(f"pick-ui-tests.py --small が名指しの無い回（{screens}）で止まりません")
    code, _ = picked("どの絵にも無い語qqq")
    if code != 2:
        fail("pick-ui-tests.py が当たらない語で止まりません（打ち間違いで UI テスト0件のまま緑になる）")

    # 共有カードの地図JSONはレンダラ単体テスト＋起動スモークに絞る。
    # 未分類のリソースを誤って除外しない（安全側は全UI）。
    def related_for(path):
        with tempfile.TemporaryDirectory() as tmp:
            relative = "Sources/JourneyPhoto/Resources/" + path
            diff = (
                f"diff --git a/{relative} b/{relative}\n"
                f"--- a/{relative}\n+++ b/{relative}\n"
                "@@ -1 +1 @@\n-old\n+new\n"
            )
            patch = Path(tmp) / "change.diff"
            patch.write_text(diff, encoding="utf-8")
            run = subprocess.run([sys.executable, str(picker), "--related", str(patch)],
                                 capture_output=True, text=True)
            return run.returncode, run.stdout.split()
    code, selected = related_for("country-outlines.json")
    if code != 0 or selected != ["-only-testing:JourneyPhotoUITests/SmokeTests"]:
        fail(f"共有カードの地図JSON変更なのにUIテストが絞れません: {code} {selected}")
    code, selected = related_for("unknown-map-resource.json")
    if code != 0 or selected != ["-only-testing:JourneyPhotoUITests"]:
        fail(f"未分類の地図リソースが安全側の全UIになりません: {code} {selected}")

    # **分けて流す回の割り振り**（2026-10-31・#429）: 先に流す分と組 1〜N-1 は重ならず、最後の組は
    # 「全部から、それらを抜いた残り」。どのテストも、ちょうど1回だけ流れる（足さない・減らさない）
    import importlib.util as _ilu
    _spec = _ilu.spec_from_file_location("pick_ui_tests", picker)
    pick_mod = _ilu.module_from_spec(_spec)
    _spec.loader.exec_module(pick_mod)
    index, loose = pick_mod.read_index()
    runnable = {t for t in index if t not in pick_mod.ONLY_WHEN_NAMED}
    prefix = f"-only-testing:{pick_mod.TARGET}/"
    for words, diff in [("", ""), ("撮影スポット", ""),
                        ("", "+++ b/UITests/JourneyPhotoUITests/SmokeTests.swift\n@@ -1,0 +1,1 @@\n+x\n")]:
        got = pick_mod.plan(words, diff, 3, index=index, loose=loose)
        first = {a[len(prefix):] for a in got["first"]}
        first = {t for t in runnable if t in first or t.split("/")[0] in first}
        groups = [{a[len(prefix):] for a in g} for g in got["parts"][:-1]]
        last = got["parts"][-1]
        skipped = {a.split(f"{pick_mod.TARGET}/", 1)[1] for a in last[1:]}
        listed = [first, *groups]
        overlap = sum(len(g) for g in listed) != len(set().union(*listed))
        if (last[0] != f"-only-testing:{pick_mod.TARGET}" or not all(a.startswith("-skip-testing:") for a in last[1:])
                or overlap or skipped != set().union(*listed) or not set().union(*listed) <= runnable):
            fail(f"pick-ui-tests.py --plan の割り振りで、同じテストが2回流れるか、流れないテストがあります（{words!r}）")
    # **名指しした回だけ流すテストも、`first` で名指しすれば先に流す**（2026-10-31・黙って0本にしない）。
    # クラスの名前で名指しする形（`PerformanceTests`）も見る。全部の回の分けた組には、名前でも入れない
    saved = list(pick_mod.ONLY_WHEN_NAMED)
    try:
        pick_mod.ONLY_WHEN_NAMED[:] = saved + ["StoryPickerTests"]
        named = {t for t in index if t.startswith("StoryPickerTests/")}
        got = pick_mod.plan("StoryPickerTests", "", 3, index=index, loose=loose)
        first = {a[len(prefix):] for a in got["first"]}
        explicit = {a[len(prefix):] for g in got["parts"][:-1] for a in g}
        if not named or not named <= first or named & explicit:
            fail(f"pick-ui-tests.py --plan が、first で名指しした「名指しした回だけ流すテスト」を先に流しません: {sorted(first)}")
        got = pick_mod.plan("", "", 3, index=index, loose=loose)
        if named & ({a[len(prefix):] for a in got["first"]} | {a[len(prefix):] for g in got["parts"][:-1] for a in g}):
            fail("pick-ui-tests.py --plan が、名指ししていないのに「名指しした回だけ流すテスト」を流します")
    finally:
        pick_mod.ONLY_WHEN_NAMED[:] = saved
    # **差分から選ぶ先に流す分に、名指し専用のテストを入れない**（2026-10-31・見直しの指摘）。
    # 名指し専用のテストが持つ識別子を、アプリのコードに足した差分を渡す
    for named_test in pick_mod.ONLY_WHEN_NAMED:
        lits = sorted(l for l in index.get(named_test, {}).get("literals", ()) if pick_mod.IDENT.match(l))
        if not lits:
            continue
        diff = f"+++ b/Sources/JourneyPhoto/X.swift\n@@ -1,0 +1,1 @@\n+let x = \"{lits[0]}\"\n"
        if named_test not in pick_mod.tests_for_diff(diff, index, loose):
            continue  # 差分から当たらない書き方なら、この例では確かめられない
        got = pick_mod.plan("", diff, 3, index=index, loose=loose)
        if f"{prefix}{named_test}" in got["first"]:
            fail(f"pick-ui-tests.py --plan が、差分から名指し専用のテスト（{named_test}）を先に流す分に入れます")
        break
    else:
        fail("pick-ui-tests.py の見張り: 名指し専用のテストに当たる差分の例が作れません（確かめられていない）")
    # **空の組は空のファイル**（xcode-test.sh が「流さない」と読む）
    with tempfile.TemporaryDirectory() as tmp:
        saved_plan = pick_mod.plan
        try:
            pick_mod.plan = lambda *a, **k: {**saved_plan(*a, **k), "parts": [[], [f"-only-testing:{pick_mod.TARGET}"]]}
            import contextlib, io
            with contextlib.redirect_stdout(io.StringIO()):
                pick_mod.main_plan(["2", tmp, "", "/nonexistent"])
        finally:
            pick_mod.plan = saved_plan
        if Path(tmp, "part-1.txt").read_text(encoding="utf-8") != "":
            fail("pick-ui-tests.py --plan が、空の組に改行を書きます（xcode-test.sh が中身ありと読み、UI を全部流す）")
    # **どの job を流すかは `--jobs` の1か所で決め、全部かどうかは `wants_all` と同じに読む**。
    # 2026-12-02（札 #811・owner が B を承認）: 絞った回も単体と UI を2台に分ける（分けた組 1〜3 と Archive は無し）。
    # auto・小さい画面・上げる回・storeShots・ビルドだけは分けない（`build` の job が1台で流す）
    for args, want in [((False, False, ""), (True, True, True)), ((False, False, "  "), (True, True, True)),
                       ((False, False, "all, 撮影スポット"), (True, True, True)),
                       ((False, False, "撮影スポット"), (True, False, False)),
                       ((False, False, "auto"), (False, False, True)),
                       ((False, False, "testCapturesSignInLayout, 小さい画面"), (False, False, True)),
                       ((False, False, "build"), (False, False, False)),
                       ((False, True, "撮影スポット"), (False, False, True)), ((False, True, ""), (False, False, True)),
                       ((True, False, ""), (False, False, True)), ((True, True, ""), (False, False, True)),
                       ((True, False, "撮影スポット"), (False, False, True))]:
        got = pick_mod.jobs(*args)
        if (got["sharded"], got["split"], got["build-job"]) != want:
            fail(f"pick-ui-tests.py の jobs{args} が sharded・split・build-job = {want} になりません: {got}")
    # **`build` はワークフローの if と同じ完全一致で読み、空白つきの build は止める**（2026-12-02 見直しの指摘。
    # `" build"` だと build・build-only・pre のどれも動かず緑で終わり、submit=true なら上げずに緑だった）
    for screens, want_code in ((" build", 2), ("build ", 2), ("build", 0)):
        run = subprocess.run([sys.executable, str(picker), "--jobs", "false", "false", screens], capture_output=True, text=True)
        if run.returncode != want_code:
            fail(f"pick-ui-tests.py --jobs が screens「{screens}」で {want_code} で終わりません（{run.returncode}）")
    # **効かない組み合わせは止める**（2026-12-31）: unit=false は名指しの回だけ、macos-26 は分けて流す回だけ
    for extra, want_code, want_parts in [
            (("false", "false", "撮影スポット", "false", "xcode-27"), 0, '["first"]'),
            (("false", "false", "撮影スポット", "true", "macos-26"), 0, '["unit","first"]'),
            (("false", "false", "撮影スポット"), 0, '["unit","first"]'),
            (("false", "false", "", "true", "macos-26"), 0, '["unit","first"]'),
            (("false", "false", "", "false", "xcode-27"), 2, None), (("false", "false", "auto", "false", "xcode-27"), 2, None),
            (("true", "false", "撮影スポット", "false", "xcode-27"), 2, None),
            (("true", "false", "auto", "true", "macos-26"), 2, None), (("false", "true", "", "true", "macos-26"), 2, None),
            (("false", "false", "OnDeviceAIProbeTests", "false", "xcode-27"), 2, None),
            (("false", "false", "撮影スポット", "true", "macos-15"), 2, None)]:
        run = subprocess.run([sys.executable, str(picker), "--jobs", *extra], capture_output=True, text=True)
        parts = re.search(r"^pre-parts=(.+)$", run.stdout, re.M)
        if run.returncode != want_code or (parts.group(1) if parts else None) != want_parts:
            fail(f"pick-ui-tests.py --jobs {extra} が {want_code}・{want_parts} になりません: {run.returncode} {run.stdout} {run.stderr}")
    if "part: ${{ fromJSON(needs.shard-plan.outputs.pre-parts || '[\"unit\",\"first\"]') }}" not in flow:
        fail("ios-testflight.yml の `pre` の組が、`pick-ui-tests.py --jobs` の pre-parts から決まっていません")
    if "if: ${{ inputs.screens == 'build' }}" not in flow or "if: ${{ inputs.screens != 'build' }}" not in flow:
        fail("ios-testflight.yml のビルドだけの回の if が、pick-ui-tests.py と同じ完全一致（screens == 'build'）ではありません")
    # **計測の試し（単体テスト・MeasureGate）の名前は、UI テストに当たらなくても止めない**（2026-12-02 見直しの指摘。
    # 案内どおり `inputs[screens]=OnDeviceAIProbeTests` で流すと「当たる UI テストがありません」で止まっていた）
    measures = pick_mod.measure_names()
    if not {"OnDeviceAIProbeTests", "TripAIDeviceEvalTests"} <= measures:
        fail(f"pick-ui-tests.py が計測の試しの名前（measureName）を読めていません: {sorted(measures)}")
    for name in sorted(measures):
        args, missing = pick_mod.pick(name, pick_mod.read_tests())
        if missing:
            fail(f"pick-ui-tests.py が計測の試しの名前「{name}」を、当たる UI テストが無いとして止めます")
    # **App Store 用の絵の回（storeShots）が、材料を撮るテストを流しているか**（2026-11-22・札 #604）。
    # `store-screenshots.py` の STORE_TESTS だけを流すので、材料の名前がそのテストの中から消えると絵が作れない
    import importlib.util as _ilu
    _spec = _ilu.spec_from_file_location("store_screenshots", ROOT / "Tools/store-screenshots.py")
    store_mod = _ilu.module_from_spec(_spec)
    _spec.loader.exec_module(store_mod)
    ui_tests = pick_mod.read_tests()
    for test in store_mod.STORE_TESTS:
        if test not in ui_tests or pick_mod.only_when_named(test):
            fail(f"store-screenshots.py の STORE_TESTS の {test} が UI テストに無いか、名指しの回だけのテストです")
    store_text = "\n".join(ui_tests.get(t, "") for t in store_mod.STORE_TESTS)
    for prefix in [p for _, p in store_mod.SLIDES] + [p for _, p in store_mod.REVIEW]:
        if prefix not in store_text:
            fail(f"App Store 用の絵の材料「{prefix}」を、STORE_TESTS のどのテストも撮っていません（store-screenshots.py）")
    # 2026-11-23（札 #604）: 絵を撮る試験は見本の表示（`-JPStoreDemo YES`）だけで撮る。本番の向き先・実在の利用者で描く道を残さない
    for line in store_mod.check_demo():
        fail(f"App Store 用の絵の試験が見本の表示で撮っていません: {line}")
    # storeShots の回は build の job の最初の段で、試験が見本の表示で撮るかを確かめる（外すと本番の写真で撮る道が開く）
    stop = step_block(flow, "App Store 用の絵は見本の表示で撮る") or ""
    build_steps = re.findall(r"^      - name: (.+)$", flow.split("\n  build:\n", 1)[-1], re.M)
    if ("if: ${{ inputs.storeShots }}" not in stop or "store-screenshots.py --check-demo" not in stop
            or not build_steps or build_steps[0] != "App Store 用の絵は見本の表示で撮る"):
        fail("ios-testflight.yml の build の最初の段で、storeShots の試験が見本の表示で撮るかを確かめていません（札 #604）")
    # 出す絵は 6.9インチと中型（Dynamic Island 搭載 iPhone（中型ディスプレイ））の2組（2026-11-23）
    if [f[1] for f in store_mod.FRAMES] != [[(1320, 2868), (1290, 2796), (1260, 2736)], [(1206, 2622), (1179, 2556)]]:
        fail("store-screenshots.py の FRAMES が Apple の受け付ける寸法（大型 1320×2868 ほか、中型 1206×2622 ほか）ではありません")
    # 2026-11-23 owner「イメージで作るのはダメ」: 合成せず、2つの機種で撮った画面をそのまま出す。中型の機種でも撮り、
    # どちらも状態のバーを決まった形にしてから撮る
    medium = step_block(flow, "App Store 用の中型の画面を撮る") or ""
    if ("store-screenshots.py --device medium" not in medium or "STORE_STATUS_BAR=1" not in medium
            or "StoreMedium.xcresult" not in medium):
        fail("ios-testflight.yml が App Store 用の中型の画面を撮っていません（store-screenshots.py --device medium）")
    if "store-screenshots.py --device large" not in (step_block(flow, "組む（本物の SwiftUI で型検査される最初の機会）") or ""):
        fail("ios-testflight.yml の storeShots の回が、大型の枠の機種で組んでいません（--device large）")
    if "STORE_STATUS_BAR" not in (step_block(flow, "UI テスト（画面の絵）") or ""):
        fail("ios-testflight.yml の storeShots の回が、状態のバーを決まった形にしていません（STORE_STATUS_BAR）")
    if "Tools/upload-store-shots.sh" not in flow:
        fail("ios-testflight.yml が storeShots の絵を非公開の S3 に置いていません（Tools/upload-store-shots.sh）")
    if re.search(r"store-screenshots\s*$", exporter, re.M) or "upload-artifact" in (ROOT / "Tools/upload-store-shots.sh").read_text(encoding="utf-8"):
        fail("App Store 用の絵を公開の枝・成果物に置く道が残っています（#451）")
    # 時間の表に無いテストは中央の値で見積もる（新しいテストで割り振りが崩れない）
    est = pick_mod.estimate(["A/a", "A/b", "A/new"], {"A/a": 10.0, "A/b": 30.0})
    if est["A/new"] != 30.0:
        fail(f"pick-ui-tests.py が、時間の表に無いテストを中央の値で見積もっていません: {est}")
    # 変えた行から先に流すテストを選ぶ（テストの関数の中の行・アプリのコードの識別子）
    smoke_line = next(iter(index[next(t for t in index if t.startswith("SmokeTests/test"))]["lines"]))[0] + 1
    sample = next(t for t in index if t.startswith("SmokeTests/test"))
    chosen = pick_mod.tests_for_diff(f"+++ b/UITests/JourneyPhotoUITests/SmokeTests.swift\n@@ -{smoke_line},1 +{smoke_line},1 @@\n+x\n",
                                     index, loose)
    if not chosen:
        fail(f"pick-ui-tests.py が、変えたテストの行から先に流すテストを選べません（{sample} の {smoke_line} 行目）")

# ---- 重さの記録（ios-perf.yml・2026-11-04・札 #429）---------------------------
# 毎日1回 PerformanceTests を流して数を残す回。**有効にするまで走らせない**（変数 IOS_PERF_ENABLED）、
# **TestFlight に上げない・版を触らない**、**Mac を同時に1台しか使わない**、数が1つも拾えなければ落とす、を見張る
perf_yml = ROOT / ".github/workflows/ios-perf.yml"
if not perf_yml.exists():
    fail(".github/workflows/ios-perf.yml がありません（アプリの重さを定期に測る回）")
else:
    perf_text = perf_yml.read_text(encoding="utf-8")
    if not re.search(r"^  workflow_dispatch:", perf_text, re.M):
        fail("ios-perf.yml に手動実行（workflow_dispatch）がありません")
    cron = re.search(r'^\s+- cron: "(\d+) (\d+) \* \* \*"', perf_text, re.M)
    if not cron:
        fail("ios-perf.yml に1日1回の schedule（cron: \"分 時 * * *\"）がありません")
    elif cron.group(1) in ("0", "30"):
        fail("ios-perf.yml の schedule が 0 分・30 分です（GitHub の混む時間を避ける）")
    # 有効にするまで定期は走らせない: 変数が 'true' のときだけ（手動は常に可）。組む job と流す job の両方
    gate = "github.event_name == 'workflow_dispatch' || vars.IOS_PERF_ENABLED == 'true'"
    if gate not in perf_text:
        fail("ios-perf.yml の最初の job に「手動か vars.IOS_PERF_ENABLED == 'true'」の if がありません（有効にする前に定期で走る）")
    if not re.search(r"^  perf:\n(?:.*\n)*?    needs: build\n", perf_text, re.M):
        fail("ios-perf.yml の `perf` が `build` を待っていません（組む job が飛ばされたら流す job も飛ばす）")
    if "uses: ./.github/actions/mac-test-part" not in perf_text:
        fail("ios-perf.yml が mac-test-part を使っていません（流し方を写さず使い回す）")
    if not re.search(r"^concurrency:\n  group: ios-perf\n  cancel-in-progress: false", perf_text, re.M):
        fail("ios-perf.yml の concurrency が `ios-perf`・cancel-in-progress: false ではありません（Mac を重ねない）")
    if "--require" not in perf_text or "Tools/perf-collect.py" not in perf_text:
        fail("ios-perf.yml が数を拾う段（perf-collect.py --require）を持っていません")
    if "name: perf-record" not in perf_text:
        fail("ios-perf.yml が成果物 perf-record を残していません")
    for forbidden in ("testflight.sh", "next-marketing-version", "bump-build", "git push", "gh issue", "gh api"):
        if forbidden in perf_text:
            fail(f"ios-perf.yml に「{forbidden}」があります（版・TestFlight・Issue への書き込みには触らない）")
    if re.search(r"^      - name: テスト", perf_text, re.M):
        fail("ios-perf.yml の段が「テスト」で始まります（古い数え方に拾われる）")
    if "build/ui-plan/first.txt" not in perf_text:
        fail("ios-perf.yml が流す試験の一覧（first.txt）を作っていません")

# 名指しした回だけ流す3本（起動直後の記録・body の評価回数・探すの1字ごとの重さ 札 #590）は、UI テストに実在し、全部の回では流れない
import importlib.util as _perf_ilu
_pick_spec = _perf_ilu.spec_from_file_location("pick_ui_tests_perf", ROOT / "Tools/pick-ui-tests.py")
_pick = _perf_ilu.module_from_spec(_pick_spec)
_pick_spec.loader.exec_module(_pick)
_perf_src = (ROOT / "UITests/JourneyPhotoUITests/PerformanceTests.swift").read_text(encoding="utf-8")
for _named in ("testLaunchProbe", "testBodyEvaluationCounts", "testSearchTypingProbe"):
    if f"PerformanceTests/{_named}" not in _pick.ONLY_WHEN_NAMED:
        fail(f"pick-ui-tests.py の ONLY_WHEN_NAMED に PerformanceTests/{_named} がありません（全部の回で流れてしまう）")
    if f"func {_named}()" not in _perf_src:
        fail(f"PerformanceTests に {_named} がありません")
# 札 #594 の下調べ（よく使う操作を一通り・2026-11-13）も、UI テストに実在し、全部の回では流れない
if "PerformanceTests/testUsageSurveyProbe" not in _pick.ONLY_WHEN_NAMED:
    fail("pick-ui-tests.py の ONLY_WHEN_NAMED に PerformanceTests/testUsageSurveyProbe がありません（全部の回で流れてしまう）")
if "func testUsageSurveyProbe()" not in _perf_src:
    fail("PerformanceTests に testUsageSurveyProbe がありません")

# ---- 画面写真の非公開の置き場（2026-11-12 owner・#451 を守ったまま）--------------------
# 公開リポジトリなので、画面写真は公開の枝・成果物に置かない。置くのは非公開の S3 だけで、
# CI の役割は「その置き場に置く」しかできず、PR の回では入れず、置き場は数日で消える。どれかが崩れたら止める
shots_dir = ROOT / "Tools/ci-shots"
try:
    writer = json.loads((shots_dir / "writer-policy.json").read_text(encoding="utf-8"))
    stmts = writer["Statement"]
    if len(stmts) != 1 or stmts[0].get("Effect") != "Allow" or stmts[0].get("Action") != "s3:PutObject" \
            or stmts[0].get("Resource") != "arn:aws:s3:::${BUCKET}/*":
        fail("Tools/ci-shots/writer-policy.json が「置き場に置く（s3:PutObject）だけ」ではありません")
    trust = json.loads((shots_dir / "trust-policy.json").read_text(encoding="utf-8"))
    cond = trust["Statement"][0]["Condition"]
    if len(trust["Statement"]) != 1 \
            or cond.get("StringEquals", {}).get("token.actions.githubusercontent.com:aud") != "sts.amazonaws.com" \
            or cond.get("StringLike", {}).get("token.actions.githubusercontent.com:sub") \
            != "repo:rymaruta/journey.photo-ios:ref:refs/heads/*":
        fail("Tools/ci-shots/trust-policy.json が「このリポジトリの枝の回だけ」になっていません（PR の回が入れる）")
    rules = json.loads((shots_dir / "lifecycle.json").read_text(encoding="utf-8"))["Rules"]
    days = [r.get("Expiration", {}).get("Days") for r in rules if r.get("Status") == "Enabled"]
    if not days or not all(isinstance(d, int) and 1 <= d <= 7 for d in days):
        fail(f"Tools/ci-shots/lifecycle.json が画面写真を7日以内に消しません: {days}")
except (OSError, KeyError, IndexError, ValueError) as e:
    fail(f"Tools/ci-shots の設定が読めません: {e}")
def _read(rel: str) -> str:
    path = ROOT / rel
    return path.read_text(encoding="utf-8") if path.exists() else ""


uploader = _read("Tools/upload-shots.sh")
# 置き方（PR の回で止まる・OIDC・aws の出力を伏せる）は `Tools/private-s3.sh` に1か所（2026-11-14・落ちた記録と共用）
private_s3 = _read("Tools/private-s3.sh")
for needle, why in [("pull_request|pull_request_target) PRIVATE_S3_WHY=\"PR の回\"; return 2", "PR の回で止まる"),
                    ("--only-show-errors", "aws の出力（置き場と鍵）をログに出さない"),
                    ("AWS_WEB_IDENTITY_TOKEN_FILE", "長く使える鍵でなく OIDC で入る")]:
    if needle not in private_s3:
        fail(f"Tools/private-s3.sh に「{needle}」がありません（{why}）")
for name, text, needles in [
        ("Tools/upload-shots.sh", uploader,
         ["SHOTS_EXPORT_ONLY=1", '[ "$rc" -eq 2 ] && skip', "private_s3_put "]),
        # TestFlight の落ちた記録（札 #596）: 置けない回は取りに行かない・置くのは非公開の置き場だけ
        ("Tools/testflight-crashes.sh", _read("Tools/testflight-crashes.sh"),
         ['if [ "$rc" -ne 0 ]; then\n    echo "::error::落ちた記録を置く非公開の置き場が使えないので', "private_s3_put "])]:
    for needle in needles:
        if needle not in text:
            fail(f"{name} に「{needle}」がありません（非公開の置き場の使い方が崩れた）")
crash_yml = _read(".github/workflows/testflight-crashes.yml")
if crash_yml:
    # 落ちた記録は端末の識別子・利用者の言葉を含みうる。公開の成果物に出さない・手で起動する回だけ・OIDC は job にだけ
    if "upload-artifact" in crash_yml:
        fail("testflight-crashes.yml が成果物を作っています（落ちた記録は公開の成果物に出さない）")
    if re.search(r"^on:\n  workflow_dispatch:\n(?!  \S)", crash_yml, re.M) is None or "pull_request" in crash_yml:
        fail("testflight-crashes.yml は手で起動する回（workflow_dispatch）だけにする")
    if "id-token" in crash_yml.split("\njobs:\n", 1)[0]:
        fail("testflight-crashes.yml の頭の permissions に id-token があります")
    if "bash Tools/testflight-crashes.sh" not in crash_yml:
        fail("testflight-crashes.yml が Tools/testflight-crashes.sh を通していません（ログに要点だけを出す道）")
# App Store の画面写真を入れ替える段（札 #604・2026-11-23）: storeShots の回の中で、作った絵をその場から上げる。
# 既定は下見・提出の準備中の版だけ・絵を成果物に出さない・S3 から取り直さない（CI の役割は置くことしかできない）
asc_py = _read("Tools/asc-screenshots.py")
asc_tf = testflight_yml.read_text(encoding="utf-8") if testflight_yml.exists() else ""
if (ROOT / ".github/workflows/appstore-screenshots.yml").exists():
    fail("appstore-screenshots.yml は置かない（S3 から読む権限が無い。storeShots の回の ascVersion で上げる・札 #604）")
if "ascVersion" in asc_tf:
    if re.search(r"^      ascApply:\n(?:        .*\n)*?        type: boolean\n(?:        .*\n)*?        default: false$",
                 asc_tf, re.M) is None:
        fail("ios-testflight.yml の ascApply の既定が false（下見）ではありません")
    if re.search(r"^      - name: App Store Connect に画面写真を入れ替える\n"
                 r"        if: \$\{\{ success\(\) && inputs\.storeShots && inputs\.ascVersion != '' && github\.event_name != 'pull_request' \}\}",
                 asc_tf, re.M) is None:
        fail("ios-testflight.yml の App Store Connect に上げる段が、storeShots・ascVersion・PR でない回に絞られていません")
    if 'bash Tools/asc-screenshots.sh --local "$STORE_SHOTS_KEEP"' not in asc_tf:
        fail("ios-testflight.yml が作った絵（STORE_SHOTS_KEEP）を Tools/asc-screenshots.sh --local に渡していません")
    if re.search(r'^      ascLocales:\n(?:        .*\n)*?        default: "ja"$', asc_tf, re.M) is None:
        fail("ios-testflight.yml の ascLocales の既定が ja ではありません（渡した言語だけを入れ替える）")
    if "group: asc-${{ inputs.ascVersion != '' && inputs.ascVersion || github.run_id }}" not in asc_tf:
        fail("ios-testflight.yml の build に、同じ版を同時に触らない concurrency（asc-<版>）がありません")
    if "      - name: App Store Connect に上げるのは storeShots の回だけ\n" not in asc_tf:
        fail("ios-testflight.yml に、storeShots でない回で ascVersion を止める段がありません")
    # 版の状態の止め: PREPARE_FOR_SUBMISSION 以外は止める・下見の前と変える直前の2回読む
    run_body = asc_py.split("\ndef run(", 1)[-1].split("\ndef ", 1)[0] if "\ndef run(" in asc_py else ""
    if 'EDITABLE = "PREPARE_FOR_SUBMISSION"' not in asc_py or "if any(s != EDITABLE for s in states):" not in asc_py:
        fail("Tools/asc-screenshots.py に PREPARE_FOR_SUBMISSION 以外の版で止める段がありません")
    elif run_body.count("check_editable(") < 2 or run_body.find("check_editable(") > run_body.find("apply_plan("):
        fail("Tools/asc-screenshots.py の run が、変える前に版の状態を2回（下見の前と変える直前）確かめていません")
    if '"--apply", action="store_true"' not in asc_py:
        fail("Tools/asc-screenshots.py の既定が下見ではありません（--apply のときだけ変える）")
if testflight_yml.exists():
    tf = testflight_yml.read_text(encoding="utf-8")
    # 書き込みの印は job ごとに渡す。ワークフローの頭（全 job）には渡さない
    head = tf.split("\njobs:\n", 1)[0]
    if "id-token" in head:
        fail("ios-testflight.yml の頭の permissions に id-token があります（全 job に OIDC が渡る）")
    if re.search(r"^      - name: スクリーンショットを保存\n(?:\s+#.*\n)*\s+if: \$\{\{ false \}\}", tf, re.M) is None:
        fail("ios-testflight.yml の「スクリーンショットを保存」（公開の枝に押す段）が止まっていません（#451）")
    if "bash Tools/upload-shots.sh build build/ios/test/Test.xcresult" not in tf:
        fail("ios-testflight.yml に画面写真を非公開の S3 に置く段がありません")
if "Tools/upload-shots.sh" not in (ROOT / ".github/actions/mac-test-part/action.yml").read_text(encoding="utf-8"):
    fail(".github/actions/mac-test-part/action.yml が画面写真を非公開の S3 に置いていません")

# ---- 保存したパスワードの候補（webcredentials・2026-11-24・札 #661）--------------
#
# ログインの欄の上に、iPhone に保存した journey-photo.com のパスワードを出すには、
# アプリの権限（`webcredentials:<ドメイン>`）と、そのドメインの AASA の
# `webcredentials.apps`（チーム ID + バンドル ID）の**両方**が要る。片方だけだと
# 何も起きない（エラーも出ない）ので、黙って候補が消える壊れ方になる。
WEBCRED_DOMAINS = ["webcredentials:journey-photo.com", "webcredentials:www.journey-photo.com"]
# サイトのリンクからアプリを開く（applinks・2026-12-16 札 #545 の第2段）。AASA の `applinks.details[].appIDs` にも要る
APPLINK_DOMAINS = ["applinks:journey-photo.com", "applinks:www.journey-photo.com"]
# チーム ID は project.yml に無い（署名は CI の鍵とプロファイルで決まる）。docs/RELEASE.md のチーム
TEAM_ID = "5T76NZUL2L"
_associated = {}
for name in ("Debug", "Release"):
    path = ROOT / f"Sources/JourneyPhoto/JourneyPhoto.{name}.entitlements"
    try:
        _associated[name] = plistlib.loads(path.read_bytes()).get(
            "com.apple.developer.associated-domains") or []
    except Exception:  # noqa: BLE001  読めないのは §11 が言う
        continue
    for domain in WEBCRED_DOMAINS:
        if domain not in _associated[name]:
            fail(f"{name} の entitlements に {domain} がありません"
                 f"——保存したパスワードの候補が出ません（札 #661）")
    for domain in APPLINK_DOMAINS:
        if domain not in _associated[name]:
            fail(f"{name} の entitlements に {domain} がありません"
                 f"——サイトのリンクでアプリが開きません（札 #545 の第2段）")
if len(_associated) == 2 and _associated["Debug"] != _associated["Release"]:
    fail("Debug と Release の associated-domains が違います（同じ中身にする・札 #661）")

_release_bundle = re.search(r"^JP_BUNDLE_ID\s*=\s*(\S+)",
                            (ROOT / "Config/Production.xcconfig").read_text(encoding="utf-8"), re.M)
_aasa_path = WEB / "public" / ".well-known" / "apple-app-site-association"
if not _release_bundle:
    fail("Config/Production.xcconfig に JP_BUNDLE_ID がありません")
elif not _aasa_path.exists():
    # 隣が絞った写しのとき（CI など）は飛ぶ。**黙って飛ばさない**
    print("--  AASA の webcredentials との突き合わせは飛ばした（Web の public/.well-known が隣に無い）")
else:
    try:
        _aasa = json.loads(_aasa_path.read_text(encoding="utf-8"))
    except Exception as e:  # noqa: BLE001
        fail(f"apple-app-site-association を JSON として読めません: {e}")
        _aasa = {}
    _app_id = f"{TEAM_ID}.{_release_bundle.group(1)}"
    if _app_id not in ((_aasa.get("webcredentials") or {}).get("apps") or []):
        fail(f"apple-app-site-association の webcredentials.apps に {_app_id} がありません"
             f"——アプリの権限だけでは保存したパスワードの候補が出ません（札 #661）")
    _applink_ids = {app for detail in ((_aasa.get("applinks") or {}).get("details") or [])
                    for app in (detail.get("appIDs") or [])}
    if _app_id not in _applink_ids:
        fail(f"apple-app-site-association の applinks.details に {_app_id} がありません"
             f"——アプリの権限だけではサイトのリンクでアプリが開きません（札 #545 の第2段）")

# ---- Swift の部品と Dependabot の写し ---------------------------------------
# 2026-11-30 判断: Dependabot は project.yml（XcodeGen）を読めないので、`Tools/dependabot-swift/Package.swift` に
# 同じ部品を「下限の版を exact:」で写して見せる。Dependabot の PR は写しだけを上げるので、
# **project.yml の下限も同じ版にそろうまで、ここで落とす**（そろえずにマージすると、アプリは古い版のまま）。
# もう1つ、CLAUDE.md「使っている部品（ライブラリ）は新しい版にする」: project.yml で `exactVersion:` / `version:` で止めない。
SPM_MIRROR = ROOT / "Tools/dependabot-swift/Package.swift"
_SPM_LOWER_KEYS = ("from", "minVersion", "majorVersion", "minorVersion")


def _spm_url(url):
    url = url.strip().rstrip("/")
    return url[:-4] if url.endswith(".git") else url


def _spm_mirror_problems(packages, mirror_text):
    """project.yml の `packages:`（辞書）と写しの本文を比べて、食い違いの文を返す。"""
    problems = []
    want = {}
    for name, spec in (packages or {}).items():
        spec = spec or {}
        if "path" in spec:
            continue  # 手元の部品は Dependabot の外
        for key in ("exactVersion", "version"):
            if key in spec:
                problems.append(f"project.yml の部品 {name} が `{key}:` で版を止めています。"
                                f"「この版以上」（`from:` か `minVersion:`）にする（CLAUDE.md の部品の決まり）")
        lower = next((str(spec[k]) for k in _SPM_LOWER_KEYS if k in spec), None)
        if "url" not in spec or lower is None:
            if not any(k in spec for k in ("exactVersion", "version", "branch", "revision")):
                problems.append(f"project.yml の部品 {name} の URL か版の下限が読めません")
            continue
        want[_spm_url(spec["url"])] = (name, lower)
    got = {}
    for url, req, version in re.findall(
            r'\.package\(\s*url:\s*"([^"]+)"\s*,\s*([A-Za-z]+):\s*"([^"]+)"\s*\)', mirror_text):
        if req != "exact":
            problems.append(f"Dependabot の写しの {url} は `exact:` にする（`{req}:` だと小さい版の上げで PR が来ない）")
        got[_spm_url(url)] = version
    for url, (name, lower) in want.items():
        if url not in got:
            problems.append(f"project.yml の部品 {name}（{url}）が Dependabot の写しにありません")
        elif got[url] != lower:
            problems.append(f"部品 {name} の版が食い違っています: project.yml の下限 {lower}・Dependabot の写し {got[url]}。"
                            f"Dependabot の PR なら、project.yml の下限を {got[url]} に上げる")
    for url in got.keys() - want.keys():
        problems.append(f"Dependabot の写しの {url} が project.yml にありません（消した部品なら写しからも消す）")
    return problems


# 比べ方そのものを、作った例で確かめる（本物の設定に頼らず、食い違いを見逃さないことを見る）
_amp = "https://github.com/aws-amplify/amplify-swift"
for label, packages, mirror, expect_ok in [
    ("そろっていれば通る", {"A": {"url": _amp, "from": "2.64.0"}},
     f'.package(url: "{_amp}.git", exact: "2.64.0")', True),
    ("写しだけ上がったら落ちる", {"A": {"url": _amp, "from": "2.64.0"}},
     f'.package(url: "{_amp}", exact: "2.65.0")', False),
    ("写しに無い部品は落ちる", {"A": {"url": _amp, "minVersion": "1.0.0", "maxVersion": "100.0.0"}}, "", False),
    ("exactVersion は落ちる", {"A": {"url": _amp, "exactVersion": "2.64.0"}},
     f'.package(url: "{_amp}", exact: "2.64.0")', False),
    ("写しが from: なら落ちる", {"A": {"url": _amp, "from": "2.64.0"}},
     f'.package(url: "{_amp}", from: "2.64.0")', False),
]:
    if (not _spm_mirror_problems(packages, mirror)) != expect_ok:
        fail(f"Tools/check-config.py の部品の写しの比べ方: 「{label}」になりません")

if project is not None:
    if not SPM_MIRROR.exists():
        fail(f"{SPM_MIRROR.relative_to(ROOT)} がありません（Dependabot が Swift の部品を見られない）")
    else:
        for problem in _spm_mirror_problems(project.get("packages"), SPM_MIRROR.read_text(encoding="utf-8")):
            fail(problem)
    try:
        _dependabot = yaml.safe_load((ROOT / ".github/dependabot.yml").read_text(encoding="utf-8")) or {}
    except Exception as e:  # noqa: BLE001
        fail(f".github/dependabot.yml を読めません: {e}")
        _dependabot = {}
    _updates = {u.get("package-ecosystem"): u for u in _dependabot.get("updates") or []}
    _mirror_dir = "/" + str(SPM_MIRROR.parent.relative_to(ROOT))
    # `.github/` の下に置くと、Dependabot の PR を出す所が 400 で断る（2026-11-30〜12-14 の3回とも PR が出なかった）
    if _mirror_dir.startswith("/.github"):
        fail(f"Dependabot の Swift の写し（{_mirror_dir}）を .github/ の下に置かない——PR が出せない（create_pull_request が 400）")
    if (_updates.get("swift") or {}).get("directory") != _mirror_dir:
        fail(f".github/dependabot.yml の swift が {_mirror_dir} を見ていません")
    for eco in ("swift", "github-actions"):
        update = _updates.get(eco)
        if not update:
            fail(f".github/dependabot.yml に {eco} がありません")
            continue
        if (update.get("schedule") or {}).get("interval") != "weekly":
            fail(f".github/dependabot.yml の {eco} は週1回（weekly）にする（Web とそろえる・2026-11-30）")
        if ((update.get("cooldown") or {}).get("default-days") or 0) < 3:
            fail(f".github/dependabot.yml の {eco} に3日の cooldown がありません（出て間もない版を待つ）")

# ---- シェルの変数のすぐ後ろに日本語の字を置かない（2026-12-16）-------------------------
# Mac の bash は `$built）` の「）」の前半のバイトまで変数の名前として読み、`set -u` で落ちた
# （PR の検証の UI テストの台・`.github/actions/mac-test-part`）。変数は `${built}` と括る
_SHELL_VAR_THEN_WIDE = re.compile(r"\$[A-Za-z_][A-Za-z0-9_]*(?=[^\x00-\x7f])")
for _shell_file in sorted(list((ROOT / ".github").rglob("*.yml")) + list((ROOT / "Tools").glob("*.sh"))):
    for _no, _line in enumerate(_shell_file.read_text(encoding="utf-8").splitlines(), 1):
        if _line.lstrip().startswith("#"):
            continue
        _hit = _SHELL_VAR_THEN_WIDE.search(_line)
        if _hit:
            fail(f"{_shell_file.relative_to(ROOT)}:{_no} の {_hit.group(0)} のすぐ後ろに日本語の字があります。"
                 f"Mac の bash は変数の名前の続きと読むので、{{}} で括ってください")

# ---- UI テストの壊れやすい書き方が増えない（2026-12-17・札 #961）-------------------------
# `Thread.sleep`・`withNormalizedOffset`・30秒以上の `timeout:` などの数が、`Tools/ui-test-ratchet.json` の基準値と食い違ったら NG
# （増えても減っても。減らした PR が基準値も下げる）。条件を待つ道具と閉じる道具は `UITests/JourneyPhotoUITests/JPUITestCase.swift`
import ui_test_ratchet  # noqa: E402  Tools/ui_test_ratchet.py（数え方と比べ方。試験は Tools/test_ui_test_ratchet.py）

for _message in ui_test_ratchet.check():
    fail(_message)

# ---- 単体テストが実装のソースの文字を照らす試験が増えない（2026-12-17・札 #961・#816）------------
# `AppSources.text/code` で `Sources/` の実装を読む回数が、`Tools/source-reading-baseline.json` の基準値と食い違ったら NG
# （増えても減っても。減らした PR が `python3 Tools/source_reading_ratchet.py --write` で基準を下げる）。
# 文字でしか守れない不具合・審査・安全の配線は、基準値の keep に理由つきで置く。数え方と試験は Tools/source_reading_ratchet.py
import source_reading_ratchet  # noqa: E402

for _message in source_reading_ratchet.check():
    fail(_message)

# ---- 配信の `build` の job が Xcode を `Tools/select-xcode.sh` で選ぶ（2026-12-17・札 #858・PR #978）-------------
# 「いちばん新しい版」を自分で選ぶと、main が書く控えの Xcode と、PR の検証が読む控えの Xcode がずれて、控えが更新されなくなる
# （Xcode 27.3 の RC が台に入った日、組むのに 24 分かかって cancelled になった）。版は Tools/toolchain.env の JP_XCODE
_testflight_text = (ROOT / ".github/workflows/ios-testflight.yml").read_text(encoding="utf-8")
_select_step = re.search(r"- name: Xcodeを選択（iOS 27 SDK）.*?(?=\n      - name: )", _testflight_text, re.S)
if not _select_step:
    fail("ios-testflight.yml に「Xcodeを選択（iOS 27 SDK）」の段がありません")
else:
    if "bash Tools/select-xcode.sh" not in _select_step.group(0):
        fail("ios-testflight.yml の「Xcodeを選択」の段が Tools/select-xcode.sh を呼んでいません"
             "（版は Tools/toolchain.env の JP_XCODE で決める。控えの版が PR の検証とずれます）")
    if re.search(r"^\s*[^#\s].*ls -d /Applications/Xcode_", _select_step.group(0), re.M):
        fail("ios-testflight.yml の「Xcodeを選択」の段が、Xcode の一覧を直に読んでいます（`ls -d /Applications/Xcode_`）。"
             "Tools/select-xcode.sh を使ってください")
    if "toolchain.sh check-swift" in _select_step.group(0):
        fail("ios-testflight.yml の「Xcodeを選択」の段が Swift の版の確認を2回呼んでいます（select-xcode.sh が済ませています）")

# ---- 「投稿として残す」と消える前の知らせの配線（2026-12-21・最高の案 43b）-------------------------
# 値で確かめられない画面と起動の配線だけをここで見る（単体テストにソースを読む試験を増やさない決まり・札 #961）。
# 判断そのもの（出す条件・知らせの時刻・取り消し・未読に数えない）は単体テスト（`StoryKeepPostTests` ほか）が値で見る
def _src(path):
    return (ROOT / "Sources/JourneyPhoto" / path).read_text(encoding="utf-8")

_keep_wiring = [
    ("Core/Push/PushCenter.swift", "StoryKeepReminderScheduler.shared.update(stories: [], viewerId: nil, allowed: false)",
     "ログアウトで、ストーリーが消える前の知らせを消していない（前の人の撮影地で鳴る）"),
    ("Features/Stories/StoriesRow.swift", "StoryKeepReminderScheduler.shared.update(stories:",
     "ストーリーの一覧を読んだときに、消える前の知らせを入れ替えていない"),
    ("App/AppDelegate.swift", "NotificationTap.countsAsActivity(kind: kind)",
     "前面で届いた知らせを未読に数えるかを NotificationTap.countsAsActivity で決めていない（端末の中の知らせがベルの数に入る）"),
    ("App/AppDelegate.swift", "case .storyKeepReminder:",
     "ストーリーが消える前の知らせを押した先（ホーム）が無い"),
    ("Features/Stories/StoryViewerView.swift", "EditPhotoView(photo: photo, posting: keptPhotoPosting)",
     "写真の画面を「投稿として残す」の形（公開を入れた状態）で開いていない"),
]
for _path, _needle, _why in _keep_wiring:
    if _needle not in _src(_path):
        fail(f"{_path}: {_why}（`{_needle}` が見つかりません）")

_viewer = _src("Features/Stories/StoryViewerView.swift")
# 止める条件（`frozen` の sheetOpen）に写真の画面が入っているか。**行の折り方・空白には依らない**
_frozen = re.search(r"sheetOpen:(.*?)replyFocused:", _viewer, re.S)
if not _frozen or not re.search(r"\|\|\s*openedKeptPhoto\s*!=\s*nil", _frozen.group(1)):
    fail("StoryViewerView.swift: 写真の画面を開いている間にストーリーを止めていない（編集の間に次の1本へ進む）"
         "（止める条件 sheetOpen に `openedKeptPhoto != nil` が見つかりません）")
_open_fn = re.search(r"private func openKeptPhoto\(_ photoId: String\) async \{.*?\n    \}\n", _viewer, re.S)
if not _open_fn or not re.search(r"guard\s+!isSending\s+else\s*\{\s*return\s*\}", _open_fn.group(0)):
    fail("StoryViewerView.swift の openKeptPhoto が、「投稿として残す」を待っている間も写真の画面を開こうとしています"
         "（投稿の形の印が下りて、「公開する」が入ったまま「保存」の画面になる）")
_keep_fn = re.search(r"private func keepAsPost\(_ story: Story\) async \{.*?\n    \}\n", _viewer, re.S)
if not _keep_fn:
    fail("StoryViewerView.swift に keepAsPost が見つかりません")
else:
    _body = _keep_fn.group(0)
    if "forget(storyId: story.id)" not in _body:
        fail("StoryViewerView.swift の keepAsPost が、残した1本の消える前の知らせを取り消していません")
    if "!otherScreenOpen" not in _body:
        fail("StoryViewerView.swift の keepAsPost が、ほかの画面が出ているときに写真の画面を出そうとしています（止まったままになる）")
    _flag, _open = _body.find("keptPhotoPosting = true"), _body.find("openedKeptPhoto = photo")
    if _flag < 0 or _open < 0 or _flag > _open:
        fail("StoryViewerView.swift の keepAsPost で、投稿の形の印（keptPhotoPosting）を立てる前に写真の画面を開いています")
_delete_fn = re.search(r"private func deleteStory\(.*?\n    \}\n", _viewer, re.S)
if not _delete_fn or "forget(storyId: story.id)" not in _delete_fn.group(0):
    fail("StoryViewerView.swift の deleteStory が、消した1本の消える前の知らせを取り消していません")
# ---- 作る画面の目安の線を、書き出す絵に焼かない（2026-12-21）---------------------------------
# 三分割の線（`ThirdsGrid`）は、ストーリーを作る画面が文字を打つ間と札を動かす間だけ描く見た目。書き出す画像
# （`TextOverlayRenderer.burn`）・動画の重ね（`overlayImage`）・下書き・送る物は、データ（札・線・合わせ方・フィルター）
# から描き直すので線は入らない。**画面を写して絵にする道**（ImageRenderer・drawHierarchy・layer.render・snapshotView）を
# ストーリーの書き出しの経路に作ると、出ている線ごと焼き込まれる。書き出しの経路が線の部品を参照しても同じ
_GRID_EXPORT_PATHS = [
    *sorted((ROOT / "Sources/JourneyPhoto/Features/Stories").glob("*.swift")),
    ROOT / "Sources/JourneyPhoto/Services/TextOverlayRenderer.swift",
    ROOT / "Sources/JourneyPhoto/Services/StoryVideoPipeline.swift",
    ROOT / "Sources/JourneyPhoto/Services/SongStickerPainter.swift",
    *sorted((ROOT / "Sources/JourneyPhoto/Core/Storage").glob("Story*.swift")),
]
_SNAPSHOT = re.compile(r"\bImageRenderer\s*\(|\bdrawHierarchy\s*\(|\.layer\.render\s*\(|\bsnapshotView\s*\(")
_GRID_RENDER_FILES = {"TextOverlayRenderer.swift", "StoryVideoPipeline.swift", "SongStickerPainter.swift"}
for _path in _GRID_EXPORT_PATHS:
    if not _path.exists():
        fail(f"{_path.relative_to(ROOT)} がありません（目安の線を焼かない見張りの対象）")
        continue
    _code = "\n".join(line for line in _path.read_text(encoding="utf-8").splitlines()
                      if not line.lstrip().startswith("//"))
    if _SNAPSHOT.search(_code):
        fail(f"{_path.relative_to(ROOT)} が画面を写して絵にしています。作る画面の目安の線（三分割）が書き出しに焼き込まれます。"
             "書き出しはデータから描き直す（TextOverlayRenderer.burn）")
    if (_path.name in _GRID_RENDER_FILES or _path.parent.name == "Storage") and "ThirdsGrid" in _code:
        fail(f"{_path.relative_to(ROOT)} が三分割の線（ThirdsGrid）を参照しています。線は作る画面だけの目安で、書き出しや下書きに入れない")

# 線を描く2か所の配線（2026-12-21 のレビュー）。画面だけの部品は Linux の単体テストで描けず、単体テストで実装の文字を
# 読む試験は増やせない（source_reading_ratchet）ので、ここで見る。消すと線が黙って出なくなる。
# 書き方（引数の改行・行末の注記・条件を変数に置く）では落ちないよう、「部品を描いている」「決めた条件の関数を、
# 動かしている状態（札と投票）を渡して呼んでいる」の2つだけを見る
_GRID_WIRING = {
    # ストーリーを作る画面: 札・投票を動かす間だけ、決めた条件で出す
    "Sources/JourneyPhoto/Features/Stories/TextOverlayEditor.swift": ["dragId", "dragSpoiled", "voteDragging", "voteDragSpoiled"],
    # 写真の切り抜きの枠: 引いている間（条件は枠の中の `start != nil`）
    "Sources/JourneyPhoto/Features/Upload/PhotoCropOverlay.swift": None,
}
_GRID_CALL = re.compile(r"StoryTextEditing\.showsThirdsGrid\s*\(([^)]*)\)", re.S)
for _rel, _args in _GRID_WIRING.items():
    _path = ROOT / _rel
    if not _path.exists():
        fail(f"{_rel} がありません（三分割の線の配線の見張りの対象。ファイルを移したらここも直す）")
        continue
    # 注記を除く（行ごとの注記と、行末の注記）
    _code = "\n".join(re.sub(r"\s//.*$", "", line) for line in _path.read_text(encoding="utf-8").splitlines()
                      if not line.lstrip().startswith("//"))
    if not re.search(r"\bThirdsGridLines\s*\(\s*\)", _code):
        fail(f"{_rel} が三分割の線（ThirdsGridLines()）を描いていません。"
             "消したのでなく書き方を変えただけなら、Tools/check-config.py のこの見張りも直す")
    if _args:
        _calls = [m.group(1) for m in _GRID_CALL.finditer(_code)]
        if not any(all(re.search(rf"\b{name}\b", call) for name in _args) for call in _calls):
            fail(f"{_rel} が三分割の線を出す条件（StoryTextEditing.showsThirdsGrid に {'、'.join(_args)} を渡す）を呼んでいません。"
                 "消したのでなく書き方を変えただけなら、Tools/check-config.py のこの見張りも直す")

# ---- 人ごとの控えは、退会で消す（2026-12-22）-------------------------------------------
# 端末に人ごとの鍵で残す控えを足したら、`AccountLocalData.remove` で消す（審査 5.1.1(v)・退会は端末に残した本人の物も含む）。
# 前は足した人が思い出すだけで、5種類が消えずに残っていた。
# 見るのは「鍵を作る所」: 名前に key / prefix の付く関数・変数の中で、利用者の ID を埋めた文字列と、人ごとのファイルの名前。
# その型（`struct`・`class`・`enum`）の名前が AccountLocalData.swift に無ければ落ちる
_ACCOUNT_KEY_EXEMPT = {
    # 鍵の形だけを貸す部品（使う側の `UploadLocationPreference`・`StoryArchivePreference` が消す）
    "PerUserFlag",
    # 同じく（`PrefectureViewLog`・`RecentSpotsStore`・`SpotListSortStore` が消す）
    "SearchPlaceMemory",
    # 同じく（子の型 `FavoritesStore`、`SavedPhotosStore` が消す。子の型は下の `_SHARED_KEY_BASE` で数える）
    "OwnedPhotoIDs",
    # UI テストの見本の通信（Debug だけ・控えではない）
    "PreviewBackend",
}
_USER_IN_STRING = re.compile(r'"[^"\n]*\\\((?:userId|ownerId|owner|uid|user|viewerId|suffix)\b[^"\n]*"')
# 人ごとのファイル（名前は利用者の ID の16進・`OfflineTripStore.hex`。送れなかったメッセージ `DMOutboxStore` など・2026-12-22）
_USER_FILE = re.compile(r"\bappendingPathComponent\((?:\w+\.)?hex\((?:userId|ownerId|owner|uid)\b")
_KEY_DECL = re.compile(r"\b(?:func|var|let)\s+\w*(?:key|prefix)\w*", re.I)
_TOP_TYPE = re.compile(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:public |final |private |fileprivate |nonisolated |indirect )*"
                       r"(?:class|struct|enum|actor|extension)\s+(\w+)")


# 鍵の形を継ぐ基。子の型は、自分のファイルに鍵を書かなくても人ごとの控えを持つ
_SHARED_KEY_BASE = re.compile(r"^(?:final )?class (\w+): OwnedPhotoIDs\b", re.M)


def _account_key_types(text):
    """人ごとの鍵を作る型の名前（最初の行つき）"""
    found = {m.group(1): text.count("\n", 0, m.start()) + 1 for m in _SHARED_KEY_BASE.finditer(text)}
    owner, depth, inside = None, 0, False
    # 端末の置き場（`UserDefaults`・人ごとのファイル）に触らないファイル
    if "efaults" not in text and not _USER_FILE.search(text):
        return found
    for number, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("//"):
            continue
        top = _TOP_TYPE.match(line)
        if top:
            owner = top.group(1)
        # 宣言の行と、その波かっこの中だけを見る（読み上げの目印や通信の道は鍵ではない）
        declares = _KEY_DECL.search(line)
        if declares:
            inside, depth = True, 0
        if owner and (((inside or "forKey:" in line) and _USER_IN_STRING.search(line)) or _USER_FILE.search(line)):
            found.setdefault(owner, number)
        if inside:
            depth += line.count("{") - line.count("}")
            inside = depth > 0
    return found


_sample = _account_key_types('''// UserDefaults
struct Memo {
    private func key(_ userId: String) -> String { "memo.\\(userId)" }
}
struct Row { var id: String { "row.\\(userId)" } }''')
if list(_sample) != ["Memo"]:
    fail(f"人ごとの控えの見張りが、自分の例を読み違えています: {_sample}")
_sample = _account_key_types('''struct Box {
    private func fileURL(for userId: String) -> URL { root.appendingPathComponent(OfflineTripStore.hex(userId) + ".json") }
    private func planURL(_ planId: String) -> URL { root.appendingPathComponent(Self.hex(planId)) }
}''')
if list(_sample) != ["Box"]:
    fail(f"人ごとのファイルの見張りが、自分の例を読み違えています: {_sample}")

if list(_account_key_types("final class Later: OwnedPhotoIDs {")) != ["Later"]:
    fail("鍵の形を継いだ型を、人ごとの控えに数えていません")

_account_local = _src("Core/Storage/AccountLocalData.swift")
_account_seen = set()
for _path in sorted((ROOT / "Sources/JourneyPhoto").rglob("*.swift")):
    for _type, _line in _account_key_types(_path.read_text(encoding="utf-8")).items():
        _account_seen.add(_type)
        if _type not in _ACCOUNT_KEY_EXEMPT and not re.search(rf"\b{_type}\b", _account_local):
            fail(f"{_path.relative_to(ROOT)}:{_line} の {_type} は人ごとの鍵で端末に控えを残しますが、"
                 "AccountLocalData.swift（退会で消す一覧）にありません。消す口を足して呼んでください")
if len(_account_seen) < 25:
    fail(f"人ごとの控えの見張りが {len(_account_seen)} 個の型しか見つけていません（鍵の書き方が変わったら、見張りも直す）")

# ---- 長く使い続ける人のためのつなぎ（2026-12-22）---------------------------------------
# 判断は単体テスト（`LongUse*Tests`・`AccountListSyncTests`）が値で見る。ここは「起動と画面がそれを呼んでいるか」だけ。
# 呼び出しを消しても単体テストは緑のままなので、行ごと消えたら落とす
def _code_of(path):
    return "\n".join(line for line in _src(path).splitlines() if not line.lstrip().startswith("//"))


def _between(code, start, end, where):
    """`start` から次の `end` まで。見つからなければ落とす（空を返す）"""
    head = code.find(start)
    tail = code.find(end, head + len(start)) if head >= 0 else -1
    if tail < 0:
        fail(f"{where}: `{start}` から `{end}` までが見つかりません（形を変えたら、Tools/check-config.py のつなぎの見張りも直す）")
        return ""
    return code[head:tail]


_app_code = _code_of("App/JourneyPhotoApp.swift")
_home_code = _code_of("Features/Gallery/GalleryView.swift")
_on_active = _between(_app_code, ".onChange(of: scenePhase)", ".task(id: auth.state)", "JourneyPhotoApp.swift")
_uploads = _between(_app_code, "StoryUploadCenter.shared.configure(", "offlineTrips.use(userId:", "JourneyPhotoApp.swift")
_launch = _app_code[_app_code.find("AccountListSync.marks(of: accountStores)\n"):]
_home_phase = _between(_home_code, ".onChange(of: scenePhase)", ".task {", "GalleryView.swift")
_home_land = _between(_home_code, "private func landOnScreen(", "private func reloadMyPhotos(", "GalleryView.swift")
_home_refresh = _between(_home_code, "private func refreshAll()", "beginFollowingFetch()", "GalleryView.swift")
_long_use_wiring = [
    (_on_active, r"accountSync\.returned\(owner:.*syncAccountLists\(", "JourneyPhotoApp.swift: 裏から戻ったときに、ブロックなどの控えを取り直していない"),
    (_launch, r"await syncAccountLists\(owner: owner, marks: marks", "JourneyPhotoApp.swift: 起動のときに、ブロックなどの控えを合わせていない"),
    # ログインの前に押したいいね・保存（`SignInReactions`・判断は `SignInReactionsTests`）
    (_launch, r"beforeWishes: \{[^}]*\bfinishSignInReactions\(for: owner\)[^}]*LaunchDeferral",
     "JourneyPhotoApp.swift: 一覧を合わせ終えたあと、ログインの前に押したいいね・保存を済ませていない"),
    (_app_code, r"if auth\.state == \.signedOut \{ SignInReactions\.shared\.signedOut\(\) \}",
     "JourneyPhotoApp.swift: ログアウトで、前の人のいいね・保存の続きを捨てていない"),
    (_app_code, r"\bTempFileSweep\.run\(\)", "JourneyPhotoApp.swift: 起動の後に、残った一時ファイルを片づけていない"),
    (_uploads, r"FeedbackOutboxRunner\.flush\(", "JourneyPhotoApp.swift: 開き直した直後に、意見箱の下書きを送っていない"),
    (_home_phase, r"away\.left\(\).*away\.returned\(.*refreshAfterLongAway\(\)", "GalleryView.swift: 長く離れて戻ったときに、ホームの写真を読み直していない"),
    (_home_land, r"away\.refreshesOnLanding\(.*refreshAfterLongAway\(\)", "GalleryView.swift: 別のタブや詳細からホームに着いたときに、長く離れた回の読み直しをしていない"),
    (_home_refresh, r"model\.load\(force: true\).*if away\.refreshed\(\) \{ discoverRestarts &\+= 1 \}",
     "GalleryView.swift: フィードを並べ直す合図を、写真を読んだ直後（フォロー一覧の通信より前）に出していない"),
    (_home_code, r"restarts: discoverRestarts\b", "GalleryView.swift: 並べ直す合図をフィードに渡していない"),
    (_between(_home_code, ".onDisappear {", "model.leaveScreen()", "GalleryView.swift"), r"staleRefresh\?\.cancel\(\)",
     "GalleryView.swift: 画面を離れても読み直しを止めていない（開いたばかりの詳細が閉じる）"),
]
for _code, _pattern, _why in _long_use_wiring:
    if not re.search(_pattern, _code, re.S):
        fail(_why)
if re.search(r"signedOutByExpiry\s*\{\s*return\s*\}", _uploads[:_uploads.find("FeedbackOutboxRunner.flush(")]):
    fail("JourneyPhotoApp.swift: 期限切れのまま開き直した回に、意見箱の下書きを送る前に終わっている")

# ---- メッセージ（2026-12-22）--------------------------------------------------------------
# 判断と控えは単体テスト（`DMRetentionTests`・`DMOutboxStoreTests`）が値で見る。ここは「会話の画面がそれを呼んでいるか」だけ
for _file, _room in (("DMConversationView", "direct"), ("GroupConversationView", "group")):
    if not re.search(rf"if DMRetention\.showsNotice\([\w.]+, room: \.{_room}\) \{{ DMRetentionLine\(\) \}}",
                     _code_of(f"Features/Messages/{_file}.swift")):
        fail(f"{_file}.swift: 長い会話の「古いメッセージは表示されなくなります」（DMRetention）を出していない")

# ---- 結果 -----------------------------------------------------------------
if errors:
    for message in errors:
        print(f"NG  {message}")
    sys.exit(1)
print("設定ファイルの検査: 問題なし")
