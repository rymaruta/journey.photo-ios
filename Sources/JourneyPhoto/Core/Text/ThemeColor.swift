import Foundation

/// プロフィールの色。Web の `lib/utils/color.ts` / `app/user/profile/page.tsx` と対。
///
/// **保存の形は `#rrggbb` に限る。** Web の `themeRingGradient` は
/// `/^#[0-9a-fA-F]{6}$/` に合わない値を無視するので、別の形で保存すると
/// **アプリでだけ色が付く**（見え方が割れる）。
enum ThemeColor {

    /// 色が入っていないときに、端末の色選びを開いた最初の色（空色。Web の `THEME_PICKER_START` と同じ）。
    ///
    /// **2026-11-29 判断（owner「虹色のとこだけ残してデフォルト色消そう」）: 見本の8色の丸は欄から外した。**
    /// 選べるのは虹の丸（端末の色選び）と「なし」だけ。前に見本から選んだ色（例 #38bdf8）も
    /// ふつうの `#rrggbb` なので、消さずにそのまま使え、虹の丸がその色で塗られる
    static let pickerStart = "#38bdf8"

    /// 保存してよい形か。
    static func isValid(_ value: String) -> Bool {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard v.count == 7, v.hasPrefix("#") else { return false }
        return v.dropFirst().allSatisfy { $0.isHexDigit }
    }

    /// `#rrggbb` を 0〜1 の三色に。読めなければ nil。
    static func rgb(_ value: String) -> (red: Double, green: Double, blue: Double)? {
        guard isValid(value) else { return nil }
        let hex = value.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst()
        guard let number = UInt32(hex, radix: 16) else { return nil }
        return (Double((number >> 16) & 0xff) / 255,
                Double((number >> 8) & 0xff) / 255,
                Double(number & 0xff) / 255)
    }

    // MARK: パレットから自由に選んだ色（Web の `input type="color"`・`isCustomTheme` と対）

    /// 0〜1 の赤緑青を、保存の形 `#rrggbb`（**小文字**）に。
    ///
    /// 端末の色選びは Display P3 の色を拡張 sRGB で返すので、0 未満・1 超えの値が来る。
    /// **sRGB に収めて（0〜1 に詰めて）から 255 段に丸める**——丸めと詰めは
    /// ストーリーの文字の「好きな色」と同じ `TextOverlay.hex`（写しを作らない）。
    /// 大文字で保存しても サーバーは小文字にするが、アプリの手元の比べ
    /// （同じ色か・`nextValue`）が割れないよう、ここで小文字にそろえる
    static func hex(red: Double, green: Double, blue: Double) -> String {
        hex(TextOverlay.hex(red: red, green: green, blue: blue))
    }

    /// 0xRRGGBB を `#rrggbb`（小文字）に
    static func hex(_ rgb: UInt32) -> String {
        let value = rgb & 0xFFFFFF
        let digits = String(value, radix: 16)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    /// 色が入っているか（**Web で選んだ色・前の見本の色も含む**）。
    /// 入っていれば虹の丸をその色で塗り、選んでいる印（真鍮の輪）を付ける。空・読めない値は「なし」
    static func isChosen(_ value: String) -> Bool {
        isValid(value)
    }

    /// 色選びが返した色を書くか。**同じ色なら nil（書かない）**——大文字・小文字の違いだけも同じ色。
    /// 書くなら小文字の `#rrggbb`。読めない値も nil。
    /// 書いてしまうと、開いて閉じただけ（今の色がそのまま返る）で「編集した」扱いになる
    static func nextValue(picked: String, current: String) -> String? {
        let p = picked.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard isValid(p) else { return nil }
        let c = current.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return p == c ? nil : p
    }

    /// 「輪には出ません」の一言が**新しく出た**か（読み上げで知らせる時）。出たままの色替えでは繰り返さない。
    /// **本人が色選びで選んでいるときだけ**（`picking`）——画面を開いたときの読み込みで
    /// 保存してあった色が入っても知らせない（色を選べるのは色選びだけ）
    static func shouldAnnounceRingHidden(old: String, new: String, picking: Bool) -> Bool {
        picking && !isHiddenFromRing(old) && isHiddenFromRing(new)
    }

    /// 顔の周りの色の輪（`ProfileColorRing`）に出ない色か。黒い地で見えにくい色と、真鍮に近い色（2026-11-29 判断）。
    /// 「なし」・読めない値は false（輪は出ないが、一言は要らない）。編集画面の一言と輪の両方がこれを使う
    static func isHiddenFromRing(_ value: String) -> Bool {
        isValid(value) && (isHardToSeeOnBlack(value) || isNearBrass(value))
    }

    /// 輪に出ない色を選んだときに、色の欄の下に出す一言（Web の `RING_HIDDEN_NOTICE` と同じ文）。
    /// 2026-10-16 から暗い色に出していた「黒い地の上では見えにくい色です」を、真鍮に近い色にも広げた（2026-11-29）
    static var ringHiddenNotice: String { ringHiddenNotice(language: Locale.preferredAppLanguage) }

    static func ringHiddenNotice(language: String) -> String {
        L("この色は顔の周りの輪には出ません。このままでも保存できます",
          "This color won't show as a ring around your photo. You can still save it.", language: language)
    }

    /// 黒い地の上で見分けにくい色か（WCAG の部品の線 3:1 を下回る）。
    ///
    /// **2026-10-16 判断: 選べるまま・色は変えずに保存し、選んだときに知らせるだけ。**
    /// Web はどんな色でもそのまま保存し、何も知らせない。プロフィールの色は本人の好みで、
    /// 黙って明るく寄せると Web と色が割れ、選んだ色が保存されないように見える。
    /// かといって黙って通すと、黒い地の上で輪が消えたことに気づけない。
    /// だから値には触らず、欄の下に一言出す（`ringHiddenNotice`・線は板の「部品 3:1」・`TextOverlay.minContrastOnBlack`）。
    /// 顔の色の輪（`ProfileColorRing`・2026-11-29）は、この色のとき出さない（暗い線が「見た」のストーリーの輪のすき間に見える）
    static func isHardToSeeOnBlack(_ value: String) -> Bool {
        guard let rgb = rgb(value) else { return false }
        let packed = TextOverlay.hex(red: rgb.red, green: rgb.green, blue: rgb.blue)
        return BrandPalette.contrast(packed, 0x000000) < TextOverlay.minContrastOnBlack
    }

    /// 真鍮（`BrandPalette.accent`・未見のストーリーの輪の色）に近い色か（見た目の差 ΔE が `nearBrassDistance` 未満）。
    ///
    /// **2026-11-29 判断: 顔の色の輪（`ProfileColorRing`）は、この色のとき出さない。** 真鍮に近い色（#c9a66b）を
    /// 72pt の顔で撮ったら（Mac run 1946）、すき間の有無だけでは未見のストーリーの輪と見分けがつかなかった
    static func isNearBrass(_ value: String) -> Bool {
        guard let rgb = rgb(value) else { return false }
        let packed = TextOverlay.hex(red: rgb.red, green: rgb.green, blue: rgb.blue)
        return BrandPalette.colorDistance(packed, BrandPalette.accent) < nearBrassDistance
    }

    /// 真鍮に近いとみなす見た目の差（ΔE）。#e0c38c（11）・#f2a66b（19）・#a0826d（24）は近い、
    /// #d4af37（28）・#b8860b（30）・#fbbf24（44）は離れている
    static let nearBrassDistance = 25.0
}
