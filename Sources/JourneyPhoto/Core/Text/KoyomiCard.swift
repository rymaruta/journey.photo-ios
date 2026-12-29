import Foundation

/// 共有の絵「暦（差し色）」（2026-11-18 owner「暦 差し色採用」・模型は Artifact「共有の絵の新しい形」の「暦　差し色」）。
///
/// 写真から取った一色（`Ground`・暗い色）を全面に塗り、写真を**切らずに**置き、
/// その下に字の段（二十四節気の名前・英字・細い線・日付と撮影地と節気の番号の3列・意味の一文）。写真の上には何も重ねない。
/// ストーリー（`TravelStory.Kind.koyomi`・1080×1920）で使う（投稿の共有カードの「暦」は 2026-12-29 に無くした・owner 承認）。
///
/// 寸法と字はここに1か所（Linux の `swift test` で見張る）。描くのは `KoyomiCardRenderer`（UIKit）
enum KoyomiCard {

    // MARK: - 寸法（1080 幅の画素）

    static let width: CGFloat = 1080
    /// 字の段の高さと、写真との間
    static let blockHeight: CGFloat = 340

    /// その字の段の高さ（2026-11-18 確かめ役: 日付を切った国内の写真で、線の下が空のまま 190px 残った）。
    /// 列も意味の一文も無ければ線まで（線から下を詰める）、意味の一文が無ければ意味の行の上まで
    static func blockHeight(for texts: Texts) -> CGFloat {
        if texts.columns.isEmpty && texts.meaning == nil { return ruleY + 1 }
        if texts.meaning == nil { return meaningY }
        return blockHeight
    }
    static let gap: CGFloat = 64
    /// 字の段の左端と幅（左右 72 の格子）
    static let left: CGFloat = 72
    static let contentWidth: CGFloat = 936
    static var right: CGFloat { left + contentWidth }

    /// 節気の名前（明朝 Bold 132px・行の高さ 1.1）。段の上端から y −14。
    /// **2026-11-18 判断: 左は 65。** 模型は 64 だが、安全域（短い辺の 6% = 64.8）の 0.8 外になるので、内側の 65 にした
    static let headingX: CGFloat = 65
    static let headingY: CGFloat = -14
    static let headingSize: CGFloat = 132
    static let headingMinimumSize: CGFloat = 60
    /// 英字（SF 500 30px・字間 0.4em・白 72%）。右端 1008 にそろえる
    static let latinY: CGFloat = 52
    static let latinSize: CGFloat = 30
    static let latinKern: CGFloat = 0.4
    /// 名前と英字の間に空ける幅（長い撮影地を名前の所に出すとき）
    static let headingLatinGap: CGFloat = 32
    /// 細い線（1px・白 35%）
    static let ruleY: CGFloat = 150
    /// 3列（各幅 300・左端 72、384、696）
    static let columnX: [CGFloat] = [72, 384, 696]
    static let columnWidth: CGFloat = 300
    /// 値を描く幅の上限。**2026-11-18 判断（確かめ役）:** 幅 300 いっぱいに描くと、長い撮影地（東牟婁郡那智勝浦町）が
    /// 隣の列の値（17 / 24）と 12px まで詰まった（run 1491 の絵）。列の間を最低 24px 空ける
    static let valueWidth: CGFloat = 276
    static let columnGapMinimum: CGFloat = 24
    static let eyebrowY: CGFloat = 180
    static let eyebrowSize: CGFloat = 30
    static let eyebrowKern: CGFloat = 0.24
    static let valueY: CGFloat = 226
    static let valueSize: CGFloat = 36
    /// 撮影地（明朝）が長いときの最小。33px はインスタで 12pt（板の本文の最小）。
    /// 入らなければ一つ大きい単位（`Column.fallback`）、それも入らなければ末尾を切り詰める（2026-11-18 判断・確かめ役）
    static let valueMinimumSize: CGFloat = 33
    /// 意味の一文（SF 400 34px・白 75%）
    static let meaningY: CGFloat = 292
    static let meaningSize: CGFloat = 34

    /// 字の白の濃さ（地の色の上）
    enum Ink {
        static let latin: Double = 0.72
        static let rule: Double = 0.35
        static let eyebrow: Double = 0.65
        static let meaning: Double = 0.75
    }

