import SwiftUI
import PhotosUI
// 差し替えた画像を見本に出す（UIImage・SwiftUI / PhotosUI から見えることに頼らない）
import UIKit

/// 自分の写真を直す（題・説明・撮影地・タグ・撮影日・公開）。
///
/// 2026-10-11（板 EditPhoto・owner「おすすめで」）:
///  - **保存は右上**（ナビの右・真鍮の字＝投稿画面の「投稿する」と同じ文字の合図）。板には下の保存ボタンが
///    無いので、下のボタンは外した（同じ操作を2つ置かない。保存の途中は右上が輪に替わる）
///  - 題・説明・撮影地・撮影日は**欄の上に小さな名前**（板の 12pt・白72%・`JPField` と同じ形）。
///    以前は欄の中の見本の字だけで、打ち始めると何の欄か分からなくなった
///  - 撮影日は**端末の日付ピッカー**（日付だけ・空にもできる）。以前は「YYYY-MM-DD」を手で打たせていた。
///    選べるのは 1990-01-01 から今日まで（`EditDay.pickerRange`・サーバーの決まり）
struct EditPhotoView: View {

    let photo: Photo
    /// 「投稿として残す」から開いた（2026-12-21・最高の案 43b）。ストーリーから作ったばかりの非公開の写真を、
    /// **公開を選んだ状態**で開き、題と右上を投稿の言葉にする（`StoryPhotoLink.editorTitle`）。
    /// 公開するかはこの画面で本人が決める（非公開を選んで保存すれば、そのまま残る）
    let posting: Bool
    /// 保存できた写真の id を呼び手へ渡す（詳細が、直した写真を全部引き直す・2026-12-21）
    let onSaved: ([String]) -> Void

    @EnvironmentObject private var environment: AppEnvironment
    /// 非公開にした・公開に戻した写真を、公開一覧から落とす／戻す（`hideGone`）
    @EnvironmentObject private var hidden: ModerationStore
    /// 「撮影地の位置を付ける」の持ち主（2026-10-18・差し替えで写真の位置を書くか）
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var caption: String
    @State private var location: String
    /// 候補から選んだときに入る座標。**選んだ回だけ送る**
    @State private var pickedCoords: Photo.Coords?
    @State private var tagsText: String
    @State private var category: String
    @State private var date: String
    @State private var published: Bool
    /// 公開範囲。**既にある値から始める**——分からない値のときは
    /// 触らせない（`audienceKnown` が false のとき、選べるのは公開と非公開だけ・`PostVisibilityChoice.all`）。
    /// 知らない値に上書きさせると、サーバーが選択肢を増やした直後に
    /// 古いアプリが**意図しない範囲へ広げる**。
    @State private var audience: Audience
    private let audienceKnown: Bool
    /// 運営が非公開にした写真（2026-12-30）。公開範囲を選ばせない。印を知らずに送って断られた回にも立てる（`stopSaving`）
    @State private var hiddenByOperator: Bool
    /// 開いたときの範囲（知らない値なら nil）。変えたときだけ送るために覚える
    private let openedAudience: Audience?
    @State private var isSaving = false
    @State private var message: String?
    /// 直近の知らせが「できた」か。**成功を赤で出さない**
    @State private var messageIsError = true
    /// 保存に失敗した知らせ（`alert` で出す）。2026-10-11 判断: 保存は右上なので、フォームの下の
    /// 知らせの節に書くと画面に見えず「押しても何も起きない」に見えた。「保存して閉じる」の経路も同じ
    @State private var saveError: String?
    /// 写真そのものの差し替え（Web の `/user/edit` と同じ操作）
    @State private var replaceItem: PhotosPickerItem?
    @State private var isReplacing = false
    /// 差し替える写真を読んでいる最中（iCloud から落とすこともある・`PickedPhoto`）。**この間は閉じられる**
    @State private var isReadingPick = false
    /// 差し替える写真を読む仕事。閉じたら取り消し、遅れて届いた写真を送らない
    @State private var pickLoad: Task<Void, Never>?
    /// 差し替えを実際に送っている間（`isReplacing` のうち、整え終えたあと）。この間だけは取り消さない
    @State private var isSendingPick = false
    /// この画面で差し替えた画像（送った本体から作る）。**見本はこちらを出す**（`EditPreview`）
    @State private var replacedPreview: Image?
    /// 未保存の変更があるときの「閉じる」・下へ払うの確認（`unsavedCloseGuard`）
    @State private var showLeaveConfirm = false
    /// 色を編集し直す元（公開中の画像）を読んでいる最中（`PhotoRecolor`）
    @State private var isLoadingRecolor = false
    /// 色を編集し直す元を読む仕事。**閉じたら取り消す**（読み込み中も「閉じる」で抜けられる）
    @State private var recolorLoad: Task<Void, Never>?
    /// 色の編集画面を開いている元の画像と、始めるレシピ（全画面・`PhotoEditView`）
    @State private var recolorSource: RecolorSource?
    /// 差し替えに失敗した・止まった回の、元の画像と最後の調整内容（「もう一度」で開き直す）
    @State private var recolorRetry: PhotoRecolor.Retry?
    /// この画面で差し替えた本体。**続けて色を編集するときはこちらを元にする**
    /// （`photo.src` は開いたときの前の画像のまま）
    @State private var replacedData: Data?
    /// 「この写真を見て撮影」の元の写真を外す（保存で `inspiredBy: null`・2026-10-14）。付け直しはここでは無い
    @State private var removeInspired = false
    /// 付いている元の写真の小さな絵（開いてから読む。読めなければ印のまま）
    @State private var inspiredThumbURL: URL?
    /// 付けた曲（付ける・替える・外すは保存で効く・2026-12-21。前は投稿のときにしか付けられなかった）
    @State private var song: Photo.Song?
    @State private var showSongPicker = false
    /// カテゴリと親しい友達を選ぶ画面。**先へ進まず、上にシートで重ねる**: 同じシートの中で先へ進むと、奥に回ったこの画面の
    /// 確かめ（`unsavedCloseGuard`）が下へ払ったときに出せず、直した欄を失うか、黙って跳ね返るだけになる。
    /// 重ねたシートなら、払ってもそれだけが閉じてこの画面へ戻り、直した欄は残る
    @State private var openSheet: EditPhotoSheet?
    /// 同じ投稿のほかの写真（2026-12-21・`PostMates`）。まとめて出した投稿だけ読む
    @State private var mates: PostMates
    /// この画面で並べ替えた、同じ投稿の写真
    @State private var arrangedPost: [Photo]?
    /// 「この投稿の N 枚すべてに反映」。題と説明が全部の写真で同じなら入れて始める（`startsApplyingToPost`）
    @State private var appliesToPost: Bool
    /// 途中で止まった保存。残りだけを続けられる
    @State private var stopped: StoppedSave?
    @State private var showStopped = false

