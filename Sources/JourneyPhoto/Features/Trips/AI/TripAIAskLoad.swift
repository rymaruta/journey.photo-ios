import SwiftUI

/// 「自分で頼む」のシートが、観光スポットの索引を待つ間の覚え（2026-12-25 判断）。
///
/// 前は、索引を読めなかった・読み終わる前に「この内容で作る」を押すと、わけを言わずに行き先の列が開くだけで、
/// 「おまかせ」を選んで押し直しても同じ所に戻った（おまかせの行き先も索引から決めるため）。
///
/// - 押したことを覚え、読めたらそのまま作り始める（押し直させない）
/// - 読めなければ、わけと「もう一度」を出す。覚えは残すので、「もう一度」で読めても作り始める
/// - 待つ間に札や文を変えた・シートを閉じたら、覚えを消す（書いている途中で画面を替えない）
@MainActor
final class TripAIAskLoad: ObservableObject {

    @Published private(set) var isLoading = false
    /// 読めなかった。読み直している間も残す（帯が消えてまた出ないように）
    @Published private(set) var hasFailed = false
    /// 「この内容で作る」が押されて、読めるのを待っている
    @Published private(set) var isPressed = false

    /// 押したまま待っている（ボタンを「読み込んでいます」にして止める）
    var isWaiting: Bool { isLoading && isPressed }

    func press() { isPressed = true }

    /// 札や文を変えた・シートを閉じた
    func cancelPress() { if isPressed { isPressed = false } }

    /// 索引を読む。押してあれば、読めた索引を渡して `make` を呼ぶ。走っていれば重ねない（終わったときに今の覚えを見る）
    func load(_ fetch: @MainActor () async -> [OfficialSpot], make: @MainActor ([OfficialSpot]) -> Void) async {
        guard !isLoading else { return }
        isLoading = true
        let spots = await fetch()
        isLoading = false
        hasFailed = spots.isEmpty
        guard !spots.isEmpty, isPressed else { return }
        isPressed = false
        make(spots)
    }
}

enum TripAIAskLoadText {
    static var loading: String { L("行き先を読み込んでいます…", "Loading places…") }
    static var failed: String { L("行き先を読み込めませんでした", "Couldn't load places") }
}
