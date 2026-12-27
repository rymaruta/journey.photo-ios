import SwiftUI
import PhotosUI
import UIKit

/// プロフィールの編集（マイページの「編集」から）。
///
/// 2026-12-15 判断（owner「編集ボタン押した後の画面もっとシンプルかつわかりやすく」「他人からの見え方とかもよくわからん」）:
/// - **いちばん上は「ほかの人からの見え方」の見本**（`ProfileEditPreview`）。打った内容がそのまま、人のページと同じ形で出る。
///   カバーとアイコンは見本の上で押して変える
/// - 欄は**見本と同じ順**に並べる（名前 → ユーザー名 → 居住地 → ひとこと → 自己紹介 → 色 → BGM）。
///   ページに出ないもの（ハイライトは別の列、リンクは Web 版だけ）は下へ
/// - カバーの候補の列と、帯の上のガラスの札2つ、「ほかの人からの見え方」の別の画面、古い案内の一言は外した。
///   カバーの選び方は見本の帯を押して出るシート（`CoverPickSheet`）に1つにまとめた
struct ProfileEditView: View {

    /// 開いてすぐカバーのシートを出す（マイページの額縁「ここにあなたの1枚」から来たとき・`CoverFrameBand`）
    var opensCover = false

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var displayName = ""
    @State private var username = ""
    @State private var bio = ""
    @State private var website = ""
    @State private var instagram = ""
    @State private var statusText = ""
    /// 居住地（モック2-9 の「居住地」の行）
    @State private var homeLocation = ""
    @State private var themeColor = ""
    /// いま持っている曲（5曲まで・`ProfileSongs`）。**丸ごと覚えておく**——変えた時だけ丸ごと送る（`ProfileDraft.patch`）
    @State private var songs: [Photo.Song] = []
    @State private var showSongPicker = false
    /// 流し始め（好きな部分）を選んでいる曲（2026-12-16 owner「マイページの曲の好きな部分を設定できるようにしたい」）
    @State private var songStartTarget: SongStartTarget?
    /// フル尺（YouTube）を付ける曲
    @State private var fullLengthTarget: SongStartTarget?

    @State private var coverItem: PhotosPickerItem?
    @State private var pendingAvatar: Data?
    @State private var pendingCover: Data?
    @State private var avatarPreview: UIImage?
    @State private var coverPreview: UIImage?
    /// いまのアイコン・カバーを見せるための持ち主の ID（読めたら入る）
    @State private var userId: String?
    /// 画像を変えたら URL の末尾を変える（同じ URL だと古い絵の控えが出る）
    @State private var imageBust = UUID().uuidString

    @State private var isLoading = true
    @State private var isSaving = false
    /// いまの内容を読めたか。**読めるまで保存させない**
    /// ——読めていない空の欄で上書きすると、プロフィールが丸ごと消える
    @State private var loaded = false
    /// 今の内容を読めなかった（「もう一度」をその場に出す）
    @State private var loadFailed = false
    /// 読み込んだ時点の欄。🔴 **保存ではこれと比べて、変えた欄だけを送る**
    /// （`ProfileDraft.patch`）——全部送ると、開いている間に別の端末で直した
    /// 表示名・BGM などを開いた時点の値へ巻き戻す
    @State private var original: ProfileDraft?
    @State private var message: String?
    /// 保存の失敗。**アラートで出す**——保存は右上なので、フォームの中に出すと
    /// 下に流していれば上の画面外、上にいれば下の画面外になる
    @State private var saveError: String?
    /// 写真の準備中は保存と選び直しを止める。**戻るは止めない**（2026-12-27 判断）——iCloud の写真や弱い電波では
    /// 長くかかり、画面に閉じ込める。準備はまだ何も送っていないので、戻ったら取り消すだけで済む
    @State private var preparingImage: ProfileService.ImageKind?
    /// 写真を準備する仕事。戻ったら取り消し、遅れて届いた写真で位置を合わせる画面を開かない
    @State private var imageLoad: Task<Void, Never>?
    /// 変えた欄があるときの戻るの確認（`unsavedLeaveGuard`）
    @State private var showLeaveConfirm = false
    /// 読めたプロフィール（名前の横の印を見本に出す）
    @State private var loadedProfile: UserProfile?
    // #304（2026-10-18）: アイコン・カバーを自分の写真から
    /// 自分の写真（カバーの候補・アイコンの切り抜きの元）
    @StateObject private var myPhotos = ProfilePhotosModel()
    @State private var coverSort: CoverCandidates.Sort = .likes
    /// 候補から選んだカバーの写真（端末から選んだら nil）。保存が通ったら「いまのカバー」として覚える
    @State private var pickedCoverId: String?
    /// カバーの位置を合わせる画面（owner 2026-10-28）。写真を選んだ直後と「位置を調整」で開く
    @State private var coverCrop: CoverCropRequest?
    /// この編集の間に選んだカバーの元と、合わせた位置（「位置を調整」で選び直さずに合わせ直すため）。
    /// 2026-10-28 判断: **元の写真はサーバーにも端末にも残さない**（上げるのは切り抜いた絵だけ）。
    /// だから開き直したあとは、写真を選び直して合わせる。
    /// 持つのは元の中身（圧縮のまま）と画面用の 1500px の絵だけ。**新しい写真を読む前に手放す**（2つ同時に持たない）
    @State private var coverSource: CoverCropRequest?
    /// いまカバーが置かれているか（HEAD・分からなければ nil）。無ければ見本の帯を額縁にする
    @State private var hasRemoteCover: Bool?
    /// カバーを選ぶシート（`CoverPickSheet`）と、そこで選んだこと（閉じてから行う）
    @State private var showCoverSheet = false
    @State private var coverChoice: CoverPickSheet.Choice?
    /// アイコンを切り抜く画面（板 50b）
    @State private var showAvatarCrop = false
    /// 積んだ画面（切り抜き）が開いている（その間は「編集を閉じた」と数えない・`ProfileReward.editorOpen`）
    @State private var childOpen = false
    /// マイページの額縁から来て、カバーのシートをもう自動で開いた
    @State private var openedCover = false

