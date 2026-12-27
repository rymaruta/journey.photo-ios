import Foundation
import UIKit

/// 下書きの写真を AI に見せてよいかを、押さなくてもこちらから1回だけ聞く係（2026-12-27 owner「下書きに入ってるのは
/// ユーザーが探すを押さなくても自動で裏で探して欲しい」）。
///
/// 許しは要る（審査 5.1.2(i)）ので、聞くのだけを自動にした。許したあとは `DraftPlaceFinder` が、前からの下書きも
/// これからの下書きも、何も押さずに探す。
///
/// - 聞くきっかけは、投稿を下書きに保存したときと、下書きの一覧を開いたとき。合わせて1人1回（覚えるのは `PhotoPlaceConsent`）
/// - 聞くのは、まだ答えていない人で、撮影地の見つかっていない写真（位置情報も撮影地も無い写真）が下書きにあるときだけ
/// - 圏外、送信中、ほかの画面や知らせが出ている間は出さない。待ち切れなければ出さず、1回にも数えない（次のきっかけでまた見る）
/// - UI テストでは、写真を送る口（`PhotoPlaceAI.send`）も裏の係も動かないので出ない
@MainActor
final class DraftPlaceOffer {

    static let shared = DraftPlaceOffer(consent: .shared, finder: .shared)

    /// 出してよいかを見る間（秒）と回数。合わせて約20秒で、あとから急に出さない
    static let tick: Double = 0.5
    static let ticks = 40

    /// 写真を送る口があるか
    var canSend: () -> Bool = { PhotoPlaceAI.shared.send != nil }
    /// 圏外か（起動のときに渡す）
    var isOffline: () -> Bool = { false }
    /// 知らせ（「下書きに保存しました」など）が出ているか（起動のときに渡す）
    var isToastShown: () -> Bool = { false }
    /// 画面が動いている、投稿を送っている、アプリが前面に無い
    var isBusy: () -> Bool = {
        ModalProbe.isTransitioning() || PostUploadCenter.shared.isBusy || StoryUploadCenter.shared.isBusy
            || UIApplication.shared.applicationState != .active
    }
    /// 上に重なっている画面の数
    var depth: () -> Int = { ModalProbe.depth() }
    /// 待つ口（試験は差し替える）
    var sleep: (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

    private let consent: PhotoPlaceConsent
    private let finder: DraftPlaceFinder
    private(set) var waiting: Task<Void, Never>?

    init(consent: PhotoPlaceConsent, finder: DraftPlaceFinder) {
        self.consent = consent
        self.finder = finder
    }

    /// 投稿を下書きに保存した。保存は待たせず、投稿の画面が閉じて知らせが消えてから聞く
    func draftSaved(_ id: String?) {
        guard waiting == nil, let id, let owner = consent.userId, wants(owner, in: [id]) else { return }
        waiting = Task { [weak self] in
            await self?.offer(to: owner, in: [id], over: 0)
            self?.waiting = nil
        }
    }

    /// 下書きの一覧を開いた（一覧を閉じれば、呼んだ側の Task ごと止まる）
    func listOpened() async {
        guard let owner = consent.userId, wants(owner, in: nil) else { return }
        await offer(to: owner, in: nil, over: nil)
    }

    private func wants(_ owner: String, in ids: [String]?) -> Bool {
        consent.userId == owner && consent.mayOffer && canSend() && !isOffline() && finder.hasPhotosForAI(of: owner, in: ids)
    }

    /// 画面が2回続けて落ち着いていたら聞く。`base` は、その上に出してよい画面の数（nil なら、いま開いている一覧の数）
    private func offer(to owner: String, in ids: [String]?, over base: Int?) async {
        var base = base
        var isCalm = false
        for _ in 0..<Self.ticks {
            await sleep(Self.tick)
            guard !Task.isCancelled, consent.userId == owner, consent.mayOffer else { return }
            let isFree = !isBusy() && !isToastShown()
            if isFree, base == nil { base = depth() }
            guard isFree, depth() == base else {
                isCalm = false
                continue
            }
            guard isCalm else {
                isCalm = true
                continue
            }
            // 待っている間に圏外になった、裏の係が見つけた、下書きが消えた
            guard wants(owner, in: ids) else { return }
            _ = await consent.request()
            return
        }
    }
}
