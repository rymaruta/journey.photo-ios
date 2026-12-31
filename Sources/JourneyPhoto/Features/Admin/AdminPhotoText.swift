import Foundation

/// 管理画面の写真まわりの文（試験で確かめる）
enum AdminPhotoText {
    static func title(_ photo: Photo) -> String {
        let title = photo.displayTitle
        return title.isEmpty ? L("題のない写真", "Untitled photo") : title
    }

    /// 投稿した人の名前。ID は出さない
    static func author(_ photo: Photo) -> String {
        let name = (photo.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? L("名前なし", "No name") : name
    }

    /// その人の初めての投稿の印（1枚の画面で、名前の横に出す）
    static var firstPost: String { L("初めての投稿", "First post") }
    static var readMore: String { L("続きを読む", "Read more") }

    /// 説明（段落は改行でつなぐ）。無ければ nil
    static func description(_ photo: Photo) -> String? {
        let text = photo.paragraphs.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// タグの一行（写真の詳細の札と同じ字「#夕焼け」・同じ字のタグは1つ）。無ければ nil
    static func tags(_ photo: Photo) -> String? {
        let tags = TagInput.uniqueChips(photo.tags ?? []).map(TagInput.chipText)
        return tags.isEmpty ? nil : tags.joined(separator: "  ")
    }

    /// 写真の目印（大事な順）。色だけでなく言葉で出す。一覧の右の札は先頭の1つ、読み上げは全部。
    /// 1枚の画面は、状態の一行（`stateLine`）と同じことを言う印を外す（`omitsState`）
    static func marks(_ row: AdminPhotoRow, _ context: AdminFilterContext, omitsState: Bool = false) -> [String] {
        var marks: [String] = []
        if context.broken.contains(row.id) { marks.append(L("画像が読めません", "Image can't load")) }
        if context.review.isPending(row) { marks.append(L("確認待ち", "To review")) }
        if row.isStaleDraft(now: context.now) {
            marks.append(L("古い下書き", "Old draft"))
        } else if !row.published, !omitsState {
            marks.append(row.hiddenByAdmin ? L("運営が非公開", "Hidden by us")
                                           : L("本人が非公開か下書き", "Private or draft"))
        }
        if row.featured, !omitsState { marks.append(L("おすすめ", "Featured")) }
        return marks
    }

    /// 1枚の画面の「いまの状態」の一行
    static func stateLine(_ row: AdminPhotoRow) -> String {
        if !row.published {
            return row.hiddenByAdmin ? L("運営が非公開にしました", "Hidden by us")
                                     : L("本人が非公開にしたか、下書きです", "Made private by the owner, or a draft")
        }
        return row.featured ? L("公開、おすすめに出しています", "Public, featured") : L("公開", "Public")
    }

    /// おすすめにした日の一行（おすすめに出している写真だけ）。付けた日が無い写真（2026-12-16 より前の印）は、無いと言う。
    /// 例「おすすめにした日 12月16日（2日前）」。日は端末の暦で書く
    static func featuredLine(_ row: AdminPhotoRow, now: Date, calendar: Calendar = .current) -> String? {
        guard row.featured else { return nil }
        guard let date = row.featuredDate else {
            return L("おすすめにした日は記録がありません", "No record of when it was featured")
        }
        let day = AdminTrendText.dayText(date, calendar: calendar)
        // 1週間以内だけ「昨日」「2日前」を添える（それより前は日付と同じ字になる）
        let ago = now.timeIntervalSince(date) < 7 * 86_400 ? RelativeTime.ago(date, now: now, calendar: calendar) : nil
        let base = L("おすすめにした日 \(day)", "Featured on \(day)")
        guard let ago else { return base }
        return "\(base)（\(ago)）"
    }

    /// 一覧の1行の読み上げ（題、投稿した人、時刻、目印を続けて）
    static func rowLabel(_ row: AdminPhotoRow, _ context: AdminFilterContext) -> String {
        ([title(row.photo), author(row.photo), RelativeTime.ago(row.photo.createdAt, now: context.now)]
            .compactMap { $0 } + marks(row, context)).joined(separator: "、")
    }

    static var republishTitle: String { L("この写真を公開に戻しますか？", "Publish this photo again?") }
    /// 印の無い写真は、本人が隠した物かもしれないと先に言う（公開に戻したあとの「元に戻す」は出さない）
    static func republishMessage(_ row: AdminPhotoRow) -> String {
        row.mayBeHiddenByOwner
            ? L("投稿した人が自分で非公開にした写真かもしれません。公開に戻すと、みんなに見えるようになります。",
                "The owner may have made it private themselves. Everyone will be able to see it.")
            : L("みんなに見えるようになります。", "Everyone will be able to see it.")
    }
    /// 印の無い非公開の写真に、運営の印だけを付ける（「…」の中）
    static var hideByOperator: String { L("運営の非公開にする", "Keep hidden by us") }
    static var hiddenByOperator: String {
        L("運営の非公開にしました。投稿した人は公開に戻せません", "Hidden by us. The owner can't publish it.")
    }
    static func bulkHideTitle(_ count: Int) -> String {
        L("\(count)枚を非公開にしますか？", "Make \(Plural.count(count, "photo")) private?")
    }
    static var bulkHideMessage: String { L("あとから8秒は戻せます。", "You can undo for 8 seconds.") }
}
