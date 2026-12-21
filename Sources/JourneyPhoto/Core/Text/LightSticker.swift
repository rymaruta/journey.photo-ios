import Foundation

/// **この写真の光**の札（板 43d・ストーリーの案2・2026-12-21）。
///
/// スタンプのトレイの「時刻」「日付」は端末の今の時計から置く。夕方に撮った写真を夜に載せると、載せた時刻が入る。
/// この札は**撮った時刻と場所から**その写真の光を言う（「日の入りの12分前」「ゴールデンアワー」など）。
///
/// - 手がかりは `Prepared.placeHint`（撮った時刻 `takenAt` と丸める前の位置 `exactCoords`）。端末の中だけの値で、
///   下書きから戻した写真と位置の無い写真には無い。そのときは札を出さない（トレイは今のまま）
/// - 光の区切りは `SunTimes`（光の時刻の節、撮る画面の `ComposeLight` と同じ計算）。
///   ゴールデンアワーは太陽の中心の高さ +6°〜−4°、ブルーアワーは −4°〜−6°（言い方は 2026-10-03 owner 判断。
///   「マジックアワー」は使わない）
/// - 札は2つまで。先に日の出、日の入りからの分（`nearMinutes` 分以内のときだけ）、次に時間帯の名前
/// - 分は時刻の表示（`SunTimes.clock`）と同じく、両方の瞬間を分へ四捨五入してから引く。
///   光の時刻の節で「日の入り 17:31」と出る日に 17:19 に撮った写真は「日の入りの12分前」になり、表示と食い違わない
/// - **どの時間帯でもない昼と夜は出さない。** 白夜、極夜（その日に日の出か日の入りが無い）も出さない（作り話をしない）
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
        guard let takenAt = hint?.takenAt, let coords = hint?.exactCoords else { return [] }
        return labels(takenAt: takenAt, lat: coords.lat, lng: coords.lng)
    }

    private enum Phase {
        case morningBlue, morningGolden, eveningGolden, eveningBlue
        var isMorning: Bool { self == .morningBlue || self == .morningGolden }
        var isGolden: Bool { self == .morningGolden || self == .eveningGolden }
    }

    /// 撮った瞬間と位置から（試験はここを直に呼ぶ）
    static func labels(takenAt: Date, lat: Double, lng: Double) -> [Label] {
        guard lat.isFinite, lng.isFinite, abs(lat) <= 90, abs(lng) <= 180,
              let solar = TimeZone(secondsFromGMT: Int((lng * 240).rounded())) else { return [] }
        // 暦日は経度で決まる土地の日（太陽の真夜中で切る）。撮った土地の時刻帯は持っていないが、`SunTimes` の時間帯は
        // 南中の前後 12 時間の内に収まるので、この日だけ見れば足りる。白夜、極夜の日（日の出か日の入りが無い）は出さない
        guard let ymd = SpotLight.ymd(offset: 0, from: takenAt, in: solar),
              let day = SunTimes.compute(ymd, lat: lat, lng: lng), let sunrise = day.sunrise, let sunset = day.sunset
        else { return [] }
        let spans: [(Phase, SunTimes.Span)] = [(.morningBlue, day.morningBlue), (.morningGolden, day.morningGolden),
                                               (.eveningGolden, day.eveningGolden), (.eveningBlue, day.eveningBlue)]
        // 端が両方ある時間帯だけ（白夜に近い日はブルーアワーの端が欠ける）
        guard let phase = spans.first(where: { _, span in
            guard let s = span.start, let e = span.end, s < e else { return false }
            return s <= takenAt && takenAt < e
        })?.0 else { return [] }
        var result: [Label] = []
        if let near = relative(takenAt, to: phase.isMorning ? sunrise : sunset, sunrise: phase.isMorning) {
            result.append(near)
        }
        result.append(phase.isGolden
            ? Label(text: L("ゴールデンアワー", "Golden hour"), spoken: L("ゴールデンアワー", "Golden hour"),
                    systemImage: "sun.max")
            : Label(text: L("ブルーアワー", "Blue hour"), spoken: L("ブルーアワー", "Blue hour"),
                    systemImage: "sun.horizon"))
        return result
    }

    /// 「日の入りの12分前」「日の出の8分後」「日の入り」。`nearMinutes` 分より離れていれば nil
    private static func relative(_ takenAt: Date, to event: Date, sunrise: Bool) -> Label? {
        let seconds = SunTimes.roundedToMinute(takenAt).timeIntervalSince(SunTimes.roundedToMinute(event))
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
