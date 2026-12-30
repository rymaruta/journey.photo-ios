import Foundation

/// 投稿の細かい欄の始まりの値（公開範囲とカテゴリ・2026-12-30）。入れた物はどれも画面に出て、本人が変えたら二度と入れ直さない
struct UploadStart {

    /// この画面の公開範囲の始まり。書きかけかどうかは、これと比べる（`UploadViewModel.hasDraft`）
    var audience: Audience = .everyone
    /// 前に選んだ公開範囲をもう入れたか（`onAppear` は戻るたびに来る）
    var appliedAudience = false
    /// 公開範囲の値がもう決まっている（本人が選んだ、下書きから戻した）。始まりの値を入れない
    var audienceDecided = false
    /// 本人がこの画面で公開範囲を選んだ。送るときに覚える
    var pickedAudience = false

    /// 写真から入れたカテゴリ（入れていなければ空）
    var category = ""
    /// `category` を決めたときに見た写真
    var categoryPhotos: Set<UUID> = []
    /// カテゴリを本人が触った、下書きから戻した。写真から入れない
    var categoryDecided = false
    /// 一部がもう上がった投稿の、残った写真。並んでいる間はカテゴリを変えない（1つの投稿の中で割れる）
    var leftovers: Set<UUID> = []
}

extension UploadViewModel {

    // MARK: 公開範囲

    /// 前に選んだ公開範囲を使う投稿か。旅の写真、テーマ、グループの写真から開いた投稿は、今までの始まり方のまま
    private var usesOwnAudience: Bool {
        !fromTripImport && tripPlan == nil && initialTag == nil && presetAlbum == nil && !startsPrivate
    }

    /// この投稿の公開範囲の始まり
    var startingAudience: Audience { usesOwnAudience ? start.audience : .everyone }

    /// 前に選んだ公開範囲で始める（画面を開いたとき、ログインしている人が分かったとき）。一度だけ。
    ///
    /// 🔴 **今より広くすることは無い。** 入れるのは、まだ「全体に公開」のままで、本人が選んでいないときだけ
    func startAudience() {
        guard !start.appliedAudience else { return }
        useStartAudience()
    }

    /// 旅の下書きをやめて別の写真を選んだ。前に選んだ公開範囲で始め直す
    func restartAudience() {
        useStartAudience()
        // 持ち主が分からなくなっていたら、前の始まりのまま（広くしない）
        narrowToStartAudience()
    }

    private func useStartAudience() {
        guard let owner = draftOwner, usesOwnAudience, !visibilityLocked, !isWorking else { return }
        start.appliedAudience = true
        start.audience = audiencePreference.audience(userId: owner)
        narrowToStartAudience()
    }

    /// 始まりの公開範囲に戻す。広くはしない（`startAudience` の注記）
    private func narrowToStartAudience() {
        guard !start.audienceDecided, published, audience == .everyone else { return }
        audience = start.audience
    }

    /// 送り始めるとき。ここから先は、始まりの値を入れ直さない
    func settleStart() {
        rememberAudience()
        // 送れずに投稿の画面で開き直しても、見て送った範囲を前の投稿の範囲に替えない
        start.appliedAudience = true
        // 足した写真をまだ見ていないカテゴリは送らない（前の写真だけで決めた物）
        guard mayFillCategory, !start.categoryPhotos.isSuperset(of: items.map(\.id)) else { return }
        start.category = ""
        if !category.isEmpty { category = "" }
    }

    /// 本人が選んで投稿した公開範囲を覚える（送り始めるとき）。「非公開」と、始まり方の違う投稿では覚えない
    private func rememberAudience() {
        guard start.pickedAudience, published, usesOwnAudience else { return }
        audiencePreference.set(audience, userId: draftOwner)
    }

    /// 投稿し終えた画面を、次の投稿の始まりに戻す
    func restartFields() {
        start.audienceDecided = false
        start.pickedAudience = false
        // 持ち主が分からなくなっていたら、前の始まりのまま（広くしない）
        if usesOwnAudience, let draftOwner { start.audience = audiencePreference.audience(userId: draftOwner) }
        audience = startingAudience
        start.category = ""
        start.categoryPhotos = []
        start.categoryDecided = false
        start.leftovers = []
        category = ""
    }

    // MARK: カテゴリ

    /// カテゴリの欄からの書き込み。本人が変えたら、写真からはもう入れない
    func chooseCategory(_ value: String) {
        guard value != category else { return }
        start.categoryDecided = true
        category = value
    }

    /// 写真からカテゴリを選び直す鍵（画面の `.task(id:)` が見る）。写真を読み込んでいる間は待つ
    var categoryKey: [UUID]? { isLoadingPicked || isWorking ? nil : items.map(\.id) }

    /// 写真の分類からカテゴリを1つ入れる（`PhotoCategoryPick`）。全部の写真が同じ種類のときだけで、決まらなければ空のまま。
    /// 1枚ずつ裏で読み、決まらないと分かった所でやめる
    func fillCategory() async {
        guard let key = categoryKey, mayFillCategory else { return }
        var picked: String?
        for item in items {
            let found = PhotoCategoryPick.category(await photoReading(for: item))
            guard !Task.isCancelled else { return }
            guard let found, picked == nil || picked == found else {
                picked = nil
                break
            }
            picked = found
        }
        // 読んでいる間に、写真が変わった、送り始めた、本人が選んだ
        guard categoryKey == key, mayFillCategory else { return }
        start.categoryPhotos = Set(key)
        start.category = picked ?? ""
        if category != start.category { category = start.category }
    }

    /// 一部がもう上がった、届いたか分からない投稿は、残りの写真で選び直さない
    private var mayFillCategory: Bool {
        !start.categoryDecided && category == start.category && !visibilityLocked
            && !items.contains { start.leftovers.contains($0.id) }
    }
}
