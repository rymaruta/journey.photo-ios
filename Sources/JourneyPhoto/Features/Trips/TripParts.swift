import SwiftUI

/// **旅とオフライン保存の画面の v2 の決まり**（v2 の板 Trips・TripBook・TripPlans・TripPlanDays・
/// TripPlanPick・OfflineTripSave・OfflineSaveStates・OfflineTrip・OfflineSpot・OfflineSaved、2026-10-14）。
///
/// 値はここに数だけで持つ（Linux のテストで見張る・`TripsDesignTests`）。余白・角・線・字の段は
/// 土台（`JPSpace`・`JPRadius`・`JPStroke`・`JPTypeScale`）を使い、ここには**旅の画面にしか無い寸法**だけを置く。
enum TripStyle {

    // MARK: 旅の一冊（板 TripBook）

    /// 状態バーの所の陰（札 #859・案の頁: 黒 55% → 半ばで 25% → 0。バーの下端から 13pt 先で消える）。
    /// 送っても動かない層に置き、戻るのガラスの丸と時計を、明るい写真の上でも読ませる（`TripBookChrome`）
    static let bookTopShadeStops: [(location: Double, opacity: Double)] = [(0, 0.55), (0.55, 0.25), (1, 0)]
    static let bookTopShadeBelowBar: CGFloat = 13
    /// たどった場所の図の地（板 #0B0C0E）
    static let routeGround: UInt32 = 0x0B0C0E
    /// 図の線（板 1.4 の真鍮の実線。v1 の点線をやめた）
    static let routeLineWidth: CGFloat = 1.5
    /// 図の番号の丸（板 r9・終点だけ r10 の真鍮の塗り）
    static let routeDot: CGFloat = 18
    /// 線を指でなぞる図（頁の案「旅の線を、指でなぞる」・2026-12-22）: まだ通っていない線の濃さ、通った線の太さ、
    /// 白い玉と周りの淡い輪の直径（案の頁の 22 と 40 を、図の幅 350 に合わせて縮めた値）
    static let routeIdleOpacity = 0.45
    static let routeWalkedWidth: CGFloat = 3
    static let routeBall: CGFloat = 20
    static let routeBallHalo: CGFloat = 36
    /// 線の上の写真の窓の高さ（案の頁の 228。いつも同じ高さで場所を取る）
    static let routeWindowHeight: CGFloat = 228

    // MARK: 旅行プラン（板 TripPlans・TripPlanDays・TripPlanPick）

    /// 札の左の組み絵の枠（板 64・角 12 は `JPRadius.field`）
    static let planThumb: CGFloat = 64
    /// 「出発まで N 日」を出すのは、出発がこの日数の内に来るときだけ（2026-10-14 判断: 板は「近い札だけ」と
    /// 書くだけで日数を決めていない。2週間＝旅の支度を始める頃）
    static let departureWindowDays = 14
    /// 日付の欄の高さ（板 52）
    static let dateFieldHeight: CGFloat = 52
    /// 場所の番号の丸（板 24・真鍮の線 1.4）。線は 1.5 にそろえる（`JPStroke` の 1 と 2 の間・2 では
    /// 24 の丸の中で数字が窮屈）
    static let stopNumberSide: CGFloat = 24
    static let stopNumberStroke: CGFloat = 1.5
    /// 選ぶ行の高さ（板 68）と、左の絵（板 48・角 10）
    static let pickRowMinHeight: CGFloat = 68
    static let pickThumb: CGFloat = 48
    /// 選んだ印の丸（板 26）
    static let pickMark: CGFloat = 26
    /// 押せない「作る」の濃さ（板 0.32）
    static let disabledOpacity = 0.32

    // MARK: 電波なしで使う（板 OfflineTripSave・OfflineSaveStates・OfflineSaved）

    /// 保存の進みの線の太さ（板 4・v1 は 6）
    static let progressHeight: CGFloat = 4
    /// 進みの線の地（白 10%）
    static let progressTrackOpacity = 0.10
    /// 途中で止まった進みの真鍮の濃さ（板 50%）
    static let stalledProgressOpacity = 0.5
    // 「端末から削除」の線の赤の濃さ・確かめの「削除する」の地と線は土台の `JPOutlineTone`（2026-10-14）
    /// 圏外の場所の光の時刻の行（板 36）
    static let lightRowMinHeight: CGFloat = 36
    /// 保存した旅の行（板 84）と写真（板 56）
    static let savedRowMinHeight: CGFloat = 84
    static let savedThumb: CGFloat = 56

    // MARK: - 計算（Linux で試す）

