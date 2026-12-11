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

    /// 開く・閉じる。「視差効果を減らす」では動かさない（`DMAttachMotion.animation`）。開き終えたら `settledOpens` を進める
    func setOpen(_ open: Bool, reduceMotion: Bool) {
        guard open != isOpen else { return }
        withAnimation(DMAttachMotion.animation(reduceMotion: reduceMotion)) {
            isOpen = open
        } completion: { [weak self] in
            guard let self, open, self.isOpen else { return }
            self.settledOpens += 1
        }
    }

    /// 自分の写真を読む。`fetch` は読めなければ nil。`force` は「もう一度」（読めた分があっても読み直す）
    func loadPhotos(force: Bool = false, fetch: () async -> [Photo]?) async {
        guard force || photos.items == nil else { return }
        if photos.items == nil { photos = .loading }
        let mine = await fetch()
        if let mine {
            photos = .loaded(DMAttach.photos(mine))
        } else if photos.items == nil {
            photos = .failed
        }
    }

    /// 行きたい場所を読む（観光スポットの索引と、自分の「行きたい」の鍵から）。`fetchIndex` は読めなければ nil
    func loadSpots(force: Bool = false, keys: Set<String>, siteBase: URL,
                   fetchIndex: () async -> [OfficialSpot]?) async {
        guard force || spots.items == nil else { return }
        if spots.items == nil { spots = .loading }
        let index = await fetchIndex()
        if let index {
            spots = .loaded(DMAttach.spots(keys: keys, index: index, siteBase: siteBase))
        } else if spots.items == nil {
            spots = .failed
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

    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: duration)
    }
}