    var body: some View {
        editor
        .viewTypeBoundary()
        .task {
            await load()
            // マイページの額縁から来たときは、開いてすぐカバーを選べる（読めてから。読めないと保存できない）
            // **1回だけ**——`.task` は積んだ画面やほかのタブから戻るたびに走り直す
            if opensCover, loaded, !openedCover {
                openedCover = true
                showCoverSheet = true
            }
        }
        .onChange(of: coverItem) { _, item in
            // 選んだ写真の ID は「完了」で決める（キャンセルしたら前の選択のまま）
            startStage(item, kind: .cover)
        }
        // カバーを選ぶシート。**選んだことは閉じ終わってから行う**（閉じる途中に位置を合わせる画面を重ねない）
        .sheet(isPresented: $showCoverSheet, onDismiss: { runCoverChoice() }) {
            CoverPickSheet(photos: myPhotos.photos, onRetry: loadMyPhotos, sort: $coverSort, selectedId: pickedCoverId,
                           canAdjust: coverSource != nil,
                           onChoose: { coverChoice = $0 })
        }
        // カバーの位置を合わせる（owner 2026-10-28）。決めたら見本に入り、保存で反映（ほかの写真と同じ約束）
        .fullScreenCover(item: $coverCrop) { request in
            CoverCropView(request: request) { data, image, position in
                pendingCover = data
                coverPreview = image
                pickedCoverId = request.photoId
                var kept = request
                kept.position = position
                coverSource = kept
                message = Self.stagedNote
            }
        }
        .onChange(of: coverCrop?.id) { _, open in childOpen = open != nil }
        // アイコンを自分の写真から丸く切り抜く（板 50b）。決めたら見本に入り、保存で反映（カバーと同じ約束）
        .navigationDestination(isPresented: $showAvatarCrop) {
            AvatarCropView(photos: myPhotos.photos, onRetry: loadMyPhotos) { data, image in
                pendingAvatar = data
                avatarPreview = image
                message = Self.stagedNote
            }
        }
        .onChange(of: showAvatarCrop) { _, open in childOpen = open }
        // お礼の知らせは編集を閉じてから（板 53）。積んだ画面へ進んだときは閉じたと数えない
        .onAppear {
            childOpen = false
            ProfileReward.shared.editorOpen = true
        }
        .onDisappear {
            if !childOpen {
                ProfileReward.shared.editorOpen = false
                imageLoad?.cancel()
            }
        }
    }

