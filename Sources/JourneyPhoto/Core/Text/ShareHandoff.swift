import Foundation

/// 写真アプリの「共有 → Journey Photo」（共有の拡張）から、アプリ本体へ写真を渡す決まり（2026-12-21・デザインの板の頁12 案9）。
///
/// 拡張は写真を縮めずにファイルのまま置き場（App Group の中の `folderName`）へ移し、`manifestName` に並びを書くだけ。
/// 本体は前面に来たときに一番新しい1回分を読み、今の投稿の画面（`TabRouter.openDevelopUpload`）で開く。
/// 縮める、撮影情報を落とす、撮影地を引くのは本体の今の流れ（`ImagePreparer`・`UploadViewModel`）に任せる。
/// 拡張のメモリの上限（約120MB）の中で写真を開かないため。
///
/// 🔴 **拡張そのものはまだ無い**（札 #868）。拡張の App ID、App Group、配布用のプロファイルを owner が
/// Apple の開発者サイトで足すまで、TestFlight の署名（`ios-testflight.yml` の `fetch-signing-files` は本体の束だけ取る）
/// が通らないため。それまでは置き場が無い（`ShareInbox.root` が nil）ので、本体のこの入口は何もしない。
///
/// このファイルは Foundation だけを使う（拡張にもそのまま入れられるように）
enum ShareHandoff {

    /// 本体と拡張が写真を受け渡す App Group。owner が開発者サイトでこの名前で登録する（札 #868）
    static let appGroup = "group.com.journeyphoto.JourneyPhoto"

    /// 置き場の中のフォルダ。1回の共有ごとに `batchName` のフォルダを1つ作る
    static let folderName = "ShareInbox"

    /// 1回分の並び（拡張が最後に書く。これが無いフォルダは書きかけとして読まない）
    static let manifestName = "handoff.json"

    /// 1回に渡せる枚数。**投稿の画面が一度に扱える数と同じ**（`UploadViewModel.maxSelection`）。
    /// 拡張は本体の画面の型を持てないので数で書き、試験で突き合わせる
    static let maxPhotos = 10

    /// これより古い受け渡しは読まずに消す（共有したあと、アプリを開かないまま日が過ぎた分）
    static let maxAge: TimeInterval = 24 * 60 * 60

    /// 時計が戻ったときの遊び。これより先の日付の受け渡しも古いものと同じく消す
    static let futureSlack: TimeInterval = 5 * 60

    /// 読める写真の形（拡張子・小文字で比べる）。動画、PDF、RAW などは投稿の画面が扱えない
    static let readableExtensions: Set<String> = ["jpg", "jpeg", "heic", "heif", "png"]

    /// 1回分の並び
    struct Manifest: Codable, Equatable {
        /// 形の版。上がったら古い本体は読まずに消す（`currentVersion`）
        var version: Int
        var createdAt: Date
        /// 共有された順のファイル名（フォルダの中の名前だけ）
        var files: [String]
    }

    static let currentVersion = 1

    /// 開く投稿の画面は、ふだんの投稿（＋から開く）と同じく公開で始める。選んで共有した写真なので、
    /// 旅の下書き（`DevelopTrips.startsPublic` は非公開）とは分ける。公開範囲は投稿の画面で変えられる
    static let startsPublic = true

    /// 本体が開く写真と、開かなかった数
    struct Plan: Equatable {
        var files: [String]
        /// 形が読めない、名前が危ない、同じ名前が2度出た
        var skippedUnreadable: Int
        /// 上限（`maxPhotos`）を超えた分
        var skippedOverLimit: Int
    }

    /// フォルダの中の名前として安全か。区切り（`/`）、`..`、頭の `.`、制御文字を通さない。
    /// 拡張が書いた名前でも、本体は置き場の外を指す名前を読まない
    static func isSafeFileName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 120, !name.hasPrefix("."), !name.contains("..") else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return name.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// 投稿の画面が読める形か（拡張子で見る。中身が壊れていれば本体が整えるときに外す）
    static func isReadableImage(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: ".") else { return false }
        return readableExtensions.contains(name[name.index(after: dot)...].lowercased())
    }

    /// 並びから、開く写真を決める。共有された順のまま、読めないものを外してから上限で切る
    static func plan(_ manifest: Manifest) -> Plan {
        var seen = Set<String>()
        var readable: [String] = []
        var unreadable = 0
        for name in manifest.files {
            guard isSafeFileName(name), isReadableImage(name), seen.insert(name).inserted else {
                unreadable += 1
                continue
            }
            readable.append(name)
        }
        let kept = Array(readable.prefix(maxPhotos))
        return Plan(files: kept, skippedUnreadable: unreadable, skippedOverLimit: readable.count - kept.count)
    }

    /// 読まずに消す受け渡しか（古い、先の日付、版が違う）
    static func isStale(_ manifest: Manifest, now: Date) -> Bool {
        manifest.version != currentVersion
            || now.timeIntervalSince(manifest.createdAt) > maxAge
            || manifest.createdAt.timeIntervalSince(now) > futureSlack
    }

    /// 1回分のフォルダの名前（拡張が作る）。時刻を頭に置くので、名前の順が古い順になる
    static func batchName(createdAt: Date, id: UUID) -> String {
        let millis = Int64((createdAt.timeIntervalSince1970 * 1000).rounded())
        return "b-\(String(format: "%013lld", millis))-\(id.uuidString.lowercased())"
    }

    /// フォルダの名前から、作った時刻を読む（`batchName` の形でなければ nil）。
    /// 並びの無い書きかけの古さを見るのに使う（ファイルの日付は読まない。読むと App Store の申告が要る API になる）
    static func createdAt(batchName name: String) -> Date? {
        let parts = name.split(separator: "-", maxSplits: 2)
        guard parts.count == 3, parts[0] == "b", parts[1].count == 13, let millis = Int64(parts[1]) else { return nil }
        return Date(timeIntervalSince1970: Double(millis) / 1000)
    }

    /// 書きかけ（並びの無いフォルダ）を消してよいか。形の違う名前は消す（置き場はこのアプリの物だけ）
    static func isAbandoned(batchName name: String, now: Date) -> Bool {
        guard let made = createdAt(batchName: name) else { return true }
        return now.timeIntervalSince(made) > maxAge || made.timeIntervalSince(now) > futureSlack
    }

    /// 並びの読み書き（日付は ISO 8601。拡張と本体で同じ形にする）
    static func encode(_ manifest: Manifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(manifest)
    }

    static func decode(_ data: Data) -> Manifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Manifest.self, from: data)
    }
}