    /// 同じ投稿のほかの写真の、読めた・読めないの段
    enum PostMates: Equatable {
        /// 1枚だけの投稿（切り替えを出さない）
        case none
        case loading
        /// この写真を除いた、投稿の順の写真
        case ready([Photo])
        case failed
    }

    private struct StoppedSave {
        let jobs: [EditPhotoChanges.Job]
        let total: Int
        let reason: String
        var done: Int { total - jobs.count }
    }

    /// - Parameter post: 同じ投稿の写真（この写真を含む・自分の一覧から引いたもの）。まだ読めていなければ nil
    ///   （まとめて出した投稿なら、この画面が読む）
    init(photo: Photo, posting: Bool = false, post: [Photo]? = nil,
         onSaved: @escaping ([String]) -> Void = { _ in }) {
        self.photo = photo
        self.posting = posting && !photo.isHiddenByAdmin
        self.onSaved = onSaved
        let mates = Self.mates(of: photo, in: post)
        _mates = State(initialValue: mates)
        _appliesToPost = State(initialValue: EditPhotoChanges.startsApplyingToPost(photo, others: Self.photos(mates)))
        // 開いたときの欄は `EditPhotoChanges.Fields(opening:)`（閉じるときの「変えたか」と同じ起点）。
        // 投稿の形は公開だけ選んで開く（`EditPhotoChanges.Fields(opening:posting:)`）
        let opened = EditPhotoChanges.Fields(opening: photo, posting: posting)
        _title = State(initialValue: opened.title)
        _caption = State(initialValue: opened.caption)
        _location = State(initialValue: opened.location)
        _tagsText = State(initialValue: opened.tagsText)
        _category = State(initialValue: opened.category)
        _date = State(initialValue: opened.date)
        _published = State(initialValue: opened.published)
        _audience = State(initialValue: opened.audience)
        _song = State(initialValue: opened.song)
        _hiddenByOperator = State(initialValue: opened.hiddenByOperator)
        let known = EditPhotoChanges.openedAudience(photo)
        audienceKnown = known != nil
        openedAudience = known
    }

    /// 開いたときの段。束ねていない写真は読まない
    private static func mates(of photo: Photo, in post: [Photo]?) -> PostMates {
        guard PhotoGroups.isGrouped(photo) else { return .none }
        guard let post else { return .loading }
        let others = PhotoGroups.siblings(of: photo, in: post).filter { $0.id != photo.id }
        return others.isEmpty ? .none : .ready(others)
    }

    private static func photos(_ mates: PostMates) -> [Photo] {
        if case .ready(let others) = mates { return others }
        return []
    }

    /// 保存で一緒に直す写真（切り替えが入っているときだけ）
    private var others: [Photo] { appliesToPost ? Self.photos(mates) : [] }

    /// **`editor` の鎖に足さない**: 長い鎖に足すと Xcode の型検査が時間内に終わらないことがある
    var body: some View {
        editor
            .viewTypeBoundary()
            .task { await loadMates() }
            .sheet(isPresented: $showSongPicker) {
                // 包まないと見出し・閉じる・検索欄が出ない（投稿の画面と同じ）
                NavigationStack {
                    SongPickerView { picked in song = picked }
                }
            }
            .sheet(item: $openSheet) { sheet in
                NavigationStack { sheetPage(sheet).viewTypeBoundary() }
            }
            // 途中で止まった保存（2026-12-21）。終わった分はそのまま、残りだけを続ける。
            // **直した内容をこの画面で書き換えさせない**（続きが前の分と食い違うため、選べるのは続けるか閉じるかだけ）
            .alert(stopped.map { PostBatch.editStoppedTitle(done: $0.done, total: $0.total) } ?? "",
                   isPresented: $showStopped, presenting: stopped) { stop in
                Button(PostBatch.retryRest) { Task { await send(stop.jobs, total: stop.total) } }
                Button(Labels.Common.close, role: .cancel) { dismiss() }
            } message: { stop in
                Text(PostBatch.editStoppedMessage(left: stop.jobs.count, reason: stop.reason))
            }
    }

