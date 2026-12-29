import SwiftUI

/// 旅に1つのひとことと、公開範囲（見直しの画面・2026-12-28）。
/// 書かなくてよい。話して入れたい人は、キーボードの音声入力で書ける（聞き取りのための許可を新しく求めない）
struct TripPostFields: View {

    let trip: LibraryTrip
    @Binding var form: TripPostForm
    /// 「親しい友達を選ぶ」
    let onFriends: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            JPTextField(TripAlbumDraft.wordPrompt(trip), text: Binding(
                get: { form.word },
                set: { form.word = PostLimits.limited(old: form.word, new: $0, limit: PostLimits.description) }), axis: .vertical)
                .lineLimit(1...4)
                .font(.subheadline)
                .accessibilityLabel(TripAlbumDraft.wordPrompt(trip))
                .accessibilityIdentifier("tripDraft.word")
                .padding(.vertical, 4)
                .jpFieldBox()
            PostVisibilityRow(published: form.published, audience: form.audience, title: L("見える人", "Who can see it")) { choice in
                form.published = choice.published
                if let audience = choice.audience { form.audience = audience }
            }
            .accessibilityIdentifier("tripDraft.visibility")
            // 選んだ人が0人だと誰にも見えないので、選ぶ口をすぐ下に出す（投稿の画面と同じ）
            if form.published, form.audience == .closeFriends {
                PostCloseFriendsRow(onOpen: onFriends)
            }
        }
    }
}

/// 旅の名前。押すと直せる（空にすると前の名前のまま）
struct TripNameButton: View {

    @Binding var name: String
    @State private var editing = false
    @State private var text = ""

    var body: some View {
        Button {
            text = name
            editing = true
        } label: {
            (Text(name + "\u{00A0}")
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.foreground)
                + Text(Image(systemName: "pencil"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityHint(L("旅の名前を直す", "Edit the trip name"))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("tripDraft.name")
        .alert(L("旅の名前", "Trip name"), isPresented: $editing) {
            TextField(L("旅の名前", "Trip name"), text: $text)
            Button(Labels.Common.save) {
                let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TripBookNames.maxLength))
                if !trimmed.isEmpty { name = trimmed }
            }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(L("\(TripBookNames.maxLength)字まで。この iPhone の旅の記録に出ます",
                   "Up to \(TripBookNames.maxLength) characters. Shown in your trips on this iPhone."))
        }
    }
}

/// 場所の分からない写真の組の1行。「たぶん 御釜の近く」と、その理由と、2つのボタン。
/// **押すまでは付けない**（違う場所を黙って公開しない）
struct TripLostPlaceRow: View {

    let group: TripReviewBoard.Lost
    let answer: TripShotPlace?
    let onAnswer: (TripShotPlace?) -> Void
    let onOther: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.foreground)
                if answer == nil {
                    Text(group.guess == nil ? TripAlbumDraft.noGuessReason : TripAlbumDraft.guessReason)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tripDraft.lost.line")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        }
    }

    private var title: String {
        if let answer { return answer.name }
        return group.guess.map { TripAlbumDraft.guessLine($0.name) } ?? TripAlbumDraft.noGuessLine
    }

    @ViewBuilder
    private var buttons: some View {
        if answer != nil {
            button(TripAlbumDraft.undoPlace, id: "tripDraft.lost.undo") { onAnswer(nil) }
        } else if let guess = group.guess {
            button(TripAlbumDraft.useThisPlace, id: "tripDraft.lost.use") { onAnswer(TripShotPlace(guess)) }
        }
        button(answer == nil && group.guess == nil ? TripAlbumDraft.choosePlace : TripAlbumDraft.otherPlace, id: "tripDraft.lost.other", action: onOther)
    }

    private func button(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).jpOutlineButton(.inline) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
    }
}