    /// 一冊の写真が**どれも撮影日を持たない**（投稿した日でまとめた旅）。板の「投稿日でまとめています」の札
    nonisolated static func groupedByUploadDate(_ photos: [Photo]) -> Bool {
        !photos.isEmpty && photos.allSatisfy { ($0.date ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// 旅の一冊の表紙の題の下の1行（「2026.09.12 — 09.14　3日間」）。題が期間なら「3日間」だけ
    nonisolated static func coverDateLine(_ trip: TripBook.Trip) -> String {
        let days = TripBook.daysLabel(trip.days)
        guard !TripBook.titleIsPeriod(trip) else { return days }
        return "\(TripBook.dateRange(from: trip.start, to: trip.end))\u{2002}\(days)"
    }

    /// 一冊のページの写真の下の1行（板「07:12 · 24mm · f/8」）。**持っているものだけを繋ぐ**。
    /// 時刻はカメラが書いた撮影時刻で、撮影日と食い違えば出さない（`PhotoMetaLine.stamp` と同じ決まり）
    nonisolated static func pageMeta(_ photo: Photo) -> String? {
        var parts: [String] = []
        if let time = pageTime(photo) { parts.append(time) }
        if let focal = trimmed(photo.exif?.focalLength) {
            parts.append(focal.allSatisfy { $0.isNumber || $0 == "." } ? "\(focal)mm" : focal)
        }
        if let aperture = trimmed(photo.exif?.aperture) {
            parts.append(aperture.lowercased().hasPrefix("f") ? aperture : "f/\(aperture)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: PhotoMetaLine.separator)
    }

    /// 撮影時刻だけ（「07:12」）。2枚並びの写真の下に小さく出す（設定は省く・札 #859）。無ければ nil
    nonisolated static func pageTime(_ photo: Photo) -> String? {
        guard let stamp = PhotoMetaLine.stamp(date: photo.date, exifDateTime: photo.exif?.dateTimeOriginal),
              let range = stamp.range(of: PhotoMetaLine.separator) else { return nil }
        let time = String(stamp[range.upperBound...])
        return time.isEmpty ? nil : time
    }

    /// 出発までの日数（`YYYY-MM-DD` 同士を暦の日で数える）。読めなければ nil
    nonisolated static func daysUntil(start: String?, today: String) -> Int? {
        guard let s = TakenDay.ymd(start), let t = TakenDay.ymd(today) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let from = calendar.date(from: DateComponents(year: t.0, month: t.1, day: t.2)),
              let to = calendar.date(from: DateComponents(year: s.0, month: s.1, day: s.2)) else { return nil }
        return calendar.dateComponents([.day], from: from, to: to).day
    }

    /// 札の真鍮の眉「出発まで 3 日」。**出発が `departureWindowDays` の内に来るプランだけ**（板）
    nonisolated static func departureEyebrow(start: String?, today: String) -> String? {
        guard let days = daysUntil(start: start, today: today), days >= 0, days <= departureWindowDays else { return nil }
        if days == 0 { return L("今日出発", "Leaving today") }
        return L("出発まで\(days)日", days == 1 ? "1 day to go" : "\(days) days to go")
    }

    /// 帰ってきたプラン（帰着の日が今日より前）。札を灰にして「帰着済み」と添える（板）
    nonisolated static func isFinished(end: String?, today: String) -> Bool {
        guard let days = daysUntil(start: end, today: today) else { return false }
        return days < 0
    }

    /// プランの札の下の1行（板「2026年10月17日 〜 10月18日 · 6か所」・帰った旅は「· 帰着済み」）
    nonisolated static func planLine(start: String?, end: String?, places: Int, finished: Bool) -> String {
        var parts = [TripPlanText.period(start: start, end: end) ?? L("日付未定", "No dates yet"),
                     TripPlanText.placeCount(places)]
        if finished { parts.append(L("帰着済み", "Back home")) }
        return parts.joined(separator: "\u{2002}")
    }

    /// 日程の通し番号（板: 1日目 1・2、2日目 3 …）。日ごとに、その日の項目の番号を返す
    nonisolated static func stopNumbers(_ counts: [Int]) -> [[Int]] {
        var next = 1
        return counts.map { count in
            defer { next += count }
            return Array(next..<(next + max(count, 0)))
        }
    }

    /// 選んでよい残りの数（1日に置ける数 − いまある数）。0 未満にしない
    nonisolated static func remaining(dayCount: Int, max: Int) -> Int {
        Swift.max(max - dayCount, 0)
    }

    /// 「保存した旅」の容量の線の割合（使っている分 ÷（使っている分＋空き））。空きが読めなければ nil（線を出さない）
    nonisolated static func usageFraction(used: Int64, free: Int64?) -> Double? {
        guard let free, free >= 0 else { return nil }
        let total = Double(max(used, 0)) + Double(free)
        guard total > 0 else { return nil }
        return min(max(Double(max(used, 0)) / total, 0), 1)
    }

    /// 「48 MB」を数と単位に分ける（板: 数は細い大きな数字、単位は 13 の灰）。分けられなければ単位は空
    nonisolated static func splitBytes(_ label: String) -> (number: String, unit: String) {
        guard let space = label.lastIndex(of: " "), label.hasSuffix("B") else { return (label, "") }
        return (String(label[..<space]), String(label[label.index(after: space)...]))
    }

    private nonisolated static func trimmed(_ s: String?) -> String? {
        let v = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }
}

/// 場所の番号の丸（板 TripPlanDays・OfflineTrip: 24・**真鍮の線と真鍮の数字**・地は黒）。
/// 旅行プランの日程と、圏外の旅行プランで同じ形を使う。地図の画像の点と同じ番号
struct TripStopNumber: View {
    let number: Int

    var body: some View {
        Text("\(number)")
            .font(JPFont.number(JPTypeScale.caption, weight: .bold))
            .foregroundStyle(WebTheme.accent)
            .frame(width: TripStyle.stopNumberSide, height: TripStyle.stopNumberSide)
            .overlay(Circle().strokeBorder(WebTheme.accent, lineWidth: TripStyle.stopNumberStroke))
            .accessibilityHidden(true)
    }
}

/// 線の小ボタン（板 `.bo`: 44・白 14% の線・15 の semibold）。**幅は中身に合わせる**
/// （`fill` で札の幅いっぱい）。消すもの（端末から削除）は赤の塗りに白の字（2026-11-21 判断・札 #679・`JPOutlineTone.danger`）。
/// 札の中の削除の確かめは `JPDeleteConfirm`。形は土台の `jpOutlineButton`（2026-10-14 判断: 線の小ボタンを1つに寄せた）
struct TripOutlineButton: View {
    let title: String
    var danger = false
    var fill = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .jpOutlineButton(.regular, tone: danger ? .danger : .plain, fullWidth: fill)
        }
        .buttonStyle(.plain)
    }
}

/// 保存の進み（板 OfflineTripSave: 高さ 4・白 10% の地に真鍮。途中で止まったら真鍮 50%）
struct OfflineProgressBar: View {
    let done: Int
    let total: Int
    var stalled = false

    var body: some View {
        let fraction = total > 0 ? min(max(Double(done) / Double(total), 0), 1) : 0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(TripStyle.progressTrackOpacity))
                Capsule()
                    .fill(WebTheme.accent.opacity(stalled ? TripStyle.stalledProgressOpacity : 1))
                    .frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: TripStyle.progressHeight)
        .accessibilityElement()
        .accessibilityLabel(L("端末への保存", "Saving to this iPhone"))
        .accessibilityValue(OfflineTripText.progressAccessibility(done: done, total: total))
    }
}

/// 日程の行の中身（板 TripPlanDays: 真鍮の番号の丸 → 撮影スポットは明朝・撮影地は SF の太字 →
/// 季節の一文と時間帯の札（F30）→ ひとこと）。**作る流れの下書きと日程の画面で同じ部品**（2026-11-10・札 #521）
struct TripStopLabel: View {
    let number: Int
    let name: String
    let isSpot: Bool
    /// 「冬（12月）· …」。台帳に案内の無い行・撮影地・日付の無いプランは nil
    var season: String? = nil
    /// 時間帯の札（1つずつ・着く時刻に合う札だけ明るい・2026-11-23 判断）。案内の無い行は空
    var timeChips: [TripDraft.TimeChip] = []
    var note: String? = nil
    /// 着く時刻の目安（分・札 #677）。`showsTime` のときだけ出す（作る流れの下書きは出さない）
    var time: Int? = nil
    var showsTime = false
    /// 朝の場所に遅れて着く一言・待たせなかった夜の場所の日の入り（`TripTimes.cautionLine`）
    var timeCaution: String? = nil
    /// 番号の丸の右の写真（自分の写真か観光スポットの写真・`TripPlanPhotos.thumb`・札 #710）。無ければ置かない
    var thumb: TripStopThumb? = nil

    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = TripTimeStyle.columnWidth
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 大きな字の設定では時刻の列を作らず、名前の上に置く（列が名前を押しつぶさない）
        let inColumn = showsTime && !typeSize.isAccessibilitySize
        HStack(alignment: .top, spacing: JPSpace.s) {
            if inColumn {
                TripTimeText(minutes: time)
                    .frame(width: timeWidth, alignment: .trailing)
                    .padding(.top, 1)
                    .padding(.trailing, TripTimeStyle.columnGap - JPSpace.s)
            }
            TripStopNumber(number: number)
                .padding(.top, 2)
            if let thumb {
                // AI が作っている途中の行（`TripAIViews.row`）と同じ形: 44pt・角 10
                TripStopThumbView(thumb: thumb)
            }
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                if showsTime, !inColumn, time != nil {
                    TripTimeText(minutes: time)
                }
                Text(name)
                    .font(isSpot ? JPFont.rowTitle : JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(2)
                if season != nil || !timeChips.isEmpty {
                    // 季節の一文（白 60%・12）と時間帯の札（白 5% の地・白 10% の縁・12 の 600）
                    TripWrapRow {
                        if let season {
                            // 最初の1文だけを渡している（`TripDraft.seasonLine`）。途中で切らずに折り返す
                            Text(season)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.faint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(timeChips) { chip in
                            TripTimeChip(text: chip.text, emphasis: chip.emphasis)
                        }
                    }
                }
                // 添えたひとこと（あるときだけ）
                if let note, !note.isEmpty {
                    Text(note)
                        .font(JPFont.footnote)
                        .lineSpacing(3)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(3)
                }
                if showsTime, let timeCaution {
                    Text(timeCaution)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, JPSpace.s)
        .frame(minHeight: JPHeight.tallRow)
        .contentShape(Rectangle())
        // 読み上げは「1 · 9時、名前 · 季節 · 時間帯 · ひとこと」（番号の丸は絵として隠している）
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.spoken(number: number, name: name, time: showsTime ? time : nil,
                                        parts: [season] + timeChips.map { Optional($0.spoken) } + [note, showsTime ? timeCaution : nil]))
        // 行の写真は飾り（読み上げから外している）。行をまとめると中の識別子は消えるので、写真の種類は行の識別子で出す
        // （UI テスト `testCapturesTripPlanStopPhotos` が探す・2026-11-23 確かめ役の指摘）
        .accessibilityIdentifier(Self.identifier(thumb))
    }

    /// 行の識別子。写真のある行は写真の種類（自分の写真・観光スポットの写真）
    nonisolated static func identifier(_ thumb: TripStopThumb?) -> String {
        guard let thumb else { return "tripPlan.stop" }
        return thumb.isMine ? "tripPlan.stopPhoto" : "tripPlan.stopSpotPhoto"
    }

    /// 読み上げの字（「1 9時、日比谷公園 …」）
    nonisolated static func spoken(number: Int, name: String, time: Int?, parts: [String?]) -> String {
        ([String(number), TripTimes.spokenStop(time, name: name)] + parts.compactMap { $0 })
            .filter { !$0.isEmpty }.joined(separator: "\u{2002}")
    }
}

/// 時間帯の札（板 TripPlanDays F30 の `夜景 · 夜`）
struct TripTimeChip: View {
    let text: String
    /// 着く時刻に合うか（2026-11-23 判断）。合う札は白い字と強い縁に真鍮の点、ほかは控えめ（字 白 60%・地なし）。
    /// 着く時刻が分からない行（`.plain`）は板どおり
    var emphasis: TripDraft.TimeChip.Emphasis = .plain

