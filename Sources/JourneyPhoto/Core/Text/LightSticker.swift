import Foundation

/// **この写真の光**の札（板 43d・ストーリーの案2・2026-12-21）。
///
/// スタンプのトレイの「時刻」「日付」は端末の今の時計から置く。夕方に撮った写真を夜に載せると、載せた時刻が入る。
/// この札は**撮った時刻と場所から**その写真の光を言う（「日の入りの12分前」「ゴールデンアワー」など）。
///
/// - 手がかりは `Prepared.placeHint`（撮った時刻 `takenAt` と丸める前の位置 `exactCoords`）。端末の中だけの値で、
///   下書きから戻した写真と位置の無い写真には無い。**撮った瞬間が確かでない写真**（EXIF に時差が無く、端末の時間帯で
///   読んだ時刻・`takenAtIsExact`）も出さない。どれもトレイは今のまま
/// - 時間帯は観光スポットの頁の「おすすめの時間」と同じ判定（`SpotLight.lightSpans`・計算は `SunTimes`）。
///   ゴールデンアワーは太陽の中心の高さ +6°〜−4°、ブルーアワーは −4°〜−6°（言い方は 2026-10-03 owner 判断。
///   「マジックアワー」は使わない）。白夜、極夜の日も、頁が名前を出す時間なら名前の札を出す（極夜はゴールデンアワーなし）
/// - 札は2つまで。先に日の出、日の入りからの分（その日に日の出か日の入りがあり、`nearMinutes` 分以内のときだけ）、
///   次に時間帯の名前
/// - 分は、撮った時刻を分へ切り捨て（写真の撮影時刻の表示と同じ）、日の入り、日の出を分へ四捨五入（光の時刻の表示と同じ）
///   してから引く。「17:19 に撮影」「日の入り 17:31」と出る写真は「日の入りの12分前」になり、表示と食い違わない
/// - **どの時間帯でもない昼と夜は出さない**
/// - 時計の時刻（「16:28 に撮影」「日の入り 16:40」）は出さない。撮った土地の時刻帯を持っていないため
///   （EXIF の時差は `takenAt` を決めるのに使い、残していない）。端末の時刻帯で言うと旅先の写真で読み違える
enum LightSticker {

    /// トレイのチップ1つ（押すと写真の上に `TextOverlay.Kind.light` の札を置く）
    struct Label: Equatable, Hashable {
        /// 写真の上に置く文字（頭の印は `TextOverlay.Kind.light.symbol` が付ける）
        let text: String
        /// 読み上げ（英語は略さない）
        let spoken: String
        /// チップの絵（SF Symbols）
        let systemImage: String
    }

    /// 日の出、日の入りからの分を言う上限。これより離れていれば時間帯の名前だけ
    /// （高緯度の夏はゴールデンアワーが何時間も続き、「日の入りの3時間前」は光の言葉にならない）
    static let nearMinutes = 60

    /// 写真の手がかりから。撮った時刻か位置が無ければ出さない
    static func labels(for hint: PhotoPlaceHint?) -> [Label] {
        // 撮った瞬間が確かでない（EXIF に時差が無い）写真は出さない。端末の時間帯で読んだ時刻は旅先で何時間もずれ、
        // 嘘の光を言う（`PhotoPlaceHint.takenAtIsExact`）
        guard let hint, hint.takenAtIsExact, let takenAt = hint.takenAt, let coords = hint.exactCoords else { return [] }
        return labels(takenAt: takenAt, lat: coords.lat, lng: coords.lng)
    }