    /// 欄の並びに、右上の「保存」と戻る前の確かめを付けたもの
    private var editor: some View {
        form
        .viewTypeBoundary()
        .webScreen()
        .navigationTitle(L("プロフィールの編集", "Edit profile"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // **保存は右上**（板）。以前はフォームの一番下にあり、長い画面では見えなかった
            ToolbarItem(placement: .topBarTrailing) {
                if isSaving || preparingImage != nil {
                    ProgressView()
                } else {
                    Button(Labels.Common.save) {
                        // 🔴 **門は押したその場で閉じる。** `isSaving` を Task の中で立てて
                        // いたので、描き直しの前に2回押すと保存が2本走った
                        // （`HighlightEditorView`・`DeleteAccountView` と同じ）
                        guard !isSaving else { return }
                        isSaving = true
                        Task { await save() }
                    }
                    .font(.body.weight(.semibold))
                    // 押せない間は真鍮にしない（明示した色は disabled でも薄くならない）
                    .foregroundStyle(loaded ? WebTheme.accent : WebTheme.muted2)
                    // **読めるまで押させない。** 押せてしまうと、
                    // 空の欄がそのまま「消す」として送られる
                    .disabled(!loaded || preparingImage != nil)
                    .jpWaitingRing(isRereading)
                    .viewTypeBoundary()
                }
            }
        }
        // 写真も含め、保存前の変更を戻る確認に含める。
        // 変えた欄がある間は標準の戻るを隠し、自前の戻るで「保存して戻る／保存せずに戻る」を
        // 確かめる（親しい友達・旅行プランと同じ `unsavedLeaveGuard`）。保存中は
        // 戻らせない（戻れると保存の結果を見届けられない。以前の戻るを隠す門と同じ）
        .unsavedLeaveGuard(leave, isPresented: $showLeaveConfirm, canSave: loaded,
                           message: preparingImage == nil
                               ? L("保存せずに戻ると、直した内容は残りません。",
                                   "If you go back without saving, your edits will be lost.")
                               // 保存しても、準備中の写真は使わない（前に決めた写真があれば、そちらが保存される）
                               : L("準備中の写真は入りません。保存せずに戻ると、直した内容は残りません。",
                                   "The photo still being prepared won't be included. If you go back without saving, your edits will be lost."),
                           onSave: {
                               // 右上の「保存」と同じ門（押したその場で閉じる）。成功したら `save` が閉じる
                               guard loaded, !isSaving else { return }
                               // 準備中の写真はやめて、直した内容だけを保存する（写真の編集と同じ）
                               imageLoad?.cancel()
                               isSaving = true
                               Task { await save() }
                           },
                           onDiscard: {
                               imageLoad?.cancel()
                               dismiss()
                           })
        .alert(L("保存できませんでした", "Couldn't save"),
               isPresented: Binding(get: { saveError != nil },
                                    set: { if !$0 { saveError = nil } })) {
            Button(Labels.Common.close, role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    /// 欄の並び（見本 → 知らせ → 名前など → 輪の色 → BGM → ハイライト → リンク）
    private var form: some View {
        Form {
            previewSection

            // **知らせは見本のすぐ下に出す。** 保存は右上なので、下に出すと失敗しても
            // 「押しても何も起きない」に見える（読めなかった警告も同じ）
            if let message {
                Section {
                    Text(message).font(.callout)
                    // 読めなかったときは、開き直さずにその場で読み直せる
                    if loadFailed {
                        RetryButton(isBusy: isLoading) { Task { await load() } }
                    }
                }
                .listRowBackground(Color.clear)
            }

            // 見本の上から下と同じ順（名前 → @ユーザー名と居住地 → ひとこと → 自己紹介）
            Section {
                labeled(L("表示名", "Display name"), over: PostLimits.overLimitNote(displayName, limit: PostLimits.Profile.displayName),
                        counting: (displayName, PostLimits.Profile.displayName)) {
                    JPTextField("", text: $displayName)
                        .onChange(of: displayName, limitLength($displayName, to: PostLimits.Profile.displayName, loaded: \.displayName))
                }
                labeled(L("ユーザー名", "Username")) {
                    JPTextField(L("半角英数字", "Letters and numbers"), text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                labeled(L("居住地", "Where you're based"), over: PostLimits.overLimitNote(homeLocation, limit: PostLimits.Profile.homeLocation),
                        counting: (homeLocation, PostLimits.Profile.homeLocation)) {
                    JPTextField(L("例: 東京都", "e.g. Tokyo"), text: $homeLocation)
                        .onChange(of: homeLocation, limitLength($homeLocation, to: PostLimits.Profile.homeLocation, loaded: \.homeLocation))
                }
                labeled(L("ひとこと", "Status"), over: PostLimits.overLimitNote(statusText, limit: PostLimits.Profile.statusText),
                        counting: (statusText, PostLimits.Profile.statusText)) {
                    JPTextField(L("短いひとこと", "A short status"), text: $statusText)
                        .onChange(of: statusText, limitLength($statusText, to: PostLimits.Profile.statusText, loaded: \.statusText))
                }
                labeled(L("自己紹介", "Bio"), over: PostLimits.overLimitNote(bio, limit: PostLimits.Profile.bio),
                        counting: (bio, PostLimits.Profile.bio), multiline: true) {
                    // 行数は `bioLines` の注記（owner 2026-10-12: 枠が小さい）
                    JPTextField(L("好きな写真や旅について", "Tell people about your photography and travels"), text: $bio, axis: .vertical)
                        .lineLimit(Self.bioLines)
                        .onChange(of: bio, limitLength($bio, to: PostLimits.Profile.bio, loaded: \.bio))
                }
            }
            .listRowBackground(Color.clear)
            // 2026-12-21 判断（細かい直し 6）: **読めるまで欄を押させない。** 読み込み中や読めなかった間に打った字は、
            // 読めたときに `load()` がサーバーの値で上書きしていた（打ったのに消える）。色と BGM、リンクも同じ
            .disabled(!loaded)

            // アイコンの周りの細い輪の色（見本の顔にすぐ出る）
            Section {
                ThemeColorField(themeColor: $themeColor)
                    .jpBone(isWaiting, width: 88, height: 36)
                    .listRowInsets(EdgeInsets(top: 8, leading: ProfileV2.gutter, bottom: 8, trailing: ProfileV2.gutter))
            }
            .listRowBackground(Color.clear)
            .disabled(!loaded)

            bgmSection
                .disabled(!loaded)

            // ストーリーハイライトの1件目はここから（マイページの列は0件の間は出さない・2026-12-02 札 #794）
            HighlightCreateSection()

            linksSection
                .disabled(!loaded)

            // 2026-11-12 owner 案 A: 「バッジ」の節（名前の横のバッジの行）は外した。入口はマイページの名前の横
            // （飾っていない人には点線の丸・`MyPageNameSlot`）
        }
        .disabled(isSaving)
    }

    /// 画像（アイコン・カバー）を上げられなかったときの文。2026-12-21 判断（細かい直し 10b）: 押すボタンの名前は
    /// 右上のボタンと同じ「保存する」（`Labels.Common.save`）から作る。前は「もう一度『保存』で」とボタンと違う言葉だった
    nonisolated static func imageSaveFailure(name: String, reason: String) -> String {
        L("\(name)を保存できませんでした。保存済みの項目は反映されています。もう一度「\(Labels.Common.save)」で残りを試せます。\n\(reason)",
          "Couldn't save \(name). Completed changes are already applied. Tap \(Labels.Common.save) to retry the remaining changes.\n\(reason)")
    }

    /// 写真を選んだあとの知らせ（見本に入った・保存で反映）
    static var stagedNote: String {
        L("写真を選びました。右上の「保存する」で反映されます。", "Photo selected. Tap Save to apply it.")
    }

    /// いちばん上の見本（`ProfileEditPreview`）。打った内容と選んだ写真がそのまま出る
    private var previewSection: some View {
        Section {
            ProfileEditPreview(
                coverImage: coverPreview,
                coverURL: (userId ?? auth.userId).flatMap { UserProfile.profileAssetURL(userId: $0, suffix: "cover", cacheBust: imageBust) },
                hasCover: hasRemoteCover,
                avatarImage: avatarPreview,
                avatarURL: (userId ?? auth.userId).flatMap { UserProfile.profileAssetURL(userId: $0, suffix: nil, cacheBust: imageBust) },
                name: displayName, username: username, home: homeLocation,
                status: statusText, bio: bio, themeColor: themeColor, songs: ProfileSongs.playable(songs),
                profile: loadedProfile,
                isWaiting: isWaiting,
                disabled: !loaded || isSaving || preparingImage != nil,
                onCover: { showCoverSheet = true },
                onAvatar: {
                    childOpen = true
                    showAvatarCrop = true
                })
            .listRowInsets(EdgeInsets(top: JPSpace.s, leading: ProfileV2.gutter, bottom: JPSpace.s, trailing: ProfileV2.gutter))
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// シートで選んだカバーを、シートが閉じ終わってから行う
    private func runCoverChoice() {
        guard let choice = coverChoice else { return }
        coverChoice = nil
        switch choice {
        case .photo(let photo):
            startStage(photo)
        case .device(let item):
            coverItem = item
        case .adjust:
            if let coverSource { coverCrop = coverSource }
        }
    }

    /// リンク（Instagram・ウェブサイト）。**アプリのページには出ない**ので、見本に無いことが分かるよう下にまとめ、
    /// どこに出るかを一言で書く（ウェブサイトは Web 版の人のページ・`UserProfileClient`）
    private var linksSection: some View {
        Section {
            labeled(L("Instagram", "Instagram"), over: PostLimits.overLimitNote(instagram, limit: PostLimits.Profile.instagram)) {
                JPTextField(L("ユーザー名（@なし）", "Username without @"), text: $instagram)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: instagram, limitLength($instagram, to: PostLimits.Profile.instagram, loaded: \.instagram))
            }
            labeled(L("ウェブサイト", "Website"), over: PostLimits.overLimitNote(website, limit: PostLimits.Profile.website)) {
                JPTextField(L("https://", "https://"), text: $website)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onChange(of: website, limitLength($website, to: PostLimits.Profile.website, loaded: \.website))
            }
        } header: {
            Text(L("リンク", "Links"))
        } footer: {
            Text(L("リンクはアプリのページには出ません。ウェブサイトは Web 版のあなたのページに出ます。",
                   "Links don't show on your page in the app. Your website shows on your web page."))
        }
        .listRowBackground(Color.clear)
    }

    /// 名前の列の幅（板 v2 の `.fr`: 104）。値がどの行でも同じ所から始まる
    nonisolated static let labelColumn: CGFloat = 104
    /// 自己紹介の欄の行数。板は高さ 88（2〜3行）だが、owner（2026-10-12）が「枠が小さい」と言ったので、
    /// 空でも5行分を開け、300字（`PostLimits.Profile.bio`）までは12行まで伸ばす。
    /// 2026-10-17 判断: v2 の行は `labeled` が上下 14 を取るので、欄に余白や最小の高さは足さない
    /// （行数の下限だけで5行分が開く）
    nonisolated static let bioLines: ClosedRange<Int> = 5...12

    /// **上限で止める**（`PostLimits.Profile`）。サーバーは超えたぶんを黙って切るので、
    /// 保存してから縮んでいたことに気づけなかった。止め方は `HighlightEditorView` の名前の欄と同じ
    /// （`PostLimits.limited`: 入れようとした字のほうを削る・UTF-16 の単位で数える）。
    /// **読み込んだ値を入れた回は切らない**（`PostLimits.limitedEdit`）
    private func limitLength(_ text: Binding<String>, to limit: Int,
                             loaded field: KeyPath<ProfileDraft, String>) -> (String, String) -> Void {
        { old, new in
            let kept = PostLimits.limitedEdit(old: old, new: new, limit: limit,
                                              loaded: original?[keyPath: field])
            if kept != new { text.wrappedValue = kept }
        }
    }

    /// 名前と値の2列の行（板 v2 ProfileEdit「名前と値を2列の表にして欄の縁を消した」）。
    /// 左に 104 の名前（13・text-2）、右に値（16）。行は 52 以上・下に白 8% の区切り。
    /// 複数行（自己紹介）は名前を上にそろえる
    /// - Parameter over: 保存されていた値が上限を超えているときの知らせ（`PostLimits.overLimitNote`）。
    ///   超えていなければ nil で、何も出さない
    /// - Parameter counting: 上限で止める欄の今の文と上限。残りが2割を切ったら欄の下に「あと12字」を出す
    ///   （`RemainingCount`・2026-12-21 細かい直し 10。前は黙って打てなくなった）。超えている知らせ（`over`）があればそちらだけ
    private func labeled<Field: View>(_ title: String, over: String? = nil, counting: (text: String, limit: Int)? = nil,
                                      multiline: Bool = false,
                                      @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            HStack(alignment: multiline ? .firstTextBaseline : .center, spacing: 0) {
                Text(title)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .frame(width: Self.labelColumn, alignment: .leading)
                    // 欄そのものに同じ名前を付けてあるので、見出しは読まない（2回読まれる）
                    .accessibilityHidden(true)
                // 見出しは別の Text なので、欄そのものに名前を付ける（無いと読み上げが「テキストフィールド」だけになる）
                field()
                    .font(.callout)
                    .foregroundStyle(WebTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(title)
                    .jpBone(isWaiting, width: 140, height: 16)
            }
            .padding(.vertical, 14)
            .frame(minHeight: JPHeight.row)
            .viewTypeBoundary()
            // **読み込んだ値が上限を超えている欄だけ**、保存で切れることを知らせる（危険の色・12pt）
            if let over {
                Text(over)
                    .font(.caption)
                    .foregroundStyle(WebTheme.danger)
                    .padding(.leading, Self.labelColumn)
                    .padding(.bottom, JPSpace.xs)
            } else if let counting, PostLimits.remainingNote(counting.text, limit: counting.limit) != nil {
                RemainingCount(text: counting.text, limit: counting.limit)
                    .padding(.leading, Self.labelColumn)
                    .padding(.bottom, JPSpace.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: ProfileV2.gutter, bottom: 0, trailing: ProfileV2.gutter))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// 札の中の行（BGM・名前の横）。板 v2 ProfileEdit の BGM の行: 左に真鍮の線の印（黒地の上）、
    /// 15 の名前と 12 の text-3 の説明、右に矢印。64 以上・下に白 8% の区切り
    private func linkRow(title: String, detail: String?, systemImage: String) -> some View {
        HStack(spacing: JPSpace.s) {
            Image(systemName: systemImage)
                .font(.system(size: 18))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                if let detail {
                    Text(detail)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.35))
                .accessibilityHidden(true)
        }
        .frame(minHeight: JPHeight.tallRow)
        .contentShape(Rectangle())
    }

    /// BGM（モック2-9 の「BGM」の行）。**5曲まで**（2026-12-14 owner「マイページの曲5個くらい設定できるようにして欲しい」）。
    /// 並びはマイページのカルーセルの順（いちばん上が最初に出る）。並べ替えは行を長押しして動かすか、行の「…」から。
    /// 外すのは左へスワイプか「…」から。以前は先頭の1曲だけを触り、2曲目以降は Web で並べるしかなかった
    private var bgmSection: some View {
        Section {
            ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                HStack(spacing: 0) {
                    SongRow(song: song)
                    songMenu(index: index, song: song).viewTypeBoundary()
                }
            }
            .onMove { from, to in songs = ProfileSongs.moving(songs, fromOffsets: from, toOffset: to) }
            .onDelete { songs = ProfileSongs.removing(songs, atOffsets: $0) }
            if ProfileSongs.remaining(songs) > 0 {
                Button {
                    showSongPicker = true
                } label: {
                    // 板 v2: 真鍮の音符の行・説明は行の中に
                    linkRow(title: songs.isEmpty ? L("BGM を選ぶ", "Choose BGM") : L("曲を追加", "Add a song"),
                            detail: songs.isEmpty
                                ? L("あなたのページで、30秒の試聴を流せるようになります。5曲まで入れられます。",
                                    "A 30-second preview people can play on your page. Up to 5 songs.")
                                : L("あと\(ProfileSongs.remaining(songs))曲入れられます",
                                    "\(ProfileSongs.remaining(songs)) more can be added"),
                            systemImage: songs.isEmpty ? "music.note" : "plus")
                        .viewTypeBoundary()
                        .jpBone(isWaiting, width: 200, height: 16)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: ProfileV2.gutter, bottom: 0, trailing: ProfileV2.gutter))
                .accessibilityIdentifier("profileEdit.song.add")
            }
        } header: {
            Text(L("BGM", "BGM"))
        } footer: {
            // 曲を選ぶ前の説明は行の中（`linkRow`）。選んだあとはマイページでの見え方をここに
            Text(songs.count > 1
                 ? L("ページでは、左右にスワイプして曲を切り替えられます。いちばん上の曲が最初に出ます。",
                     "On your page, swipe left or right to switch songs. The top song shows first.")
                 : songs.isEmpty ? "" : L("あなたのページで、30秒の試聴を流せます。",
                     "A 30-second preview people can play on your page."))
        }
        .listRowBackground(Color.clear)
        .sheet(isPresented: $showSongPicker) {
            // **包む。** シートは呼び手の `NavigationStack` を引き継がないので、
            // 包まないと見出し・閉じる・検索欄（`searchable`）が出ない
            // （写真の投稿・ストーリーの呼び手は前から包んでいる）
            NavigationStack {
                SongPickerView { picked in
                    songs = ProfileSongs.appending(songs, picked)
                }
            }
        }
        .sheet(item: $songStartTarget) { target in
            NavigationStack {
                // ストーリーの「流し始め」と同じ画面。マイページでは選んだ位置から試聴の終わりまで鳴る
                SongStartSheet(song: target.song, durationSec: ProfileSongs.startWindow, untilEnd: true) { picked in
                    // 並べ替えや外すのと重なっても、同じ曲の所だけを入れ替える
                    guard let index = songs.firstIndex(where: { $0.previewUrl == target.song.previewUrl }) else { return }
                    songs = ProfileSongs.replacing(songs, at: index, with: picked)
                }
            }
            .presentationDetents([.large])
        }
        .sheet(item: $fullLengthTarget) { target in
            NavigationStack {
                // フル尺の動画を付けて、好きな位置を流し始めにする（30秒の試聴はそのまま）
                ProfileSongFullLengthEditor(song: target.song) { updated in
                    guard let index = songs.firstIndex(where: { $0.previewUrl == target.song.previewUrl }) else { return }
                    songs = ProfileSongs.replacing(songs, at: index, with: updated)
                }
            }
            .presentationDetents([.large])
        }
    }

    /// 流し始めを選ぶ曲（`sheet(item:)` に渡す）
    private struct SongStartTarget: Identifiable {
        let song: Photo.Song
        var id: String { song.previewUrl }
    }

    /// 曲の行の「…」: 並べ替えと外す（長押しで動かす・スワイプで外すのと同じ。見えるところにも置く）
    private func songMenu(index: Int, song: Photo.Song) -> some View {
        Menu {
            // 流し始め（好きな部分）。ストーリーの曲のメニューと同じ言い方で、いまの位置を出す
            Button {
                songStartTarget = SongStartTarget(song: song)
            } label: {
                Label(L("流し始め（\(Photo.Song.startLabel(song.startSec))）",
                        "Start point (\(Photo.Song.startLabel(song.startSec)))"), systemImage: "waveform")
            }
            // フル尺（YouTube）。付けると、ページの曲の行に「フル尺」が出る
            Button {
                fullLengthTarget = SongStartTarget(song: song)
            } label: {
                Label(song.youtubeId == nil
                      ? L("フル尺を付ける（YouTube）", "Add full song (YouTube)")
                      : L("フル尺（\(YouTubeLink.startLabel(song.youtubeStart))）",
                          "Full song (\(YouTubeLink.startLabel(song.youtubeStart)))"),
                      systemImage: "play.rectangle")
            }
            if index > 0 {
                Button {
                    songs = ProfileSongs.moving(songs, from: index, to: 0)
                } label: { Label(L("いちばん上にする", "Move to top"), systemImage: "arrow.up.to.line") }
                Button {
                    songs = ProfileSongs.moving(songs, from: index, to: index - 1)
                } label: { Label(L("1つ上へ", "Move up"), systemImage: "arrow.up") }
            }
            if index < songs.count - 1 {
                Button {
                    songs = ProfileSongs.moving(songs, from: index, to: index + 1)
                } label: { Label(L("1つ下へ", "Move down"), systemImage: "arrow.down") }
            }
            Button(role: .destructive) {
                if songs.indices.contains(index) { songs.remove(at: index) }
            } label: { Label(L("この曲を外す", "Remove this song"), systemImage: "minus.circle") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WebTheme.text2)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L("「\(song.title)」の流し始めとフル尺を選ぶ、並べ替える、外す",
                              "Choose the start point or full song, reorder or remove \(song.title)"))
    }

    private func load() async {
        // **読めた後は読み直さない。** タブを替えて戻るなどで `.task` が走り直すと、
        // まだ保存していない入力がサーバーの値で上書きされていた
        guard !loaded else { return }
        isLoading = true
        defer { isLoading = false }
        // 前に読んだ自分の情報（マイページなどが読んだもの）があれば先に出す。欄は読み終えるまで押せないまま（`loaded`）
        if original == nil, let known = MyProfileCache.shared.profile(for: auth.userId) { fill(with: known) }
        guard let profile = try? await environment.profiles.myProfile() else {
            loadFailed = true
            message = L("いまの内容を読み込めませんでした。もう一度試してください（このまま保存すると消えてしまいます）",
                        "Couldn't load your current profile. Please try again (saving now would erase it).")
            return
        }
        if loadFailed {
            loadFailed = false
            message = nil
        }
        fill(with: profile)
        loaded = true
        // カバーが置かれているか（無ければ見本の帯を額縁にする）。待たずに次へ
        let owner = profile.userId
        // UI テストの見本（`-JPPreviewNoCover`）は、マイページと同じくカバーが無い姿で撮る
        Task {
            if PreviewSession.forcesNoCover {
                hasRemoteCover = false
            } else {
                hasRemoteCover = await ProfileImageFromPhoto.exists(userId: owner, kind: .cover)
            }
        }
        // 候補の元（読めなくても編集はできる）
        loadMyPhotos()
    }

    /// まだ何も出せるものが無い（欄を骨組みにする）
    private var isWaiting: Bool { Self.showsBones(isLoading: isLoading, hasContent: original != nil) }

    /// 骨組みを出すのは、読んでいて、手元に前の中身も無い間だけ
    nonisolated static func showsBones(isLoading: Bool, hasContent: Bool) -> Bool { isLoading && !hasContent }

    /// 前に読んだ中身を出したまま読み直している（右上の「保存する」の所に輪を出す）
    private var isRereading: Bool {
        Self.showsRereading(isLoading: isLoading, hasContent: original != nil, loadFailed: loadFailed)
    }

    /// 2026-12-27 判断: 中身が見えているのに欄も「保存する」も押せない間は、待っている理由を1つだけ出す。
    /// 骨組みの間と、「もう一度」の中に輪が出ている間（`loadFailed`）は重ねない
    nonisolated static func showsRereading(isLoading: Bool, hasContent: Bool, loadFailed: Bool) -> Bool {
        isLoading && hasContent && !loadFailed
    }

    /// 読んだ中身を欄に入れる
    private func fill(with profile: UserProfile) {
        userId = profile.userId
        loadedProfile = profile
        var draft = ProfileDraft(profile: profile)
        // 見本の利用者で色の欄を撮るとき（`-JPPreviewThemeColor`・開いた時点の値に入れるので送らない）
        if let color = PreviewSession.themeColorOverride { draft.themeColor = color }
        original = draft
        displayName = draft.displayName
        username = draft.username
        bio = draft.bio
        website = draft.website
        instagram = draft.instagram
        statusText = draft.statusText
        homeLocation = draft.homeLocation
        themeColor = draft.themeColor
        songs = draft.songs
    }

    /// 自分の写真を読む（候補の所の「もう一度」も）
    private func loadMyPhotos() {
        myPhotos.load { [environment] in await ProfileImageFromPhoto.myPhotos(environment: environment) }
    }

    /// いま欄に入っている姿
    private var edited: ProfileDraft {
        ProfileDraft(username: username, displayName: displayName, bio: bio,
                     website: website, instagram: instagram, statusText: statusText,
                     homeLocation: homeLocation, themeColor: themeColor, songs: songs)
    }

    /// 写真も保存待ちの変更として数える。
    private var leave: UnsavedLeave {
        let textChanged = original.map { ProfileDraft.patch(from: $0, to: edited) != nil } ?? false
        return UnsavedLeave.decide(
            hasChanges: textChanged || pendingAvatar != nil || pendingCover != nil,
            isSaving: isSaving
        )
    }

    /// 成功した項目だけを保存済みにする。残りは次の保存で再試行できる。
    private func save() async {
        defer { isSaving = false }
        // 押した人。🔴 **次の人のプロフィールに書かない**（2026-10-17）。
        // 名前の保存のあとにアイコンを上げるので、その間にアカウントが替わると、
        // 前の人が選んだ絵が次の人のアイコンになる（置き場所は今のログインの `profiles/<uid>`）
        let sender = auth.userId
        guard Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
        guard loaded, let original else {
            message = L("いまの内容を読み込めていないので保存できません。上の「もう一度」で読み直してください",
                        "Can't save before your current profile is loaded. Tap Try again above.")
            return
        }

        let draft = edited
        let patch = ProfileDraft.patch(from: original, to: draft)
        guard patch != nil || pendingAvatar != nil || pendingCover != nil else {
            dismiss()
            return
        }
        message = nil

        if let patch {
            do {
                try await environment.profiles.update(patch)
                guard Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
                self.original = draft
                auth.noteProfileChanged()
            } catch {
                guard Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
                saveError = (error as? LocalizedError)?.errorDescription ?? L("もう一度お試しください", "Please try again")
                return
            }
        }

        var uploaded: [ProfileReward.Kind] = []
        // 上がった分のお礼を頼む（#304）。途中で失敗して戻る回も、上がった分は頼む
        defer { claimReward(uploaded, sender: sender) }
        for kind in [ProfileService.ImageKind.avatar, .cover] {
            let data = kind == .avatar ? pendingAvatar : pendingCover
            guard let data else { continue }
            guard Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
            do {
                try await environment.profiles.uploadProfileImage(kind: kind, jpeg: data)
                guard Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
                if kind == .avatar {
                    pendingAvatar = nil
                    avatarPreview = nil
                    uploaded.append(.avatar)
                } else {
                    pendingCover = nil
                    coverPreview = nil
                    uploaded.append(.cover)
                    // いいねの差し出しで、いまのカバーと同じ写真を出さない（端末から選んだら忘れる）
                    CoverOfferStore.shared.noteCoverSet(photoId: pickedCoverId, userId: userId ?? auth.userId)
                }
                if let uid = userId ?? auth.userId {
                    // 顔を替えたら、覚えていた前の顔を捨てる（決まった URL のまま中身が替わる・`FaceImage.forget`）
                    if kind == .avatar { FaceImage.forget(userId: uid, oldToken: ProfileImageVersions.shared.token(for: uid)) }
                    ProfileImageVersions.shared.bump(uid)
                    imageBust = ProfileImageVersions.shared.token(for: uid)
                } else {
                    imageBust = UUID().uuidString
                }
                auth.noteProfileChanged()
            } catch {
                guard Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
                let name = kind == .avatar ? L("アイコン", "Avatar") : L("カバー", "Cover")
                let reason = (error as? LocalizedError)?.errorDescription ?? L("通信を確認してください", "Check your connection")
                saveError = Self.imageSaveFailure(name: name, reason: reason)
                return
            }
        }
        guard Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
        dismiss()
    }

    /// 初めて設定したお礼（#304・`POST /user/trunk/reward`）。知らせは編集を閉じてから `RootView` が出す
    /// 2026-10-18 判断: 頼むのは押した人の分だけ。保存の途中で人が替わったら頼まない
    /// （`trunk.reward` は今のログインの鍵で送るので、替わった人の分として配られてしまう・#274 と同じ守り）
    private func claimReward(_ kinds: [ProfileReward.Kind], sender: String?) {
        guard !kinds.isEmpty, let uid = sender, Self.keepsSave(sender: sender, viewer: auth.userId) else { return }
        let trunk = environment.trunk
        Task {
            await ProfileReward.shared.claim(kinds, userId: uid, available: TrunkAvailability.shared.isAvailable) {
                try await trunk.reward($0)
            }
        }
    }

    /// 写真を準備し始めてよいか。忙しければ理由を出す（黙って選択だけ消すと壊れているように見える）
    private func canStage() -> Bool {
        guard preparingImage != nil || isSaving else { return true }
        message = isSaving
            ? L("保存が終わるまでお待ちください", "Please wait until saving finishes")
            : L("いま準備中です。終わってから選んでください", "Still preparing. Please choose again when it finishes")
        return false
    }

    /// 準備を終えた。やめた回は、戻ってきたとき（別のタブへ移った・保存に失敗して残った）に分かるよう一言残す。
    /// 人が替わった回は「準備しています…」も一言も残さない
    private func finishStaging(owner: String?) {
        preparingImage = nil
        if auth.userId != owner {
            message = nil
        } else if Task.isCancelled {
            message = L("写真の準備をやめました。もう一度選んでください", "We stopped preparing the photo. Please choose it again.")
        }
    }

    /// 戻る前の確かめを出している間は、位置を合わせる画面を上に重ねない（重ねると、どちらかが出ないことがある）。
    /// 「キャンセル」で閉じたら続け、「戻る」を選んだら仕事ごと取り消される
    private func leaveConfirmClosed() async {
        guard showLeaveConfirm else { return }
        while showLeaveConfirm, !Task.isCancelled { try? await Task.sleep(nanoseconds: 100_000_000) }
        // 閉じる動きが終わるまで
        try? await Task.sleep(nanoseconds: 400_000_000)
    }

    /// 候補から選んだ写真を準備し始める
    private func startStage(_ photo: Photo) {
        guard let url = photo.detailImageURL, canStage() else { return }
        preparingImage = .cover
        message = L("カバーを準備しています…", "Preparing cover…")
        imageLoad = Task { await stagePhoto(photo, url: url) }
    }

    /// 端末から選んだ写真を準備し始める
    private func startStage(_ item: PhotosPickerItem?, kind: ProfileService.ImageKind) {
        guard let item else { return }
        // 準備の仕事を持つのは始めた1本だけ（断った回で上書きすると、走っている方を取り消せなくなる）
        guard canStage() else {
            coverItem = nil
            return
        }
        preparingImage = kind
        message = kind == .avatar ? L("アイコンを準備しています…", "Preparing avatar…")
                                  : L("カバーを準備しています…", "Preparing cover…")
        imageLoad = Task { await stage(item, kind: kind) }
    }

    /// 候補から選んだ写真を取り直して、位置を合わせる画面を開く（決めたら見本に入る）
    private func stagePhoto(_ photo: Photo, url: URL) async {
        let owner = auth.userId
        defer { finishStaging(owner: owner) }
        coverSource = nil
        do {
            let data = try await ProfileImageFromPhoto.download(url)
            let display = try await Task.detached(priority: .userInitiated) {
                try CoverCropMath.display(from: data)
            }.value
            await leaveConfirmClosed()
            guard !Task.isCancelled, auth.userId == owner else { return }
            message = nil
            coverCrop = CoverCropRequest(sourceData: data, display: display, photoId: photo.id)
        } catch {
            guard !Task.isCancelled else { return }
            message = (error as? LocalizedError)?.errorDescription ?? L("画像を準備できませんでした", "Couldn't prepare the image")
        }
    }

    /// 保存の答えを書くか。**押した人が、まだその人のときだけ**
    nonisolated static func keepsSave(sender: String?, viewer: String?) -> Bool {
        sender != nil && sender == viewer
    }

    /// 選んだ写真を読んで、見本に入れられる形にする（`PickedPhoto.take`）。読んでいる間に戻った・人が替わったら捨てる
    private func stage(_ item: PhotosPickerItem, kind: ProfileService.ImageKind) async {
        let owner = auth.userId
        defer {
            finishStaging(owner: owner)
            coverItem = nil
        }
        // 新しいカバーを読む前に、前に選んだ元を手放す（2つ同時に持たない）
        if kind == .cover { coverSource = nil }
        await PickedPhoto.take(viewer: { auth.userId }, setReading: { _ in },
                               read: { await PickedPhoto.read(item) },
                               unreadable: { message = L("画像を読み込めませんでした", "Couldn't load the image") },
                               use: { await prepare($0, kind: kind) })
    }

    private func prepare(_ data: Data, kind: ProfileService.ImageKind) async {
        let owner = auth.userId
        do {
            if kind == .cover {
                // カバーは位置を合わせてから（owner 2026-10-28）。切り抜いた絵は `CoverCropMath.render` が
                // `ImagePreparer` と同じ関所（GPS/EXIF を落とせたと確かめたものだけ）を通す
                let display = try await Task.detached(priority: .userInitiated) {
                    try CoverCropMath.display(from: data)
                }.value
                await leaveConfirmClosed()
                guard !Task.isCancelled, auth.userId == owner else { return }
                message = nil
                coverCrop = CoverCropRequest(sourceData: data, display: display, photoId: nil)
                return
            }
            // GPS/EXIF を除去できた JPEG だけをプレビューと送信に使う。
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ImagePreparer.prepare(data: data, fileName: "profile")
            }.value
            guard !Task.isCancelled, auth.userId == owner else { return }
            guard let preview = UIImage(data: prepared.data) else {
                message = L("画像を表示できませんでした", "Couldn't preview the image")
                return
            }
            if kind == .avatar {
                pendingAvatar = prepared.data
                avatarPreview = preview
            } else {
                pendingCover = prepared.data
                coverPreview = preview
            }
            message = Self.stagedNote
        } catch {
            guard !Task.isCancelled else { return }
            message = (error as? LocalizedError)?.errorDescription ?? L("画像を準備できませんでした", "Couldn't prepare the image")
        }
    }
}

extension ProfileEditView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = ProfileEditView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("editor", D.type { (v: V) in v.editor }),
            ("form", D.type { (v: V) in v.form }),
            ("previewSection", D.type { (v: V) in v.previewSection }),
            ("linksSection", D.type { (v: V) in v.linksSection }),
            ("linkRow", D.type { (v: V, a: String, b: String?, c: String) in v.linkRow(title: a, detail: b, systemImage: c) }),
            ("bgmSection", D.type { (v: V) in v.bgmSection }),
            ("songMenu", D.type { (v: V, a: Int, b: Photo.Song) in v.songMenu(index: a, song: b) }),
        ]
    }
}