    /// 地の色（写真の平均の色から）。Linux でも確かめられるように数だけで持つ
    enum Ground {
        /// 地の相対輝度。白の字が 12:1、灰（#B8B8B8）の字が 6:1 になる暗さ
        static let targetLuminance = 0.035
        /// 彩度の上限（派手な写真でも地が色で騒がない）
        static let maximumSaturation = 0.5

        /// 写真の平均の色（sRGB 0〜255）から、地の色（sRGB 0〜255）。色相は写真のまま
        static func color(red: Double, green: Double, blue: Double) -> (red: Double, green: Double, blue: Double) {
            let r = red / 255, g = green / 255, b = blue / 255
            let maxV = max(r, g, b), minV = min(r, g, b), delta = maxV - minV
            var hue = 0.0
            if delta > 0 {
                if maxV == r {
                    hue = (g - b) / delta
                } else if maxV == g {
                    hue = (b - r) / delta + 2
                } else {
                    hue = (r - g) / delta + 4
                }
                hue /= 6
                if hue < 0 { hue += 1 }
            }
            let saturation = min(maxV == 0 ? 0 : delta / maxV, maximumSaturation)
            var low = 0.0, high = 1.0
            for _ in 0..<32 {
                let mid = (low + high) / 2
                let c = hsb(hue, saturation, mid)
                if ShareCardSafeArea.luminance(red: c.red, green: c.green, blue: c.blue) > targetLuminance {
                    high = mid
                } else {
                    low = mid
                }
            }
            return hsb(hue, saturation, low)
        }

        /// 色相・彩度・明るさ（0〜1）から sRGB（0〜255）
        static func hsb(_ hue: Double, _ saturation: Double, _ brightness: Double)
            -> (red: Double, green: Double, blue: Double) {
            let h = (hue * 6).truncatingRemainder(dividingBy: 6)
            let c = brightness * saturation
            let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
            let m = brightness - c
            let rgb: (Double, Double, Double)
            switch h {
            case ..<1: rgb = (c, x, 0)
            case ..<2: rgb = (x, c, 0)
            case ..<3: rgb = (0, c, x)
            case ..<4: rgb = (0, x, c)
            case ..<5: rgb = (x, 0, c)
            default: rgb = (c, 0, x)
            }
            return ((rgb.0 + m) * 255, (rgb.1 + m) * 255, (rgb.2 + m) * 255)
        }
    }

    // MARK: - 絵の枠

    /// 絵の高さと、字を置いてよい上下の線（ストーリー・1080×1920）
    enum Frame {
        static let height: CGFloat = 1920
        /// 字の段の下端がこれを越えない（下 20% の返信欄の上）
        static let textBottom: CGFloat = 1920 * (1 - ShareCardSafeArea.storyBottomFraction)
        /// 字の段の上端はこれより下（上 14%）
        static let textTop: CGFloat = 1920 * ShareCardSafeArea.storyTopFraction
    }

    /// 写真の枠と字の段の上端
    struct Placement: Equatable {
        let photo: CGRect
        let blockTop: CGFloat
    }

    /// 写真の上の余白の最小（2026-11-18 判断・まとめ役。owner「上の余白がないのでバランス悪い」）
    static let photoTopMinimum: CGFloat = 96

    /// 写真の上に取る余白。**写真の左右の余白と同じ大きさで、最小 96**。幅いっぱいの写真は上 14% の帯（字を置かない所）の下から
    static func topMargin(photoWidth w: CGFloat) -> CGFloat {
        let side = max(0, (width - w) / 2)
        if side < 0.5 { return Frame.textTop }
        return max(side, photoTopMinimum)
    }