    var body: some View {
        HStack(spacing: 4) {
            if emphasis == .match {
                // 色だけで伝えない（点の形でも分かる・読み上げは「着く時間帯」）
                Circle().fill(WebTheme.accent).frame(width: 5, height: 5)
            }
            Text(text)
                .font(JPFont.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(emphasis == .match ? WebTheme.text : (emphasis == .other ? WebTheme.faint : WebTheme.muted))
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Color.white.opacity(emphasis == .other ? 0 : (emphasis == .match ? 0.10 : 0.05)), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(emphasis == .match ? 0.24 : (emphasis == .other ? 0.08 : 0.10)),
                                        lineWidth: JPStroke.hairline))
        .fixedSize()
    }
}

/// 季節の一文と札を並べる（字が大きいときは縦に積む・`ViewThatFits`）
struct TripWrapRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) { content() }
            VStack(alignment: .leading, spacing: JPSpace.xxs) { content() }
        }
    }
}

/// 日の見出しの下の1行（日の出・日の入り / 重なり / 間に合わないとき）。字は 12・白 60%（知らせは白 72%）
struct TripDayNote: View {
    let text: String
    var symbol: String? = nil
    var strong = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(JPFont.caption)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(JPFont.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(strong ? WebTheme.muted2 : WebTheme.faint)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 日の出・日の入りの1行の字（「日の出 7:02 · 日の入り 16:45」）
enum TripSunText {
    static func line(_ sun: TripDraft.Sun) -> String? {
        var parts: [String] = []
        if let r = sun.sunrise { parts.append(L("日の出 \(r)", "Sunrise \(r)")) }
        if let s = sun.sunset { parts.append(L("日の入り \(s)", "Sunset \(s)")) }
        return parts.isEmpty ? nil : parts.joined(separator: "\u{2002}")
    }
}
