import SwiftUI

/// 会話の「＋」のトレイの状態（開いているか・開いている札・札ごとの読み込み・2026-12-11 札 #875）。
/// 会話の画面（`DMConversationView`）が大きくなりすぎたので、出し入れと読み込みをここに分けた。
/// 送る処理は会話の控え（`DMThreadLog`）と同じ所に要るので、会話の画面に残す。
///
/// 読み込みは口を渡して呼ぶ（画面からは環境の口を、試験からは見本を渡す）。
/// **読めた分は、読み直しに失敗しても出したまま**（「読み込めませんでした」で消さない）
@MainActor
final class DMAttachModel: ObservableObject {

    @Published private(set) var isOpen = false
    @Published var tab: DMAttach.Tab = .photo
    @Published private(set) var photos: DMAttach.Load<Photo> = .loading
    @Published private(set) var spots: DMAttach.Load<DMAttach.Spot> = .loading
    /// 開き終えた回数。会話はこれが増えたら最後の通まで送る（トレイが出て縮み終えた高さで送る）。
    ///
    /// 2026-12-11 判断（Mac run 2358 の 86m10 の絵、run 2372 の数: 開いたあと最後の通が y=744、トレイの上端が y=498）:
    /// 開くと同時に送ると、まだ縮む前の高さで送るので、縮んだ分だけ最後の通がトレイの下に隠れた。
    /// 会話の高さの変わり目（`onGeometryChange`）で送る形も外れた（run 2372）。動きが終わってから送る
    @Published private(set) var settledOpens = 0
    /// 送れる写真が無いときの訳（自分の写真が無い・全体に公開した写真が無い）
    @Published private(set) var photoEmpty: DMAttach.PhotoEmpty = .noPosts
    /// 読めた観光スポットの索引（「行きたい」が変わったら、読み直さずに一覧を作り直す・`rebuildSpots`）
    private var spotIndex: [OfficialSpot]?
    /// 今の一覧を作ったときの「行きたい」の鍵
    private var spotKeys: Set<String> = []
    /// 「視差効果を減らす」で開いたときの、次の描画を待つ処理（閉じた・開き直したら取り消す。試験のあとに残さない）
    private var settleTask: Task<Void, Never>?

    /// 開く・閉じる。開き終えたら `settledOpens` を進める。
    /// 「視差効果を減らす」では動かさず、**次の描画のあとに**進める（動きが無いと終わりの合図が描画より先に来て、
    /// 縮む前の高さで送ることになる）
    func setOpen(_ open: Bool, reduceMotion: Bool) {
        guard open != isOpen else { return }
        settleTask?.cancel()
        settleTask = nil
        if reduceMotion {
            isOpen = open
            guard open else { return }
            settleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: DMAttachMotion.reducedMotionSettle)
                guard let self, !Task.isCancelled, self.isOpen else { return }
                self.settledOpens += 1
            }
            return
        }
        withAnimation(DMAttachMotion.animation(reduceMotion: false)) {
            isOpen = open
        } completion: { [weak self] in
            guard let self, open, self.isOpen else { return }
            self.settledOpens += 1
        }
    }

    /// 自分の写真を読む。`fetch` は読めなければ nil。`force` は「もう一度」（読めた分があっても読み直す）。
    /// 並べるのは `me` の写真だけ（`DMAttach.photos`）
    func loadPhotos(force: Bool = false, me: String?, fetch: () async -> [Photo]?) async {
        // 送れる写真が0件のときは毎回読む（「写真を投稿する」で投稿して戻ったのに「まだありません」を残さない）
        guard force || photos.items?.isEmpty != false else { return }
        if photos.items == nil { photos = .loading }
        let fetched = await fetch()
        if let fetched {
            photoEmpty = DMAttach.photoEmpty(fetched, me: me)
            photos = .loaded(DMAttach.photos(fetched, me: me))
        } else if photos.items == nil {
            photos = .failed
        }
    }

    /// 「行きたい」が変わった（トレイを開いたまま外した・足した）: 読めた索引から一覧を作り直す。まだ読めていなければ何もしない
    func rebuildSpots(keys: Set<String>, siteBase: URL) {
        guard let spotIndex else { return }
        spotKeys = keys
        spots = .loaded(DMAttach.spots(keys: keys, index: spotIndex, siteBase: siteBase))
    }

    /// 行きたい場所を読む（観光スポットの索引と、自分の「行きたい」の鍵から）。`fetchIndex` は読めなければ nil。
    /// もう読めていて鍵だけ違うとき（観光スポットを探す画面で「行きたい」を押して戻った）は、読み直さずに作り直す
    func loadSpots(force: Bool = false, keys: Set<String>, siteBase: URL,
                   fetchIndex: () async -> [OfficialSpot]?) async {
        guard force || spots.items == nil else {
            if keys != spotKeys { rebuildSpots(keys: keys, siteBase: siteBase) }
            return
        }
        if spots.items == nil { spots = .loading }
        let index = await fetchIndex()
        if let index {
            spotIndex = index
            spotKeys = keys
            spots = .loaded(DMAttach.spots(keys: keys, index: index, siteBase: siteBase))
        } else if spots.items == nil {
            spots = .failed
        }
    }

    /// 札の中身を読む（札を開いた、会話に戻った、「もう一度」）。**読み直すかどうかはここだけで決める**（画面は呼ぶだけ）。
    /// 写真（0件のほか）と行きたい場所は、読めていれば読み直さない。旅行プランは毎回読む: 観光スポットの頁の「旅行プランに入れる」は
    /// 自分の一覧で作るので、読めているからと読まないと、作って戻っても「まだありません」のまま。
    /// 読めている一覧は、読む間も失敗しても出したまま（`TripPlansModel.load`）
    func load(_ tab: DMAttach.Tab, force: Bool = false, me: String?, wishKeys: Set<String>, plans: TripPlansModel,
              environment: AppEnvironment) async {
        switch tab {
        case .photo:
            await loadPhotos(force: force, me: me) { await ProfileImageFromPhoto.myPhotos(environment: environment) }
        case .wish:
            await loadSpots(force: force, keys: wishKeys, siteBase: AppConfig.siteBaseURL) {
                try? await environment.spots.fetchIndex()
            }
        case .plan:
            await plans.load(environment: environment)
        }
    }

    /// 旅行プランの札の中身（一覧の口は旅行プランを作る流れと同じ `TripPlansModel`）。読めた分があれば失敗でも出す
    nonisolated static func plans(status: TripPlansModel.Status, plans: [TripPlan], me: String?) -> DMAttach.Load<TripPlan> {
        let mine = DMAttach.plans(plans, me: me)
        switch status {
        case .loaded: return .loaded(mine)
        case .loading: return mine.isEmpty ? .loading : .loaded(mine)
        case .failed: return mine.isEmpty ? .failed : .loaded(mine)
        }
    }
}

/// トレイの出し入れの動き
enum DMAttachMotion {
    /// 出し入れの時間（模型の `transition: transform .25s ease`）
    static let duration = 0.25
    /// 「視差効果を減らす」で開いたとき、最後の通まで送るのを待つ時間（次の描画のあと。60Hz で3回分）
    static let reducedMotionSettle: Duration = .milliseconds(50)

    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: duration)
    }

    /// 開き終えたあと、最後の通まで送るときの動き。「視差効果を減らす」では動かさずに送る
    static func scrollAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }
}
