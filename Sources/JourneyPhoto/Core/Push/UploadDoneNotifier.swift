import Foundation
import UserNotifications

/// 投稿が裏で上がり終えたときの知らせ（案4・2026-12-11・板 P120Upload の「終わった」）。
///
/// - **アプリを離れている間に上がり終えたときだけ**鳴らす（画面を見ている人には要らない）
/// - **許可を新しく求めない。** 端末の通知の許可があるときだけ（すれちがいの知らせ `PassBundleNotifier` と同じ）。
///   許可が無ければ OS が出さないだけ
/// - 中身は自分の投稿の撮影地と枚数だけ（ロック画面に出るため、題や説明は書かない）
/// - 押すと、2枚以上ならマイページの本棚、1枚ならマイページの投稿、日常なら日常を開く（`AppDelegate`）
enum UploadDoneNotifier {

    /// 知らせの種類（`AppDelegate` が押した先を分ける）
    static let kind = "upload.done"
    static let identifier = "upload.done"
    /// 途中で止まった知らせの種類（押すとホーム。上の自分の輪から送り直せる・2026-12-21）
    static let stoppedKind = "upload.stopped"
    static let stoppedIdentifier = "upload.stopped"

    /// 「京都の旅 42枚を載せました」。撮影地が無ければ「42枚を載せました」、1枚なら「京都の写真を載せました」
    static func title(place rawPlace: String, count: Int) -> String {
        let place = LocationMatch.display(rawPlace)
        if count <= 1 {
            return place.isEmpty ? L("写真を載せました", "Your photo is posted")
                                 : L("\(place)の写真を載せました", "Your photo of \(place) is posted")
        }
        let photos = Plural.count(count, "photo")
        return place.isEmpty ? L("\(count)枚を載せました", "Posted \(photos)")
                             : L("\(place)の旅 \(count)枚を載せました", "Posted \(photos) from \(place)")
    }

    /// いちばん多い撮影地（同じ数なら先に出たもの）。無ければ空
    static func mainPlace(_ places: [String]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for raw in places {
            let place = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !place.isEmpty else { continue }
            if counts[place] == nil { order.append(place) }
            counts[place, default: 0] += 1
        }
        var best = ""
        for place in order where (counts[place] ?? 0) > (counts[best] ?? 0) { best = place }
        return best
    }

    /// 押した先の説明
    static func body(count: Int, daily: Bool = false) -> String {
        count >= 2 && !daily ? L("押すと本棚が開きます", "Tap to open your trips")
                   : L("押すとマイページが開きます", "Tap to open your page")
    }

    /// 押したときに開くマイページの札
    static func tab(_ userInfo: [AnyHashable: Any]) -> ProfileTab? {
        guard userInfo["kind"] as? String == kind else { return nil }
        if userInfo["daily"] as? Bool == true { return .daily }
        return (userInfo["count"] as? Int ?? 0) >= 2 ? .trips : .posts
    }

    /// 「5枚のうち2枚で止まりました」。1枚も送れていなければ「投稿を送れませんでした」
    static func stoppedTitle(done: Int, total: Int) -> String {
        done > 0 ? L("\(total)枚のうち\(done)枚で止まりました", "Stopped after \(done) of \(total) photos")
                 : L("投稿を送れませんでした", "Your post couldn't be sent")
    }

    static var stoppedBody: String {
        L("通信が届きませんでした。押すと、残りを続きから送れます", "The connection dropped. Tap to send the rest.")
    }

    /// 裏で上がり終えたら鳴らす。前面に居るときは何もしない
    static func notify(place: String, count: Int, daily: Bool, inBackground: Bool) async {
        guard count > 0 else { return }
        await clearStopped()
        await post(identifier, title: title(place: place, count: count), body: body(count: count, daily: daily),
                   userInfo: ["kind": kind, "count": count, "daily": daily], inBackground: inBackground)
    }

    /// 裏で送っている途中に通信が切れて止まったら鳴らす（2026-12-21）
    static func notifyStopped(done: Int, total: Int, inBackground: Bool) async {
        await post(stoppedIdentifier, title: stoppedTitle(done: done, total: total), body: stoppedBody,
                   userInfo: ["kind": stoppedKind], inBackground: inBackground)
    }

    /// 出ている「止まりました」を消す（送り始めた・上がり終えた）。残すと、もう済んだ投稿を「残りを送れます」と言い続ける。
    /// **通知の窓口は主スレッドの外で呼ぶ**（`PushCenter.setBadge` の注記・#647）
    static func clearStopped() async {
        guard !PendingNotificationRemoval.disabled else { return }
        await Task.detached(priority: .utility) {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [stoppedIdentifier])
        }.value
    }

    /// 知らせを1つ出す（同じ枠の前の知らせは入れ替わる）
    private static func post(_ identifier: String, title: String, body: String, userInfo: [String: Any], inBackground: Bool) async {
        guard inBackground, !PendingNotificationRemoval.disabled else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = userInfo
        do {
            try await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
        } catch {
            DevLog.print("[upload] 上がった知らせを出せませんでした: \(error)")
        }
    }
}