    /// 撮った瞬間と位置から（試験はここを直に呼ぶ）
    static func labels(takenAt: Date, lat: Double, lng: Double) -> [Label] {
        guard lat.isFinite, lng.isFinite, abs(lat) <= 90, abs(lng) <= 180,
              let solar = TimeZone(secondsFromGMT: Int((lng * 240).rounded())) else { return [] }
        // 暦日は経度で決まる土地の日（太陽の真夜中で切る）。撮った土地の時刻帯は持っていないが、`SunTimes` の時間帯は
        // 南中の前後 12 時間の内に収まるので、この日だけ見れば足りる
        guard let ymd = SpotLight.ymd(offset: 0, from: takenAt, in: solar),
              let day = SunTimes.compute(ymd, lat: lat, lng: lng) else { return [] }
        // 時間帯は観光スポットの頁の「おすすめの時間」と同じ判定（`SpotLight.lightSpans`）。白夜、極夜の日も、
        // 頁が「ゴールデンアワー（翌朝まで）」「（一日中）」と出す時間なら名前の札を出す（極夜はゴールデンアワーを出さない）
        let altitude = SunTimes.altitudeRange(ymd, lat: lat, lng: lng)
        guard let light = SpotLight.lightSpans(day, altitude: altitude).first(where: { $0.contains(takenAt) })
        else { return [] }
        var result: [Label] = []
        // 分の札は、その日に日の出か日の入りがあるときだけ。朝の帯は日の出、夕の帯は日の入りから数え、
        // 昼をまたいだ1本の帯は近い方から数える
        let events: [(date: Date, sunrise: Bool)] = light.allDay
            ? [day.sunrise.map { ($0, true) }, day.sunset.map { ($0, false) }].compactMap { $0 }
            : [(light.isMorning ? day.sunrise : day.sunset).map { ($0, light.isMorning) }].compactMap { $0 }
        if let event = events.min(by: { abs($0.date.timeIntervalSince(takenAt)) < abs($1.date.timeIntervalSince(takenAt)) }),
           let near = relative(takenAt, to: event.date, sunrise: event.sunrise) {
            result.append(near)
        }
        result.append(light.kind == .golden
            ? Label(text: L("ゴールデンアワー", "Golden hour"), spoken: L("ゴールデンアワー", "Golden hour"),
                    systemImage: "sun.max")
            : Label(text: L("ブルーアワー", "Blue hour"), spoken: L("ブルーアワー", "Blue hour"),
                    systemImage: "sun.horizon"))
        return result
    }

    /// 「日の入りの12分前」「日の出の8分後」「日の入り」。`nearMinutes` 分より離れていれば nil
    private static func relative(_ takenAt: Date, to event: Date, sunrise: Bool) -> Label? {
        // 撮った時刻は分へ切り捨て（写真の撮影時刻の表示 `PhotoMetaLine.stamp` は秒を落とす）、日の入り、日の出は
        // 四捨五入（光の時刻の表示 `SunTimes.clock` と同じ）。見る人が「17:19」と「17:31」を見て数える分と合わせる
        let taken = Date(timeIntervalSince1970: (takenAt.timeIntervalSince1970 / 60).rounded(.down) * 60)
        let seconds = taken.timeIntervalSince(SunTimes.roundedToMinute(event))
        let minutes = Int((seconds / 60).rounded())
        guard abs(minutes) <= nearMinutes else { return nil }
        let image = sunrise ? "sunrise" : "sunset"
        let n = abs(minutes)
        switch (sunrise, minutes) {
        case (true, 0):
            return Label(text: L("日の出", "Sunrise"), spoken: L("日の出", "Sunrise"), systemImage: image)
        case (false, 0):
            return Label(text: L("日の入り", "Sunset"), spoken: L("日の入り", "Sunset"), systemImage: image)
        case (true, ..<0):
            return Label(text: L("日の出の\(n)分前", "\(n) min before sunrise"),
                         spoken: L("日の出の\(n)分前", "\(n) minutes before sunrise"), systemImage: image)
        case (true, _):
            return Label(text: L("日の出の\(n)分後", "\(n) min after sunrise"),
                         spoken: L("日の出の\(n)分後", "\(n) minutes after sunrise"), systemImage: image)
        case (false, ..<0):
            return Label(text: L("日の入りの\(n)分前", "\(n) min before sunset"),
                         spoken: L("日の入りの\(n)分前", "\(n) minutes before sunset"), systemImage: image)
        case (false, _):
            return Label(text: L("日の入りの\(n)分後", "\(n) min after sunset"),
                         spoken: L("日の入りの\(n)分後", "\(n) minutes after sunset"), systemImage: image)
        }
    }
}