    /// 写真（幅 ÷ 高さ = `aspect`）を切らずに置く。
    /// - 幅の上限 1080、高さの上限は「字の下端の線 − 段 340 − 間 64 − 上の余白」。超えるなら高さを上限にして幅を縮め、左右の真ん中
    /// - **写真の上に必ず余白を取る**（`topMargin`・2026-11-18 判断。前は写真の上端を 0 まで上げてよく、縦長は絵の上の端に付いていた）
    /// - 写真＋間＋段の塊を上下の真ん中に。上の余白が足りなければ塊を下げ、それでも下の線を越えるなら写真を縮める
    /// - 段の上端が上の線より上なら下げる
    /// - `block`: 字の段の高さ（`blockHeight(for:)`。列の無い段は低い）
    static func place(aspect: CGFloat, block blockHeight: CGFloat = blockHeight) -> Placement {
        let a = aspect.isFinite && aspect > 0 ? aspect : 1
        let maxH = max(1, Frame.textBottom - blockHeight - gap)
        var h = min(width / a, maxH)
        // 上の余白を取って、段の下端が線を越えない一番大きい高さ（0.5px 刻み。上の余白は幅で変わるので順に見る）
        while h > 1, topMargin(photoWidth: min(width, h * a)) + h + gap + blockHeight > Frame.textBottom + 0.001 {
            h -= 0.5
        }
        let w = min(width, h * a)
        let group = h + gap + blockHeight
        var y = max(min((Frame.height - group) / 2, Frame.textBottom - group), topMargin(photoWidth: w))
        if y + h + gap < Frame.textTop { y = Frame.textTop - h - gap }
        return Placement(photo: CGRect(x: (width - w) / 2, y: y, width: w, height: h), blockTop: y + h + gap)
    }

    // MARK: - 字

    struct Column: Equatable {
        let key: String
        let value: String
        /// 撮影地は明朝、ほかは SF の等幅数字
        let serif: Bool
        /// 最小の字（33px）でも幅 276 に入らないときに代わりに出す、短い字（撮影地の大きい単位）。
        /// 2026-11-18 判断（Mac run 1483 の点検で「Saint-Germain-en-Laye」が 30px で幅 300 に入らず「Saint-Germain-en…」と切れた）:
        /// 地名を途中で切るより、一つ大きい単位（国・県）を丸ごと出す。それも入らなければ末尾を切り詰める
        var fallback: String? = nil
    }

    struct Texts: Equatable {
        /// 大きな明朝（節気の名前。節気を出さないときは撮影地）
        let heading: String
        /// 大きな名前が最小の字でも入らないときの、一つ大きい単位（節気を出さないときだけ）
        var headingFallback: String? = nil
        /// 名前が節気か（意味の一文と SOLAR TERM の列がある）
        let isSolarTerm: Bool
        /// 右の英字（節気の読み・南半球では国名）
        let latin: String?
        /// 3列（無い値の列は詰める）
        let columns: [Column]
        /// 節気の意味の一文
        let meaning: String?

        init(heading: String, isSolarTerm: Bool, latin: String?, columns: [Column], meaning: String?,
             headingFallback: String? = nil) {
            self.heading = heading
            self.isSolarTerm = isSolarTerm
            self.latin = latin
            self.columns = columns
            self.meaning = meaning
            self.headingFallback = headingFallback
        }
    }