    @ViewBuilder
    private func sheetPage(_ sheet: EditPhotoSheet) -> some View {
        switch sheet {
        case .category:
            PostCategoryPage(category: $category)
                .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton() } }
        case .closeFriends:
            CloseFriendsView(inSheet: true)
        case .order:
            PhotoArrangeView(arrange: PhotoArrange(post: arrangedPost
                                ?? PhotoGroups.siblings(of: photo, in: [photo] + Self.photos(mates)))) { saved in
                arrangedPost = saved
                onSaved(saved.map(\.id))
            }
        }
    }

    private var editor: some View {
        form
        .viewTypeBoundary()
        .webScreen()
        .navigationTitle(StoryPhotoLink.editorTitle(posting: posting))
        .navigationBarTitleDisplayMode(.inline)
        // 🔴 **直した欄を黙って捨てさせない**（バグ探し 2026-10-03）。以前は保存・差し替えの
        // 最中しか止めず、題や撮影地を直したあと下へ払う・「閉じる」で確かめもなく消えた。
        // 変更がある間は払っても閉じず、「閉じる」で確かめる（ストーリー作成と同じ `unsavedCloseGuard`）。
        // 保存・差し替えの最中は払っても閉じない（`.wait`）
        // 投稿の形で公開を入れたまま閉じるときは、投稿の言葉で聞く（`EditPhotoChanges.closeWording`）
        .unsavedCloseGuard(leave, isPresented: $showLeaveConfirm,
                           title: closeWording.title,
                           // 説明が上限を超えている間は出さない（保存と同じ関所・`canSaveAndClose`）。
                           // 保存・差し替えの最中は `.wait` で確認そのものが出ない
                           canSave: EditPhotoChanges.canSaveAndClose(photo: photo, fields: fields),
                           saveTitle: closeWording.save,
                           discardTitle: closeWording.discard,
                           message: closeWording.message,
                           // 保存は成功したときだけ閉じる（失敗なら開いたまま知らせを出す・`save`）
                           onSave: { Task { await save() } },
                           onDiscard: {
                               cancelReading()
                               dismiss()
                           })
        // 保存の失敗は画面のどこにいても見える形で（`saveError` の注記・`ProfileEditView` と同じ形）
        .alert(L("保存できませんでした", "Couldn't save"),
               isPresented: Binding(get: { saveError != nil },
                                    set: { if !$0 { saveError = nil } })) {
            Button(Labels.Common.close, role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
        .onChange(of: replaceItem) { _, item in
            startReplace(item)
        }
        // 色の編集（投稿のときと同じ画面を全画面で・`UploadView` と同じ出し方）。
        // レシピは無編集から始める——投稿時の編集は公開中の画像にもう焼き込まれている
        .fullScreenCover(item: $recolorSource) { target in
            let source = target.data
            PhotoEditView(recipe: target.recipe, source: { source }, note: PhotoRecolor.note,
                          onDone: { recipe in
                              recolorSource = nil
                              Task { await finishRecolor(source: source, recipe: recipe) }
                          },
                          onCancel: { _ in recolorSource = nil })
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                // 保存・差し替えの最中は閉じさせない。閉じると詳細が古い姿のまま残り、
                // 失敗の知らせも見えない
                // 色の編集の元を読んでいる間は閉じられる（読み込みは取り消す・`blocksClosing`）
                Button {
                    switch leave {
                    case .now:
                        cancelReading()
                        dismiss()
                    case .confirm: showLeaveConfirm = true
                    case .wait: break
                    }
                } label: {
                    // v2 の板: 左上の「閉じる」は 17 の text-2（保存の真鍮より一段控える）
                    Text(Labels.Common.close)
                        .font(.body)
                        .foregroundStyle(WebTheme.text2)
                }
                .disabled(PhotoRecolor.blocksClosing(isSaving: isSaving, isReplacing: isReplacing,
                                                    isLoadingRecolor: isReading))
            }
            ToolbarItem(placement: .confirmationAction) { saveButton }
        }
        // 下へ払って閉じた回・「変更を捨てる」で閉じた回も、読み込みを残さない
        .onDisappear { cancelReading() }
    }

    /// 欄の並び。**順番も形も新規投稿（`UploadView.formScroll`）と同じ**（2026-12-28・板 EditPhoto）:
    /// 撮影地 → 題 → 説明 → 元の写真 → 曲、公開範囲、カテゴリの札 → タグ。編集だけの物は、写真と知らせを先頭に、
    /// 「まとめて直す」をその下（書き始める前に決める）、撮影日を説明の下に置く。
    /// 前は `Form` の節に分かれ、題が先頭で、カテゴリのチップと公開の入切が別の形で並んでいた
    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                photoHeader
                notices
                postSection
                // 日常の写真は、ひとことと撮影日、曲、公開範囲だけ（題、撮影地、カテゴリ、タグは持たない・2026-12-31 owner）
                if !photo.isDaily { placeFields }
                textFields
                dateField
                // 「この写真を見て撮影」の元の写真（付いている写真だけ）。外すだけ（付け直しは投稿の画面から）
                if InspiredBy.isAttached(photo) {
                    inspiredSection.viewTypeBoundary()
                }
                settingsCard.viewTypeBoundary()
                if !photo.isDaily { TagField(tagsText: $tagsText) }
            }
            .padding(16)
            .viewTypeBoundary()
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// 写真のすぐ下の知らせ
    @ViewBuilder
    private var notices: some View {
        // 「ストーリーから作った写真」（2026-11-11 判断・`StoryPhotoLink`）。黒地なので真鍮。
        // 編集の画面は詳細かストーリーの札から来るので、ここは文字だけ（開く口は詳細の行）
        if photo.sourceStoryId != nil {
            Text(StoryPhotoLink.madeFromStory)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.accent)
                .accessibilityIdentifier("editPhoto.storySource")
        }
        // 差し替え・色の編集の知らせは**写真のすぐ下**（押した操作の隣）。2026-10-11 判断:
        // 欄のいちばん下だと、上で押した結果が画面の外に出て見えなかった
        if let message {
            VStack(alignment: .leading, spacing: 0) {
                Text(message).font(.callout)
                    .foregroundStyle(messageIsError ? WebTheme.danger : WebTheme.faint)
                    .fixedSize(horizontal: false, vertical: true)
                // 色の差し替えが失敗した・止まった回は、最後の調整内容から開き直せる
                if let retry = recolorRetry {
                    Button {
                        recolorSource = RecolorSource(data: retry.source, recipe: retry.recipe)
                    } label: {
                        Label(L("もう一度", "Try again"), systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(WebTheme.accent)
                            .frame(minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityHint(L("最後に調整した内容から、色の編集を開き直します",
                                         "Reopens the color editor with your last adjustments"))
                    .accessibilityIdentifier("editPhoto.recolorRetry")
                }
            }
        }
    }

    /// 撮影地。**候補から選べるようにする**（投稿画面と同じ）。ただの入力欄だと座標が付かず、直した瞬間に
    /// サーバーが `geoApprox` の座標を消す＝地図から消える。欄は題・説明と同じ枠
    private var placeFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("撮影地", "Place"))
                .font(.caption.weight(.medium))
                .foregroundStyle(WebTheme.text2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("editPhoto.placeLabel")
            PlaceSearchField(location: shownLocation, coords: $pickedCoords, near: photo.coords, nearIsTaken: false, boxed: true)
        }
    }

    /// 欄は保存する字をそのまま見せる。前に保存した長い住所（「富士吉田市, 山梨県, 403-8601, 日本」）だけは、今の候補が
    /// 保存する字（「富士吉田市（山梨県）」）にして見せる。直さなければ、保存した字のまま
    private var shownLocation: Binding<String> {
        let saved = photo.location ?? "", short = LocationMatch.fieldText(answer: saved)
        return Binding(get: { location == saved ? short : location }, set: { location = $0 == short ? saved : $0 })
    }

    /// 題と説明（欄の上に 12pt の名前・`JPField`）。見本の字も投稿の画面と同じ
    @ViewBuilder
    private var textFields: some View {
        if !photo.isDaily { titleField }
        JPField(photo.isDaily ? L("ひとこと", "A few words") : L("説明", "Description"), multiline: true) {
            // 🔴 **説明は欄で止めない**（Web の `/user/edit` と同じ）。送る形で上限が変わり、
            // 全体を 2000 で切ると英語の説明がある写真で後ろの段落が消えた。超えていれば
            // 保存の前に知らせる（`LocalizedEdit.descriptionOverLimit`）
            JPTextField(photo.isDaily ? L("書かなくてもかまいません", "Optional") : L("どんな写真ですか", "What is this photo about?"),
                        text: $caption, axis: .vertical)
                .lineLimit(3...8)
        }
        .accessibilityIdentifier("editPhoto.caption")
    }

    private var titleField: some View {
        JPField(L("題", "Title")) {
            // 題は投稿の画面と同じ上限で止める（超えたぶんはサーバーが黙って切る）
            JPTextField(L("例: 高屋神社の雲海", "e.g. Sea of clouds at Takaya"), text: $title)
                .onChange(of: title) { old, value in
                    let kept = PostLimits.limited(old: old, new: value, limit: PostLimits.title)
                    if kept != value { title = kept }
                }
        }
        .accessibilityIdentifier("editPhoto.title")
    }

    /// 曲、公開範囲、カテゴリの札（投稿の「詳しい設定」の中と同じ行・`PostSettingRows`）。
    /// 編集では畳まない——直しに来た人が、いまの値をその場で見て変えられるように
    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            JPCard {
                SongChoiceRow(song: $song) { showSongPicker = true }
                    .disabled(isBusy)
                    .accessibilityIdentifier("editPhoto.song")
                JPCardDivider()
                PostVisibilityRow(published: published, audience: audience, audienceKnown: audienceKnown,
                                  hiddenByOperator: hiddenByOperator) { choice in
                    published = choice.published
                    if let picked = choice.audience { audience = picked }
                }
                .disabled(isBusy)
                .accessibilityIdentifier(hiddenByOperator ? "editPhoto.hiddenByOperator" : "editPhoto.audience")
                if published && audienceKnown && audience == .closeFriends {
                    JPCardDivider()
                    // 保存・差し替えの最中は開かせない（左上の「閉じる」と同じ）
                    PostCloseFriendsRow { openSheet = .closeFriends }
                        .disabled(isBusy)
                }
                if !photo.isDaily {
                    JPCardDivider()
                    PostCategoryRow(category: $category) { openSheet = .category }
                        .disabled(isBusy)
                        .accessibilityIdentifier("editPhoto.category")
                }
            }
            // 付けた曲は試し聴きできる形で出す
            if let song { SongRow(song: song) }
            if !hiddenByOperator,
               let note = EditPhotoChanges.visibilityNote(openedPublished: photo.published != false, published: published,
                                                          audience: audienceKnown ? audience : nil, daily: photo.isDaily) {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("editPhoto.audienceNote")
            }
        }
    }

    /// 写真の段（v2 の板 EditPhoto）: 左に今の写真（112×140・角 12・切り抜き）、右に「写真を差し替える」
    /// 「色を編集」の線のボタン（高さ 44・白 14% の縁・白の字）と一言。**ボタンは白のまま**——
    /// 写真のある画面の欄なので真鍮にしない（デザインの板「黒塗りの真鍮」）
    private var photoHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            Color.clear
                .frame(width: Self.thumbSize.width, height: Self.thumbSize.height)
                .overlay {
                    // 差し替えた回は送った画像を出す（開いたときの URL は前の写真・`EditPreview`）
                    switch EditPreview.source(replaced: replacedPreview, original: photo.detailImageURL) {
                    case .replaced(let image):
                        image
                            .resizable()
                            .scaledToFill()
                            .accessibilityLabel(L("差し替えた写真", "Replaced photo"))
                    case .original(let url):
                        // 周りに押す操作の無い1枚なので、押して読み直せる（`RemoteImage.allowsManualRetry`）
                        RemoteImage(url: url, allowsManualRetry: true)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                if isReplacing {
                    busyLine(L("差し替えています…", "Replacing…"))
                } else if isLoadingRecolor || isReadingPick {
                    busyLine(L("写真を読み込んでいます…", "Loading the photo…"))
                } else {
                    PhotosPicker(selection: $replaceItem, matching: .images) {
                        JPPillPickerLabel(title: L("写真を差し替える", "Replace the photo"),
                                          systemImage: "arrow.triangle.2.circlepath", style: .outline)
                    }
                    .buttonStyle(.plain)
                    // 保存の途中は差し替えさせない（保存ボタンと同じ門）
                    .disabled(isSaving)
                    // 投稿した写真の色を編集し直す（`PhotoRecolor`）。**隣のボタンと同じ形・白のまま**
                    Button {
                        startRecolorLoad()
                    } label: {
                        Label(L("色を編集", "Edit colors"), systemImage: "slider.horizontal.3")
                            .jpPillButton(.outline)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                    .accessibilityHint(L("投稿した写真の上に重ねて、色を編集し直します",
                                         "Re-edit the colors, layered on top of the posted photo"))
                    .accessibilityIdentifier("editPhoto.recolor")
                }
                // 派生（AVIF・小さい版）はサーバーが消して作り直す
                Text(L("題や説明はそのままで、写真だけを入れ替えます。反映まで数分かかります。",
                       "Swaps the image only, keeping the title and description. It takes a few minutes to appear."))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .viewTypeBoundary()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 「この投稿の N 枚すべてに反映」（2026-12-21）。まとめて出した投稿だけに出す。
    /// 読んでいる間と読めなかったときも同じ札に出し、下の欄を動かさない
    @ViewBuilder
    private var postSection: some View {
        if mates != .none {
            JPCard { postRow }
        }
    }

    @ViewBuilder
    private var postRow: some View {
        switch mates {
        case .none:
            EmptyView()
        case .loading:
            postNote(EditPhotoChanges.postLoading, retry: false)
        case .failed:
            postNote(EditPhotoChanges.postLoadFailed, retry: true)
        case .ready(let others):
            JPToggleRow(title: EditPhotoChanges.applyTitle(count: others.count + 1),
                        detail: EditPhotoChanges.applyDetail(on: appliesToPost,
                                                             shared: EditPhotoChanges.shared(photo, others: others)),
                        isOn: $appliesToPost)
                .disabled(isBusy)
                .accessibilityIdentifier("editPhoto.applyToPost")
            JPCardDivider()
            Button { openSheet = .order } label: {
                JPRowLabel(title: PhotoArrange.postTitle, systemImage: "square.on.square")
            }
            .buttonStyle(JPRowButtonStyle())
            .disabled(isBusy)
            .accessibilityIdentifier("editPhoto.order")
        }
    }

    private func postNote(_ text: String, retry: Bool) -> some View {
        HStack(spacing: JPSpace.xs) {
            Text(text)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if retry {
                RetryButton(isBusy: false, compact: true) {
                    mates = .loading
                    Task { await loadMates() }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: JPRowStyle.rowMinHeight)
    }

    /// 同じ投稿のほかの写真を、**自分の一覧から**引く（開いた一覧には一部しか居ないことがある）
    private func loadMates() async {
        guard mates == .loading else { return }
        let loaded = try? await environment.photos.allMyPhotos()
        guard !Task.isCancelled, mates == .loading else { return }
        guard let loaded else {
            mates = .failed
            return
        }
        let found = Self.mates(of: photo, in: loaded)
        appliesToPost = EditPhotoChanges.startsApplyingToPost(photo, others: Self.photos(found))
        mates = found
    }

    /// 差し替え・読み込みの途中の1行（ボタン2つの代わりに出す）
    private func busyLine(_ text: String) -> some View {
        HStack(spacing: JPSpace.xs) {
            ProgressView()
            Text(text)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text)
        }
        .frame(minHeight: JPHeight.secondaryButton)
    }

    /// 写真の段の写真（v2 の板 EditPhoto の 112×140）
    nonisolated static let thumbSize = CGSize(width: 112, height: 140)

    /// 右上の「保存」（板 EditPhoto: ナビの右・真鍮の字）。保存の途中は輪に替える。
    /// 差し替え・色の編集の元を読んでいる間も押させない（`save` の注記）
    private var saveButton: some View {
        Button {
            Task { await save() }
        } label: {
            if isSaving {
                ProgressView().tint(WebTheme.accent)
            } else {
                // v2 の板: 17 の太字・真鍮（黒地のナビの文字ボタン）。投稿の形で公開を選んでいる間は「投稿する」
                Text(StoryPhotoLink.editorSaveTitle(posting: posting, published: published))
                    .font(.body.weight(.semibold))
            }
        }
        .foregroundStyle(isBusy ? WebTheme.faint : WebTheme.accent)
        .disabled(isBusy)
        .accessibilityLabel(isSaving ? L("保存中…", "Saving…")
                                     : StoryPhotoLink.editorSaveTitle(posting: posting, published: published))
        .accessibilityIdentifier("editPhoto.save")
    }

    /// 撮影日（板 EditPhoto: 上に 12pt の名前・下に端末の日付ピッカー）。**空にもできる**——
    /// 入っていれば右に消すボタン、空なら「日付を入れる」（今日から始める）。
    /// 形は旅行プランの日付の欄（`TripPlanDetailView.dateField`）と同じ
    private var dateField: some View {
        let range = EditDay.pickerRange(now: Date(), in: .current)
        let picked = EditDay.pickerDate(field: date, in: .current)
        return VStack(alignment: .leading, spacing: 6) {
            Text(L("撮影日", "Date taken"))
                .font(.caption.weight(.medium))
                .foregroundStyle(WebTheme.text2)
                .accessibilityHidden(true)
            HStack(spacing: 4) {
                // v2 の板: 欄の頭に真鍮の暦の印（黒地の上の手がかり・読み上げは欄の名前で足りる）
                Image(systemName: "calendar")
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityHidden(true)
                if let picked {
                    DatePicker(L("撮影日", "Date taken"),
                               selection: Binding(get: { picked },
                                                  set: { date = EditDay.field(picked: $0, in: .current) }),
                               in: range, displayedComponents: .date)
                        .labelsHidden()
                        .tint(WebTheme.accent)
                        // 保存・差し替えの最中は日付も変えさせない（「日付を入れる」・×と同じ門）
                        .disabled(isBusy)
                        .accessibilityIdentifier("editPhoto.date")
                    Spacer(minLength: 0)
                    Button {
                        date = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(WebTheme.faint)
                            .webTappable()
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityLabel(L("撮影日を消す", "Clear the date taken"))
                    .accessibilityIdentifier("editPhoto.date.clear")
                } else {
                    Button {
                        date = EditDay.field(picked: range.upperBound, in: .current)
                    } label: {
                        Text(L("日付を入れる", "Set date"))
                            .font(.subheadline)
                            .foregroundStyle(WebTheme.muted2)
                            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityLabel(L("撮影日を入れる", "Set the date taken"))
                    .accessibilityIdentifier("editPhoto.date.set")
                }
            }
            .viewTypeBoundary()
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            // 縁は題・説明の欄（`JPField`）と同じ `outline`（部品の縁の 3:1・2026-10-17）
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WebTheme.outline, lineWidth: 1))
            Text(L("1990年より前、未来の日付は入れられません", "Dates before 1990 or in the future can't be set"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
    }

    /// 元の写真の札（板 EditPhoto: 小さな絵 44・題と一言・外す）。**外すは保存で効く**（ほかの欄と同じ）——
    /// 押した時点では送らず、文言と印で「保存すると外れます」と言う。色だけで状態を言わない（行の字が変わる）
    private var inspiredSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            JPCard {
                HStack(spacing: 12) {
                    inspiredThumb
                    JPRowText(title: L("この写真を見て撮影", "Inspired by"),
                              detail: removeInspired
                                  ? L("保存すると、元の写真が外れます", "The original photo will be removed when you save")
                                  : L("元の写真が付いています", "An original photo is attached"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        removeInspired.toggle()
                    } label: {
                        // 黒地の上の文字ボタン（板: 小さな文字ボタンも当たりは 44）。外すは危険ではないので赤にしない
                        Text(removeInspired ? L("元に戻す", "Undo") : L("外す", "Remove"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(WebTheme.accent)
                            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityHint(removeInspired
                                       ? L("元の写真を付けたままにします", "Keeps the original photo attached")
                                       : L("保存すると、この写真から元の写真へのつながりを外します",
                                           "Removes the link to the original photo when you save"))
                    .accessibilityIdentifier("editPhoto.inspiredRemove")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .accessibilityElement(children: .contain)
            }
            Text(L("外すと、写真のページから「この写真を見て撮影」の行が消えます（サイトは反映まで数分）。ここでは付け直せません。",
                   "Removing it takes the “Inspired by” line off the photo page (the site updates within a few minutes). It can't be re-attached here."))
                .font(.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .task {
            guard inspiredThumbURL == nil else { return }
            inspiredThumbURL = try? await environment.photos.inspiredSource(photoId: photo.id)?.thumbURL
        }
    }

    /// 付けた元の写真の小さな絵。読めない間と見られなくなった写真は、同じ大きさの枠につながりの印
    private var inspiredThumb: some View {
        ZStack {
            WebTheme.surface3
            if let inspiredThumbURL {
                RemoteImage(url: inspiredThumbURL, placeholderSymbol: "link")
            } else {
                Image(systemName: "link")
                    .font(.system(size: 17))
                    .foregroundStyle(WebTheme.muted2)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        .accessibilityHidden(true)
    }

    /// 閉じるときの確認の言葉（投稿の形で公開を選んでいる間は投稿の言葉）
    private var closeWording: EditPhotoChanges.CloseWording {
        EditPhotoChanges.closeWording(posting: posting, published: published, readingPick: isReadingPick)
    }

    /// 保存・差し替え・色の編集の元を読んでいる最中か（閉じる・保存・先へ進むを止める門）
    private var isBusy: Bool { isSaving || isReplacing || isReading }

    /// 色の編集の元か、差し替える写真を読んでいる最中か（閉じられる・`PhotoRecolor.blocksClosing`）
    private var isReading: Bool { isLoadingRecolor || isReadingPick }

    /// 読み込みをやめる（閉じる・保存）。**送り始めた差し替えは止めない**（途中で切ると、替わったか分からなくなる）
    private func cancelReading() {
        recolorLoad?.cancel()
        if !isSendingPick { pickLoad?.cancel() }
    }

    /// いま欄に入っている姿（`EditPhotoChanges`）
    private var fields: EditPhotoChanges.Fields {
        EditPhotoChanges.Fields(title: title, caption: caption, location: location,
                                pickedCoords: pickedCoords, tagsText: tagsText, category: category,
                                date: date, published: published, audience: audience,
                                removeInspired: removeInspired, song: song, hiddenByOperator: hiddenByOperator)
    }

    /// 「閉じる」・下へ払うの扱い（`EditPhotoChanges.leave`）
    private var leave: UnsavedLeave {
        EditPhotoChanges.leave(photo: photo, openedAudience: openedAudience, fields: fields,
                               isSaving: PhotoRecolor.blocksClosing(isSaving: isSaving, isReplacing: isReplacing,
                                                    isLoadingRecolor: isReading),
                               readingPick: isReadingPick)
    }

    /// 差し替える写真を選んだ。読み込みの仕事を持っておく（閉じたら取り消す）
    private func startReplace(_ item: PhotosPickerItem?) {
        guard let item else { return }
        guard !isBusy else {
            replaceItem = nil
            return
        }
        // **仕事を作る前に印を立てる**（二度押しで2本走らない・`startRecolorLoad` と同じ）
        isReadingPick = true
        message = nil
        // 写真そのものを替えるので、前の画像に重ねる「もう一度」は残さない
        recolorRetry = nil
        pickLoad = Task { await replace(item) }
    }

    /// 選んだ写真を読んで、差し替える（`PickedPhoto.take`）。読んでいる間に閉じた・人が替わったら送らない
    private func replace(_ item: PhotosPickerItem) async {
        // **選択を戻す。** 戻さないと、同じ写真をもう一度選んでも
        // `onChange` が起きず、何も起きない
        defer { replaceItem = nil }
        await PickedPhoto.take(viewer: { auth.userId }, setReading: { isReadingPick = $0 },
                               read: { await PickedPhoto.read(item) },
                               unreadable: {
                                   // 中身を取り出せなかった（iCloud から落とせない等）ときは黙らない（`ProfileEditView` と同じ）
                                   messageIsError = true
                                   message = L("画像を読み込めませんでした", "Couldn't load the image")
                                   // 直した欄が無ければ、閉じる確認も下げる（もう確かめることが無い）
                                   if leave == .now { showLeaveConfirm = false }
                               },
                               use: { await sendReplacement($0) })
    }

    /// 写真そのものを差し替える。**EXIF は端末で落としてから送る**（投稿と同じ関所）。
    private func sendReplacement(_ data: Data) async {
        isReplacing = true
        // 読んでいる間に出した閉じる確認は下げる（ここから先は、送り終えるまで閉じさせない）
        showLeaveConfirm = false
        defer { isReplacing = false }
        // 整えている間に閉じた・人が替わったら送らず、知らせも出さない（`PickedPhoto.send`）
        let owner = auth.userId
        let wanted = { !Task.isCancelled && auth.userId == owner }
        do {
            let sent = try await PickedPhoto.send(wanted: wanted, setSending: { isSendingPick = $0 },
                                                  prepare: { try await prepareReplacement(data) },
                                                  send: { ready in
                let keptOldDate = try await environment.photos.replace(photoId: photo.id, prepared: ready.prepared,
                                                                       uploads: environment.uploads,
                                                                       keepCoords: ready.keepsCoords)
                return (prepared: ready.prepared, keptOldDate: keptOldDate)
            })
            guard let sent else { return }
            // 続けて色を編集するときの元（`photo.src` は前の画像のまま）
            replacedData = sent.prepared.data
            // 見本を差し替えた画像に替える（サーバーの小さい版は作り直しに数分かかる）
            if let image = UIImage(data: sent.prepared.data) {
                replacedPreview = Image(uiImage: image)
            }
            messageIsError = false
            message = L("差し替えました（反映まで数分かかります）", "Replaced. It takes a few minutes to appear.")
            // 撮影日を載せなかった回は、前の撮影日が残ることを言う（黙って古い日付を残さない）
            if sent.keptOldDate {
                message = (message ?? "") + "\n" + L("撮影日は前のままです（1990年より前、未来の日付は入れられません）",
                                                     "The date taken is unchanged (dates before 1990 or in the future can't be set).")
            }
        } catch {
            guard wanted() else { return }
            messageIsError = true
            message = (error as? LocalizedError)?.errorDescription
                ?? L("差し替えられませんでした", "Couldn't replace it")
        }
    }

    /// 送る形に整える（まだ何も送らない）
    private func prepareReplacement(_ data: Data) async throws -> (prepared: ImagePreparer.Prepared, keepsCoords: Bool) {
        // **縮小・EXIF の書き直しは主スレッドの外で**（投稿の `prepareOffMain` と同じ）。
        // 大きい写真だと、差し替え中の表示ごと画面が固まっていた
        let prepared = try await Task.detached(priority: .userInitiated) {
            try ImagePreparer.prepare(data: data, fileName: "photo", withThumbnail: true)
        }.value
        // ピンの無い写真・この画面で撮影地を消した写真に、差し替えた写真の位置を書かない。
        // 索引を読めなかった（nil）ときは、分からないのでピンを残す（`keepsCoordsOnReplace`）
        // 「撮影地の位置を付ける」（2026-10-18・投稿と同じ人ごとの覚え）。持ち主はログインしている人
        // （取れなければ写真の人＝自分の写真）。オフなら差し替えた写真の位置を送らない
        let attaches = UploadLocationPreference().attachesLocation(userId: auth.userId ?? photo.userId)
        let spots = await PlaceCoordsRule.lookup(
            current: [],
            needed: attaches && photo.coords != nil && EditPlaceRules.needsSpotIndex(
                openedLocation: photo.location, currentLocation: location, pickedCoords: false,
                photoCoords: prepared.coords),
            fetch: { [spots = environment.spots] in await spots.fetchIndexRows(waitsForLatest: true) })
        let keep = EditPlaceRules.keepsCoordsOnReplace(openedLocation: photo.location,
                                                       openedHasCoords: photo.coords != nil,
                                                       currentLocation: location,
                                                       newPhotoCoords: prepared.coords, spots: spots,
                                                       attachesPhotoLocation: attaches)
        return (prepared, keep)
    }

    /// 「色を編集」。読み込みの仕事を持っておく（閉じたら取り消す）
    private func startRecolorLoad() {
        guard !isBusy else { return }
        if let replacedData {
            recolorSource = RecolorSource(data: replacedData, recipe: .identity)
            return
        }
        // **仕事を作る前に印を立てる**（二度押しで読み込みが2本走らない・`isBusy` が次の押下を止める）
        isLoadingRecolor = true
        message = nil
        recolorRetry = nil
        recolorLoad = Task { await openRecolor() }
    }

    /// 公開中の画像（この画面で差し替えたならその本体）を読んで、編集画面を開く。
    /// 403（URL の期限切れ）なら写真を取り直して1回だけ読み直す（`PhotoRecolor.loadSource`）
    @MainActor
    private func openRecolor() async {
        // 印は `startRecolorLoad` が立てた。下ろすのはここ（取り消された回も）
        defer { isLoadingRecolor = false }
        do {
            let photos = environment.photos
            let id = photo.id
            let data = try await PhotoRecolor.loadSource(
                url: photo.detailImageURL,
                refreshURL: { try await photos.myPhoto(id: id)?.detailImageURL },
                fetch: { try await PhotoRecolor.fetchSource(from: $0) })
            // 閉じた後に読み終えた回は開かない
            guard !Task.isCancelled else { return }
            recolorSource = RecolorSource(data: data, recipe: .identity)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            messageIsError = true
            message = (error as? LocalizedError)?.errorDescription
                ?? L("写真を読み込めませんでした", "Couldn't load the photo")
        }
    }

    /// 色の編集の「完了」（`PhotoRecolor.finish`）。無編集なら何も送らない。
    /// 変えていれば書き出して差し替える——**撮影情報は載せず**（今の値を残す）、代表色を載せる。
    /// 差し替えの印は `isReplacing` を使い回す（保存・閉じる・写真の差し替えと重ならない）。
    /// 失敗した・止まった回は最後の調整内容を残す（「もう一度」）
    @MainActor
    private func finishRecolor(source: Data, recipe: PhotoRecipe) async {
        let result = await PhotoRecolor.finish(
            recipe: recipe,
            source: source,
            isBusy: { isBusy },
            setReplacing: { on in
                isReplacing = on
                if on {
                    message = nil
                    recolorRetry = nil
                }
            },
            export: { recipe in
                // 書き出し（Core Image・JPEG・EXIF の関所）は主スレッドの外で
                try await Task.detached(priority: .userInitiated) {
                    try PhotoRenderer.shared.exportPrepared(source: source, recipe: recipe,
                                                            base: PhotoRecolor.base(source: source))
                }.value
            },
            send: { prepared in
                _ = try await environment.photos.replace(photoId: photo.id, prepared: prepared,
                                                         uploads: environment.uploads,
                                                         keepCurrentMetadata: true)
            })
        switch result {
        case .unchanged:
            break
        case .busy(let retry), .failed(_, let retry):
            // 409（ストーリーから残した写真）はサーバーの文言そのまま（`PhotoRecolor.finish`）
            recolorRetry = retry
        case .replaced(let prepared):
            recolorRetry = nil
            replacedData = prepared.data
            // 見本を書き出した画像に替える（写真の差し替えと同じ・`EditPreview`）
            if let image = UIImage(data: prepared.data) {
                replacedPreview = Image(uiImage: image)
            }
        }
        if let notice = PhotoRecolor.notice(for: result) {
            messageIsError = notice.isError
            message = notice.text
        }
    }

    private func save() async {
        // 🔴 **差し替えの途中は保存しない。** 差し替えは始めた時点の撮影地で「座標を残すか」を
        // 決めて送るので、途中で撮影地を消して保存すると、あとから届いた差し替えが
        // 写真の位置を書き戻していた（消したはずのピンが地図に戻る）
        // **色の編集の元を読んでいる間は止めない**（確認の「保存して閉じる」が何もしなかった）。
        // 読み込みは取り消してから保存する（`PhotoRecolor.blocksSaving`）
        guard !PhotoRecolor.blocksSaving(isSaving: isSaving, isReplacing: isReplacing,
                                         isLoadingRecolor: isReading) else { return }
        cancelReading()
        isSaving = true
        message = nil
        defer { isSaving = false }

        // 同じ投稿のほかの写真をまだ読んでいる: 読み終えてから送る（読む前に送ると、1枚だけ直って閉じる）
        if mates == .loading {
            await loadMates()
            if mates == .failed {
                saveError = EditPhotoChanges.postLoadFailed
                return
            }
        }
        let others = self.others
        // 送るとサーバーが黙って切る長さなら、保存させずに知らせる
        if let over = EditPhotoChanges.descriptionOverLimit(photo: photo, fields: fields, others: others) {
            saveError = over
            return
        }

        // 差分の決まりは `EditPhotoChanges.jobs`（開いた写真の差分は、閉じるときの確認と同じ `patch`）
        // 書き換えた撮影地が写真の近くのスポットを指すか（`PlaceCoordsRule`）を見る索引。要るときだけ少し待つ。
        // **読めなかった（nil）ときは座標を消さない**（分からないまま消すと、サーバーのピンが消える）
        let spots = await PlaceCoordsRule.lookup(
            current: [],
            needed: EditPhotoChanges.needsIndexBeforeSave(photo: photo, fields: fields, others: others),
            fetch: { [spots = environment.spots] in await spots.fetchIndexRows(waitsForLatest: true) })
        let jobs = EditPhotoChanges.jobs(photo: photo, openedAudience: openedAudience, fields: fields,
                                         others: others, spots: spots)

        // **何も変えていなければ送らない。** 空の本文はサーバーが 400「更新項目が
        // ありません」で断る（公開を毎回送っていた頃はそれが覆っていた）
        if jobs.isEmpty {
            dismiss()
            return
        }
        await send(jobs, total: jobs.count)
    }

    /// 1枚ずつ順に送る。途中で止まったら、終わった分はそのままにして残りを `stopped` に置く。
    /// 1枚も送れなければ、これまでどおり「保存できませんでした」（欄を直して保存し直せる）
    private func send(_ jobs: [EditPhotoChanges.Job], total: Int) async {
        isSaving = true
        defer { isSaving = false }
        // 送る**前に**取る（待っている間に人が替わっていたら印を付けない）
        let owner = hidden.owner
        let publicNow: Set<String>
        do {
            publicNow = try await publicIds(for: jobs)
        } catch {
            stopSaving(jobs, total: total, error: error)
            return
        }
        let outcome = await PostBatch.run(jobs.map(\.photo.id)) { id in
            guard let job = jobs.first(where: { $0.photo.id == id }) else { return }
            try await send(job, publicNow: publicNow, owner: owner)
        }
        if !outcome.done.isEmpty { onSaved(outcome.done) }
        guard let error = outcome.error else {
            dismiss()
            return
        }
        stopSaving(jobs.filter { outcome.left.contains($0.photo.id) }, total: total, error: error)
    }

    /// 公開範囲だけを変える写真があるときだけ、いま公開中の自分の写真を読む（`EditVisibilityRules.patchToSend`）。
    /// 読めなければ投げる——公開か分からないまま範囲だけを送ると、一覧に出ない写真になる
    private func publicIds(for jobs: [EditPhotoChanges.Job]) async throws -> Set<String> {
        guard jobs.contains(where: { EditVisibilityRules.needsCurrentVisibility($0.patch) }) else { return [] }
        return EditVisibilityRules.publicIds(try await environment.photos.allMyPhotos())
    }

    /// 送れずに残った写真（`left`）を知らせる。
    /// 運営が非公開にした写真だと断られたら（印を知らずに公開を押した回）、公開の選びだけを元へ戻す。
    /// 直した題や説明は欄に残し、もう一度「保存」で送れる
    private func stopSaving(_ left: [EditPhotoChanges.Job], total: Int, error: Error) {
        let reason = (error as? LocalizedError)?.errorDescription ?? L("もう一度お試しください", "Please try again")
        let isHidden = (error as? APIError)?.isHiddenByAdmin == true
        if left.count == total {
            if isHidden {
                hiddenByOperator = true
                published = false
                audience = openedAudience ?? .everyone
            }
            saveError = reason
        } else {
            // 断られたのは先頭の写真。続けるときに同じ断りで止まらないよう、公開だけ外す
            let rest = isHidden ? left.prefix(1).map { $0.withoutVisibility() } + left.dropFirst() : left
            stopped = StoppedSave(jobs: rest, total: total, reason: reason)
            showStopped = true
        }
    }

    private func send(_ job: EditPhotoChanges.Job, publicNow: Set<String>, owner: String?) async throws {
        // 公開を外したら何も残らなかった写真（`stopSaving`）
        guard !job.patch.isEmpty else { return }
        let patch = EditVisibilityRules.patchToSend(job.patch, isPublicNow: publicNow.contains(job.photo.id))
        let dealt: TrunkDealt
        do {
            dealt = try await environment.photos.update(photoId: job.photo.id, patch: patch)
        } catch where job.photo.id != photo.id && SocialService.isNotFound(error) {
            // 別の端末で先に消したほかの写真。残りを止めない
            return
        }
        // 乗車券に選んだ写真を全員に見せなくなったら配るのを止め、全員に戻したらまた配る（範囲だけを変えた回も）
        if let open = EditVisibilityRules.isOpenToEveryone(after: job.patch, photo: job.photo,
                                                           isPublicNow: publicNow.contains(job.photo.id)) {
            PassCoordinator.shared.ownPhotoSaved(job.photo.id, openToEveryone: open, for: owner)
        }
        // 本人が公開を切り替えた回だけ（範囲だけを変えて `published` を添えた回は含めない）
        guard let published = job.patch.published else { return }
        // 旅のトランク（2026-10-17）: 下書きを初めて公開した回は、投稿と同じく届いた画面（または一言）を出す。
        // 出すのはこの画面が閉じてから（`RootView` が待つ）
        if published {
            let name = job.photo.id == photo.id || job.patch.title != nil
                ? title.trimmingCharacters(in: .whitespacesAndNewlines) : job.photo.displayTitle
            TrunkArrivals.shared.deliver(dealt, photoTitle: name, photoURL: job.photo.gridImageURL)
        }
        // 🔴 **非公開にしたら公開一覧から落とす。** 一覧は建て直しまで古い
        // 静的 JSON なので、非公開にした写真がホーム・探す・地図に出続けていた。
        // **公開に戻したら印を外す**（外さないと、建て直した後もこの端末でだけ出ない）。
        // 公開を触っていない回（`patch.published` が nil）は何もしない
        if published {
            await hidden.unhideGone(job.photo.id, for: owner, environment: environment)
        } else {
            await hidden.hideGone(job.photo.id, for: owner, environment: environment)
        }
    }
}

/// 写真の編集の上に重ねるシート（`EditPhotoView.openSheet`）
enum EditPhotoSheet: String, Identifiable {
    case category, closeFriends, order
    var id: String { rawValue }
}

/// 色の編集画面を開く元（`fullScreenCover(item:)` の鍵）
private struct RecolorSource: Identifiable {
    let id = UUID()
    let data: Data
    /// 始めるレシピ。ふつうは無編集、「もう一度」は最後の調整内容
    let recipe: PhotoRecipe
}

extension EditPhotoView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = EditPhotoView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("sheetPage", D.type { (v: V, s: EditPhotoSheet) in v.sheetPage(s) }),
            ("editor", D.type { (v: V) in v.editor }),
            ("form", D.type { (v: V) in v.form }),
            ("notices", D.type { (v: V) in v.notices }),
            ("placeFields", D.type { (v: V) in v.placeFields }),
            ("textFields", D.type { (v: V) in v.textFields }),
            ("settingsCard", D.type { (v: V) in v.settingsCard }),
            ("inspiredThumb", D.type { (v: V) in v.inspiredThumb }),
            ("photoHeader", D.type { (v: V) in v.photoHeader }),
            ("postSection", D.type { (v: V) in v.postSection }),
            ("postRow", D.type { (v: V) in v.postRow }),
            ("postNote", D.type { (v: V, a: String, b: Bool) in v.postNote(a, retry: b) }),
            ("busyLine", D.type { (v: V, a: String) in v.busyLine(a) }),
            ("saveButton", D.type { (v: V) in v.saveButton }),
            ("dateField", D.type { (v: V) in v.dateField }),
            ("inspiredSection", D.type { (v: V) in v.inspiredSection }),
        ]
    }
}
