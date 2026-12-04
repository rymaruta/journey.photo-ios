import XCTest

/// 写真の許可の札（SpringBoard）に「すべて許可」で答える手順（投稿の入口 `CreateFlowLibraryTests` と
/// ストーリーの＋ `StoryLibraryFirstTests` で共通・2026-11-30 に2つの写しを1つにした）。
///
/// iOS の組み込みの写真選び（`PhotosPicker` の inline）は、アプリの中に「写真へのプライベートアクセス」の札
/// （ボタンは「OK」だけ）を出すことがある（run 1854）。SpringBoard の札ではないので、待っても許可の札が来ない。
///
/// 2026-11-30 判断（run 1966 の `testPostTabOpensLibraryFirst` の記録から）: プライベートアクセスの札は、
/// 許可の1行を押す**前**の確かめ（3 秒）では出ず、押した**後**に出ていた。許可の札（`kTCCServicePhotos-staged-alert`）は
/// その裏で待たされ、`springboard.alerts` では 10 秒たっても見えなかった。「OK」を押したところで許可の札が前に出て、
/// XCTest の既定の割り込みの扱いが「許可しない」（`kTCCServicePhotos-deny-button`）を押していた。
/// 許可が「しない」に決まるので、1行を押し直しても札は二度と出ず、「写真の許可の札に答えられない」で落ちた。
/// ストーリーの側（同じ回で緑）は、プライベートアクセスの札が出ない回だった。
///
/// そこで、**この手順の間だけ割り込みの見張りを置き、許可の札が操作を塞いだら「フルアクセスを許可」で答える**
/// （既定の「許可しない」より先に呼ばれる）。見張りが答えた回は、答えたものとして扱う
///
/// 2026-12-04 判断（札 #835・run 2154・2157・2161 の記録から）: 見張りは「OK」を押す途中の割り込みの確かめで呼ばれ、
/// 「Allow Full Access」を押して許可は決まっていた（`Confirmed successful handling`）。ところが許可が決まると
/// プライベートアクセスの札がそのまま消え、続きの「OK」の押しが「Failed to compute hit point … label: 'OK'」→
/// 「no matches found」で試験ごと落ちていた（3回とも同じ。「OK」が見つからなかったのではない）。
/// そこで「OK」の前に、画面の上の端（ステータスバー）を1回押して割り込みの確かめだけを先に起こす。見張りが答えたら、
/// 札は消えるので「OK」を押さない
extension JPUITestCase {

    /// 許可の札の「すべて許可」の言葉。シミュレータの言葉（英語・日本語）と iOS の版で違うので、知っている言葉を順に探す
    static let fullPhotoAccessLabels = ["フルアクセスを許可", "すべての写真へのアクセスを許可",
                                        "Allow Full Access", "Allow Access to All Photos"]

    /// 許可の1行（`allow`）を押した後に呼ぶ。許可の札に「すべて許可」で答えたら真。`note` は失敗の手がかりを残す口
    func allowFullPhotoAccess(_ app: XCUIApplication, allow: XCUIElement,
                              note: @MainActor (String, String) -> Void) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let byMonitor = PhotoAccessAnswered()
        let monitor = addUIInterruptionMonitor(withDescription: "写真の許可の札（すべて許可）") { alert in
            MainActor.assumeIsolated {
                guard let label = Self.fullPhotoAccessLabels.first(where: { alert.buttons[$0].exists }) else { return false }
                alert.buttons[label].firstMatch.tap()
                byMonitor.value = true
                return true
            }
        }
        defer { removeUIInterruptionMonitor(monitor) }
        var answered = false
        var retapped = false
        for _ in 0..<4 {
            let alert = springboard.alerts.firstMatch
            if alert.waitForExistence(timeout: answered || byMonitor.value ? 3 : 10) {
                guard let label = Self.fullPhotoAccessLabels.first(where: { alert.buttons[$0].exists }) else {
                    let seen = (0..<alert.buttons.count).map { alert.buttons.element(boundBy: $0).label }
                    note("許可の札の言葉", seen.joined(separator: " / "))
                    return false
                }
                // iOS 27 の許可の札はボタンが入れ子で同じ識別子を2つ持つ（`kTCCServicePhotos-allow-button`・run 1855）。1つに絞って押す
                alert.buttons[label].firstMatch.tap()
                answered = true
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            // 札がもう無い: 答え終えた（続きの確かめの札も無い）
            if answered || byMonitor.value { break }
            // 許可の札が来ない: アプリの中のプライベートアクセスの札が前にいる。閉じる
            // （閉じたときに裏の許可の札が前に出て「OK」を塞げば、上の見張りが「すべて許可」で答える）
            guard dismissPrivateAccessNotice(app, answered: byMonitor, note: note) else { break }
            if byMonitor.value { continue }
            // 閉じても許可の札が出なければ、1回だけ1行を押し直す
            guard !retapped, !springboard.alerts.firstMatch.waitForExistence(timeout: 3) else { continue }
            guard allow.waitForExistence(timeout: 3) else { break }
            retapped = true
            allow.tap()
        }
        if byMonitor.value { note("許可の札", "割り込みの見張りが「すべて許可」で答えた") }
        return answered || byMonitor.value
    }

    /// 組み込みの写真選びの「写真へのプライベートアクセス」（英語は Private Access to Photos）の札を「OK」で閉じる。
    /// 札はアプリの中（SpringBoard ではない）に出る。出ていなければ何もしない。
    /// `answered` は `allowFullPhotoAccess` の見張りの印。渡されたら、「OK」の前に割り込みの確かめを先に起こし、
    /// 見張りが許可の札に答えたら（札は消えるので）「OK」を押さずに真を返す
    @discardableResult
    func dismissPrivateAccessNotice(_ app: XCUIApplication, answered: PhotoAccessAnswered? = nil,
                                    note: @MainActor (String, String) -> Void) -> Bool {
        let title = NSPredicate(format: "label CONTAINS %@ OR label CONTAINS[c] %@", "プライベートアクセス", "Private Access")
        let notice = app.descendants(matching: .any).matching(title).firstMatch
        guard notice.waitForExistence(timeout: 3) else { return false }
        if let answered {
            // 上の端（ステータスバー）は押しても札にも一覧にも当たらない。押す前の割り込みの確かめで、
            // 裏の許可の札（`kTCCServicePhotos-staged-alert`）があれば見張りが「すべて許可」で答える
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
            if answered.value {
                note("プライベートアクセスの札", "OK の前に見張りが許可の札に答えた（札は許可で消える）")
                return true
            }
        }
        let ok = app.buttons["OK"].firstMatch
        guard ok.waitForExistence(timeout: 2) else {
            note("プライベートアクセスの札", "OK が見つからない: \(notice.label)")
            return false
        }
        ok.tap()
        Thread.sleep(forTimeInterval: 1)
        return true
    }
}

/// 割り込みの見張りが答えたかの印（見張りの閉包と試験の本文で分け合う。どちらもメインアクタの上）
@MainActor
final class PhotoAccessAnswered {
    var value = false
}