    /// 絵に載せる字。
    /// - `takenDay`: 撮った日（UTC 0 時で持つ暦の日）。無い・日付を出さない（`showsDate == false`）なら節気も出さない
    ///   （節気は日付の手がかりなので、日付を伏せた人の絵に出さない）
    /// - 南半球（緯度が 0 より小さい、座標が無ければ撮影地の国が南半球の国）なら節気を出さない。
    ///   **同じ地名を2度出さない**（2026-11-18 判断・確かめ役。run 1491 のシドニーの絵で「Australia」が名前・英字・列に3回出た）:
    ///   大きな名前＝出してよい中でいちばん細かい地名、英字＝国の英名（大きな名前と同じなら出さない）、
    ///   列は DATE だけ（国の英字が作れないときだけ COUNTRY）
    /// - `place`: 列に出す撮影地（呼ぶ側が細かさを決める）。`country`: 絵に出す撮影地の国（海外のとき）。
    ///   `hemisphereCountry`: 南半球かを見分ける国（絵には出さない・既定は `country`）
    /// - `regionLatin`: 日本の都道府県の英名（ISHIKAWA）。節気を出さないときの英字（国の英字が無いとき・2026-11-18 確かめ役）
    static func texts(takenDay: Date?, showsDate: Bool, latitude: Double?, place: String?,
                      country: String?, hemisphereCountry: String?? = nil, placeFallback: String? = nil,
                      regionLatin: String? = nil) -> Texts {
        let date = showsDate ? takenDay.map(dateText) : nil
        let south = isSouthern(latitude: latitude, country: hemisphereCountry ?? country)
        let placeValue = place.flatMap(clean).map(withoutDistrict)
        let fallback = placeFallback.flatMap(clean).map(withoutDistrict).flatMap { $0 == placeValue ? nil : $0 }
        if let takenDay, showsDate, !south {
            let term = SolarTerm.term(onDay: takenDay)
            var columns: [Column] = []
            if let date { columns.append(Column(key: "DATE", value: date, serif: false)) }
            if let placeValue { columns.append(Column(key: "PLACE", value: placeValue, serif: true, fallback: fallback)) }
            columns.append(Column(key: "SOLAR TERM", value: "\(term.number) / 24", serif: false))
            return Texts(heading: term.name, isSolarTerm: true, latin: term.latin, columns: columns,
                         meaning: term.meaning)
        }
        let countryValue = country.flatMap(clean)
        let heading = placeValue ?? countryValue ?? TravelStory.onTheRoad
        func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
        // 英字は国の英名（日本は都道府県の英名）。大きな名前と同じ（「Australia」を大きく出した）なら出さない
        let latin = (countryValue.flatMap(countryLatin) ?? regionLatin.flatMap(clean)?.uppercased())
            .flatMap { same($0, heading) ? nil : $0 }
        var columns: [Column] = []
        if let date { columns.append(Column(key: "DATE", value: date, serif: false)) }
        // 国の英字が作れない（和名の北半球の国など）ときだけ、国を列に出す
        if let countryValue, countryLatin(countryValue) == nil, !same(countryValue, heading) {
            columns.append(Column(key: "COUNTRY", value: countryValue, serif: true))
        }
        let headingFallback = (fallback ?? countryValue).flatMap { same($0, heading) ? nil : $0 }
        return Texts(heading: heading, isSolarTerm: false, latin: latin, columns: columns, meaning: nil,
                     headingFallback: headingFallback)
    }

    /// 日本の「〇〇郡〇〇町」「〇〇郡〇〇村」は郡を落とす（町村の名だけで場所が分かる・2026-11-18 判断・確かめ役）
    static func withoutDistrict(_ value: String) -> String {
        guard let gun = value.range(of: "郡", options: .backwards), let tail = value.last, "町村".contains(tail) else {
            return value
        }
        let rest = String(value[gun.upperBound...])
        return rest.count >= 2 ? rest : value
    }

    /// 都道府県の英名（大文字・`ShareCardMap.englishPrefectures`）。日本の都道府県と分からなければ nil
    static func prefectureLatin(_ text: String?) -> String? {
        guard let pref = ShareCardMap.prefectureName(in: text), let index = RegionList.prefectures.firstIndex(of: pref),
              ShareCardMap.englishPrefectures.indices.contains(index) else { return nil }
        return ShareCardMap.englishPrefectures[index].uppercased()
    }

    /// 国とみなせる名前か（2026-11-18 確かめ役: 手で打った「金沢, 石川」の「石川」を国として COUNTRY の列に出していた）。
    /// 南半球の国の表にあるものか、ラテン文字の1語（France・Italy）だけ
    static func isCountryName(_ name: String) -> Bool {
        if southernCountry(name) != nil { return true }
        return !name.isEmpty && !name.contains(" ")
            && name.unicodeScalars.allSatisfy { CharacterSet.letters.contains($0) && $0.isASCII || $0 == "-" }
    }

    /// 「2026.10.10」（撮った日は UTC 0 時で持つ暦の日なので UTC で書く）。年はいつも付ける。
    /// 2026-11-30 判断（確かめ役の指摘）: カードの日付は画面の文ではなく、絵に焼いて載せる板どおりの字なので、
    /// アプリの日付の書き方（`TakenDay.label` の「10月10日」）にはそろえない。旅のストーリーの `TravelStory.dateText` と同じ形。
    /// 雑誌のカード（`MagazineCard`）もこの関数を使う
    static func dateText(_ day: Date) -> String {
        let parts = TripBook.utcCalendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d.%02d.%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 前後の空白を落とし、空なら nil
    private static func clean(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - 南半球

    /// 南半球の国（和名・英名）。座標の無い写真で、撮影地の国から南半球かを決める。
    /// 赤道をまたぐ国（ブラジル・インドネシア・エクアドル・ケニアなど）は、人の多い側で決めた
    /// （ブラジル・インドネシアは南、エクアドル・ケニア・コロンビアは入れない）。座標があれば座標が先
    static let southernCountries: [(ja: String, en: String)] = [
        ("オーストラリア", "Australia"), ("ニュージーランド", "New Zealand"), ("アルゼンチン", "Argentina"),
        ("チリ", "Chile"), ("南アフリカ", "South Africa"), ("ブラジル", "Brazil"), ("ペルー", "Peru"),
        ("ボリビア", "Bolivia"), ("パラグアイ", "Paraguay"), ("ウルグアイ", "Uruguay"), ("インドネシア", "Indonesia"),
        ("フィジー", "Fiji"), ("マダガスカル", "Madagascar"), ("モーリシャス", "Mauritius"), ("ナミビア", "Namibia"),
        ("ボツワナ", "Botswana"), ("ジンバブエ", "Zimbabwe"), ("ザンビア", "Zambia"), ("モザンビーク", "Mozambique"),
        ("タンザニア", "Tanzania"), ("アンゴラ", "Angola"), ("マラウイ", "Malawi"), ("レソト", "Lesotho"),
        ("エスワティニ", "Eswatini"), ("パプアニューギニア", "Papua New Guinea"), ("サモア", "Samoa"),
        ("トンガ", "Tonga"), ("バヌアツ", "Vanuatu"), ("ニューカレドニア", "New Caledonia"),
        ("フランス領ポリネシア", "French Polynesia"), ("東ティモール", "Timor-Leste"),
    ]

    /// 南半球の国の表の行（和名の頭が合う「南アフリカ共和国」、英名の大文字小文字を問わない）
    static func southernCountry(_ country: String?) -> (ja: String, en: String)? {
        guard let name = country.flatMap(clean) else { return nil }
        return southernCountries.first { row in
            name.hasPrefix(row.ja) || name.caseInsensitiveCompare(row.en) == .orderedSame
                || name.lowercased().hasPrefix(row.en.lowercased() + " ")
        }
    }

    /// 南半球か。座標があれば緯度（0 より小さい）、無ければ国
    static func isSouthern(latitude: Double?, country: String?) -> Bool {
        if let latitude, latitude.isFinite { return latitude < 0 }
        return southernCountry(country) != nil
    }

    /// 国名の英字（大文字）。南半球の国の表にあれば英名、ラテン文字の国名ならそのまま
    static func countryLatin(_ country: String) -> String? {
        if let row = southernCountry(country) { return row.en.uppercased() }
        return country.unicodeScalars.allSatisfy(\.isASCII) ? country.uppercased() : nil
    }

    /// 撮影地の文字から国（海外のとき・最後の欠片）。日本・都道府県なら nil
    static func country(of location: String?) -> String? {
        let parts = (location ?? "").components(separatedBy: CharacterSet(charactersIn: ",，、"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !LocationMatch.isPostalOrNumber($0) }
        guard let last = parts.last, !LocationMatch.isJapan(last),
              ShareCardMap.prefectureName(in: location) == nil else { return nil }
        // 1つの欠片は国とは限らない（「山中湖」）。南半球の国の表にあるものだけ国とみなす
        if parts.count == 1 { return southernCountry(last).map { _ in last } }
        return isCountryName(last) ? last : nil
    }

    // MARK: - 字の明暗（地の色の上の白の濃さ）

    /// 地の色（sRGB 0〜255）の上に、白を `alpha` で重ねた色の明暗の比
    static func contrast(ground: (red: Double, green: Double, blue: Double), whiteAlpha alpha: Double) -> Double {
        func blend(_ c: Double) -> Double { c * (1 - alpha) + 255 * alpha }
        let text = ShareCardSafeArea.luminance(red: blend(ground.red), green: blend(ground.green), blue: blend(ground.blue))
        let back = ShareCardSafeArea.luminance(red: ground.red, green: ground.green, blue: ground.blue)
        return ShareCardSafeArea.contrast(text, back)
    }
}
