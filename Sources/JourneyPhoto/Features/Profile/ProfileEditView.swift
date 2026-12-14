import SwiftUI
import PhotosUI
import UIKit

/// プロフィールの編集。名前・自己紹介・リンクと、アイコン／カバー。
///
/// アーティファクト 32 の写真見本と右上の保存を保ち、
/// 入力欄は基本情報・場所とリンク・ひとこと／テーマ色などに分ける。
struct ProfileEditView: View {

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
    /// いま持っている曲。**丸ごと覚えておく**——Web 版は5曲まで持てるので、
    /// 1曲だけ送ると残りが消える。アプリが触るのは**先頭だけ**
    @State private var songs: [Photo.Song] = []
    @State private var showSongPicker = false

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
    /// 今の内容を読めなかった（「もう一度試す」をその場に出す）
    @State private var loadFailed = false
    /// 読み込んだ時点の欄。🔴 **保存ではこれと比べて、変えた欄だけを送る**
    /// （`ProfileDraft.patch`）——全部送ると、開いている間に別の端末で直した
    /// 表示名・BGM などを開いた時点の値へ巻き戻す
    @State private var original: ProfileDraft?
    @State private var message: String?
    /// 保存の失敗。**アラートで出す**——保存は右上なので、フォームの中に出すと
    /// 下に流していれば上の画面外、上にいれば下の画面外になる
    @State private var saveError: String?
    /// 写真の準備中は保存と戻るを止める。
    @State private var preparingImage: ProfileService.ImageKind?
    /// 変えた欄があるときの戻るの確認（`unsavedLeaveGuard`）
    @State private var showLeaveConfirm = false
    /// 読めたプロフィール
    @State private var loadedProfile: UserProfile?
    // #304（2026-10-18）: アイコン・カバーを自分の写真から
    /// 自分の写真（カバーの候補・アイコンの切り抜きの元）。nil は読み込み中・読めなかった
    @State private var myPhotos: [Photo]?
    @State private var coverSort: CoverCandidates.Sort = .likes
    /// 候補から選んだカバーの写真（端末から選んだら nil）。保存が通ったら「いまのカバー」として覚える
    @State private var pickedCoverId: String?
    /// カバーの位置を合わせる画面（owner 2026-10-28）。写真を選んだ直後と「位置を調整」で開く
    @State private var coverCrop: CoverCropRequest?
    /// この編集の間に選んだカバーの元と、合わせた位置（「位置を調整」で選び直さずに合わせ直すため）。
    /// 2026-10-28 判断: **元の写真はサーバーにも端末にも残さない**（上げるのは切り抜いた絵だけ）。
    /// だから開き直したあとの「位置を調整」は、写真を選び直す流れになる。
    /// 持つのは元の中身（圧縮のまま）と画面用の 1500px の絵だけ。**新しい写真を読む前に手放す**（2つ同時に持たない）
    @State private var coverSource: CoverCropRequest?
    /// いまカバーが置かれているか（HEAD・分からなければ nil）。「位置を調整」を出すかに使う
    @State private var hasRemoteCover: Bool?
    /// アイコンを切り抜く画面（板 50b）
    @State private var showAvatarCrop = false
    /// ほかの人からの見え方（板 50c）
    @State private var showLooks = false
    /// 積んだ画面（切り抜き・見え方）が開いている（その間は「編集を閉じた」と数えない・`ProfileReward.editorOpen`）
    @State private var childOpen = false

    var body: some View {
        Form {
            imagesHeader

            coverPickSection

            // **知らせは上に出す。** 保存は右上なので、下に出すと失敗しても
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

            Section {
                labeled(L("表示名", "Display name"), over: PostLimits.overLimitNote(displayName, limit: PostLimits.Profile.displayName)) {
                    JPTextField("", text: $displayName)
                        .onChange(of: displayName, limitLength($displayName, to: PostLimits.Profile.displayName, loaded: \.displayName))
                }
                labeled(L("ユーザー名", "Username")) {
                    JPTextField(L("半角英数字", "Letters and numbers"), text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                labeled(L("自己紹介", "Bio"), over: PostLimits.overLimitNote(bio, limit: PostLimits.Profile.bio),
                        multiline: true) {
                    // 板の下書き「ひとこと」は付けない——下の演出欄に同じ名前の欄
                    // （statusText）があり、どちらに書くのか紛れる
                    // 行数は `bioLines` の注記（owner 2026-10-12: 枠が小さい）
                    JPTextField(L("好きな写真や旅について", "Tell people about your photography and travels"), text: $bio, axis: .vertical)
                        .lineLimit(Self.bioLines)
                        .onChange(of: bio, limitLength($bio, to: PostLimits.Profile.bio, loaded: \.bio))
                }
            } header: {
                Text(L("基本情報", "About you"))
            }
            .listRowBackground(Color.clear)

            // ストーリーハイライトの1件目はここから（マイページの列は0件の間は出さない・2026-12-02 札 #794）。
            // 基本情報のすぐ下（編集を開いてすぐ見える所・送らずに押せる。確かめ役の指摘で下から上げた）
            HighlightCreateSection()

            looksSection

            Section {
                labeled(L("居住地", "Where you're based"), over: PostLimits.overLimitNote(homeLocation, limit: PostLimits.Profile.homeLocation)) {
                    JPTextField(L("例: 東京都", "e.g. Tokyo"), text: $homeLocation)
                        .onChange(of: homeLocation, limitLength($homeLocation, to: PostLimits.Profile.homeLocation, loaded: \.homeLocation))
                }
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
                Text(L("場所とリンク", "Location and links"))
            }
            .listRowBackground(Color.clear)

            Section {
                labeled(L("ひとこと", "Status"), over: PostLimits.overLimitNote(statusText, limit: PostLimits.Profile.statusText)) {
                    JPTextField(L("短いひとこと", "A short status"), text: $statusText)
                        .onChange(of: statusText, limitLength($statusText, to: PostLimits.Profile.statusText, loaded: \.statusText))
                }
                ThemeColorField(themeColor: $themeColor)
                    .listRowInsets(EdgeInsets(top: 8, leading: ProfileV2.gutter, bottom: 8, trailing: ProfileV2.gutter))
            }
            .listRowBackground(Color.clear)

            bgmSection

            // 2026-11-12 owner 案 A: 「バッジ」の節（名前の横のバッジの行）は外した。入口はマイページの名前の横
            // （飾っていない人には点線の丸・`MyPageNameSlot`）。バッジは「書く」物ではなく「飾る」物なので、
            // 名前や紹介文を書く画面の下の方では見つけにくかった

        }
        .disabled(isSaving)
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
                }
            }
        }
        .overlay { if isLoading { ProgressView() } }
        // 写真も含め、保存前の変更を戻る確認に含める。
        // 変えた欄がある間は標準の戻るを隠し、自前の戻るで「保存して戻る／変更を捨てる」を
        // 確かめる（親しい友達・旅行プランと同じ `unsavedLeaveGuard`）。画像の準備中・保存中は
        // 戻らせない（戻れると保存の結果を見届けられない。以前の戻るを隠す門と同じ）
        .unsavedLeaveGuard(leave, isPresented: $showLeaveConfirm, canSave: loaded,
                           message: L("保存せずに戻ると、直した内容は残りません。",
                                      "If you go back without saving, your edits will be lost."),
                           onSave: {
                               // 右上の「保存」と同じ門（押したその場で閉じる）。成功したら `save` が閉じる
                               guard loaded, !isSaving, preparingImage == nil else { return }
                               isSaving = true
                               Task { await save() }
                           },
                           onDiscard: { dismiss() })
        .alert(L("保存できませんでした", "Couldn't save"),
               isPresented: Binding(get: { saveError != nil },
                                    set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
        .task { await load() }
        .onChange(of: coverItem) { _, item in
            // 選んだ写真の ID は「完了」で決める（キャンセルしたら前の選択のまま）
            Task { await stage(item, kind: .cover) }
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
                message = L("写真を選びました。右上の「保存する」で反映されます。", "Photo selected. Tap Save to apply it.")
            }
        }
        .onChange(of: coverCrop?.id) { _, open in childOpen = open != nil }
        // アイコンを自分の写真から丸く切り抜く（板 50b）。決めたら見本に入り、保存で反映（カバーと同じ約束）
        .navigationDestination(isPresented: $showAvatarCrop) {
            AvatarCropView(photos: myPhotos ?? []) { data, image in
                pendingAvatar = data
                avatarPreview = image
                message = L("写真を選びました。右上の「保存する」で反映されます。", "Photo selected. Tap Save to apply it.")
            }
        }
        .navigationDestination(isPresented: $showLooks) {
            ProfileLooksView(userId: userId ?? auth.userId,
                             name: displayName.isEmpty ? (loadedProfile?.name ?? "") : displayName,
                             username: username.isEmpty ? nil : username,
                             avatarPreview: avatarPreview, coverPreview: coverPreview)
        }
        .onChange(of: showAvatarCrop) { _, open in childOpen = open }
        .onChange(of: showLooks) { _, open in childOpen = open }
        // お礼の知らせは編集を閉じてから（板 53）。積んだ画面へ進んだときは閉じたと数えない
        .onAppear {
            childOpen = false
            ProfileReward.shared.editorOpen = true
        }
        .onDisappear {
            if !childOpen { ProfileReward.shared.editorOpen = false }
        }
    }

    /// カバーにする写真（#304・板 50）。押すと上の帯の見本に入る（保存で反映）
    private var coverPickSection: some View {
        Section {
            CoverPickRow(photos: myPhotos, sort: $coverSort, selectedId: pickedCoverId,
                         disabled: !loaded || isSaving || preparingImage != nil,
                         onPick: { photo in Task { await stagePhoto(photo) } },
                         onPost: { TabRouter.shared.openPost(.photo) })
                .listRowInsets(EdgeInsets(top: JPSpace.s, leading: ProfileV2.gutter, bottom: JPSpace.s, trailing: ProfileV2.gutter))
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// ほかの人からの見え方（#304・板 50c）。人のページとコメントの横の見本
    private var looksSection: some View {
        Section {
            Button {
                childOpen = true
                showLooks = true
            } label: {
                linkRow(title: L("ほかの人からの見え方", "How others see you"),
                        detail: L("人のページ、コメントの横", "Your page and beside comments"), systemImage: "eye")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("profileEdit.looks")
            .listRowInsets(EdgeInsets(top: 0, leading: ProfileV2.gutter, bottom: 0, trailing: ProfileV2.gutter))
        }
        .listRowBackground(Color.clear)
    }

    /// カバーとアイコンの見本（板 v2 ProfileEdit の上端）。**見える場所でそのまま選び直せる**。
    ///
    /// v2: カバーは端 16・高さ 150・角 16 の札で、右下にガラスの「カバーを変える」（写真の上なので白の字）。
    /// アイコンは 84pt を札の下端に 40pt 重ね（黒い 4pt の縁）、右下に白い 28pt のカメラの丸（墨の印・
    /// 黒 3pt の縁）——どこを押せば変わるかを絵で言う
    private var imagesHeader: some View {
        Section {
            ZStack(alignment: .topLeading) {
                // 写真は重ね（overlay）に置く——引き伸ばした写真を直に包むと、横長の
                // カバーで行の幅が画面より広くなる（写真の詳細で踏んだのと同じ）
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.coverHeight)
                    .overlay {
                        if let coverPreview {
                            Image(uiImage: coverPreview).resizable().scaledToFill()
                        } else {
                            RemoteImage(url: (userId ?? auth.userId).flatMap { UserProfile.profileAssetURL(userId: $0, suffix: "cover", cacheBust: imageBust) })
                        }
                    }
                    .background(WebTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
                    .overlay(alignment: .topTrailing) {
                        if coverSource != nil || hasRemoteCover == true {
                            adjustCoverButton
                                .padding(.trailing, 10)
                                .padding(.top, 6)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        PhotosPicker(selection: $coverItem, matching: .images) {
                            // 板 50: 候補（下の「カバーにする写真」）のほかの写真から選ぶ口
                            CoverGlassLabel(title: L("ほかの写真から", "Other photos"), systemImage: "photo")
                        }
                        // **行の中に押せるものが2つある。** 既定の形だと行全体が
                        // 1つのボタンになり、押した方と違う選択が開く（`ThemeColorField` と同じ手当て）
                        .buttonStyle(.borderless)
                        // 保存中・写真の準備中は選ばせない
                        .disabled(!loaded || isSaving || preparingImage != nil)
                        .padding(.trailing, 10)
                        .padding(.bottom, 6)
                    }
                Button {
                    childOpen = true
                    showAvatarCrop = true
                } label: {
                    Group {
                        if let avatarPreview {
                            Image(uiImage: avatarPreview).resizable().scaledToFill()
                        } else {
                            FaceImage(url: (userId ?? auth.userId).flatMap { UserProfile.profileAssetURL(userId: $0, suffix: nil, cacheBust: imageBust) },
                                      name: displayName, username: username)
                        }
                    }
                        .frame(width: Self.avatarSide, height: Self.avatarSide)
                        .background(WebTheme.card)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.black, lineWidth: ProfileCover.cutoutWidth)
                            .padding(-ProfileCover.cutoutWidth))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(WebTheme.accentText)
                                .frame(width: 28, height: 28)
                                .background(Color.white, in: Circle())
                                .overlay(Circle().strokeBorder(Color.black, lineWidth: 3).padding(-3))
                                .offset(x: 2, y: 2)
                        }
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(!loaded || isSaving || preparingImage != nil)
                .accessibilityLabel(L("アイコンを変える", "Change avatar"))
                .accessibilityIdentifier("profileEdit.avatar")
                .padding(.leading, JPSpace.m)
                .padding(.top, Self.coverHeight - 40)
            }
            .frame(height: Self.coverHeight - 40 + Self.avatarSide + ProfileCover.cutoutWidth, alignment: .top)
        } footer: {
            Text(L("写真、文字、BGMは右上の「保存する」で反映されます。バッジは選択画面で決定します。",
                   "Save photos, text and BGM with the button above. Confirm badges on their selection screen."))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: ProfileV2.gutter, bottom: 0, trailing: ProfileV2.gutter))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// カバーの「位置を調整」（owner 2026-10-28）。写真の上なのでガラスに白の字（「ほかの写真から」と同じ形）。
    /// この編集の間に選んだ元があれば、その元で合わせ直す。**無ければ写真を選び直す**——上げたカバーは
    /// 切り抜いたあとの絵で、元の写真は手元に無い（`coverSource` の注記）
    @ViewBuilder
    private var adjustCoverButton: some View {
        Group {
            if let coverSource {
                Button { coverCrop = coverSource } label: {
                    CoverGlassLabel(title: L("位置を調整", "Adjust"), systemImage: "crop")
                }
            } else {
                PhotosPicker(selection: $coverItem, matching: .images) {
                    CoverGlassLabel(title: L("位置を調整", "Adjust"), systemImage: "crop")
                }
                    .accessibilityHint(L("写真を選び直して、帯に映る範囲を合わせます",
                                         "Choose the photo again to set what shows in the cover"))
            }
        }
        .buttonStyle(.borderless)
        .disabled(!loaded || isSaving || preparingImage != nil)
        .accessibilityIdentifier("profileEdit.coverAdjust")
    }

    /// 板 v2 ProfileEdit: カバーの札の高さ 150・アイコン 84
    nonisolated static let coverHeight: CGFloat = 150
    nonisolated static let avatarSide: CGFloat = 84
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
    private func labeled<Field: View>(_ title: String, over: String? = nil, multiline: Bool = false,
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
            }
            .padding(.vertical, 14)
            .frame(minHeight: JPHeight.row)
            // **読み込んだ値が上限を超えている欄だけ**、保存で切れることを知らせる（危険の色・12pt）
            if let over {
                Text(over)
                    .font(.caption)
                    .foregroundStyle(WebTheme.danger)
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
                    songMenu(index: index, song: song)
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
                                ? L("30秒の試聴が、あなたのマイページで流せるようになります。5曲まで入れられます。",
                                    "A 30-second preview people can play on your page. Up to 5 songs.")
                                : L("あと\(ProfileSongs.remaining(songs))曲入れられます",
                                    "\(ProfileSongs.remaining(songs)) more can be added"),
                            systemImage: songs.isEmpty ? "music.note" : "plus")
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
                 ? L("マイページでは、左右にスワイプして曲を切り替えられます。いちばん上の曲が最初に出ます。",
                     "On your page, swipe left or right to switch songs. The top song shows first.")
                 : songs.isEmpty ? "" : L("30秒の試聴が、あなたのマイページで流せるようになります。",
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
    }

    /// 曲の行の「…」: 並べ替えと外す（長押しで動かす・スワイプで外すのと同じ。見えるところにも置く）
    private func songMenu(index: Int, song: Photo.Song) -> some View {
        Menu {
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
        .accessibilityLabel(L("「\(song.title)」を並べ替える、外す", "Reorder or remove \(song.title)"))
    }

    private func load() async {
        // **読めた後は読み直さない。** タブを替えて戻るなどで `.task` が走り直すと、
        // まだ保存していない入力がサーバーの値で上書きされていた
        guard !loaded else { return }
        isLoading = true
        defer { isLoading = false }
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
        loaded = true
        // カバーが置かれているか（「位置を調整」を出すか）。待たずに次へ
        let owner = profile.userId
        Task { hasRemoteCover = await ProfileImageFromPhoto.exists(userId: owner, kind: .cover) }
        // 候補の元（読めなくても編集はできる。候補の節が出ないだけ）
        myPhotos = await ProfileImageFromPhoto.myPhotos(environment: environment) ?? []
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
            isSaving: isSaving || preparingImage != nil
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
            message = L("いまの内容を読み込めていないので保存できません。上の「もう一度試す」で読み直してください",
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
                saveError = L("\(name)を保存できませんでした。保存済みの項目は反映されています。もう一度「保存」で残りを試せます。\n\(reason)",
                              "Couldn't save \(name). Completed changes are already applied. Tap Save to retry the remaining changes.\n\(reason)")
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

    /// 候補から選んだ写真を取り直して、位置を合わせる画面を開く（決めたら見本に入る）
    private func stagePhoto(_ photo: Photo) async {
        guard let url = photo.detailImageURL else { return }
        guard preparingImage == nil, !isSaving else {
            message = isSaving
                ? L("保存が終わるまでお待ちください", "Please wait until saving finishes")
                : L("いま準備中です。終わってから選んでください", "Still preparing. Please choose again when it finishes")
            return
        }
        preparingImage = .cover
        message = L("カバーを準備しています…", "Preparing cover…")
        defer { preparingImage = nil }
        coverSource = nil
        do {
            let data = try await ProfileImageFromPhoto.download(url)
            let display = try await Task.detached(priority: .userInitiated) {
                try CoverCropMath.display(from: data)
            }.value
            message = nil
            coverCrop = CoverCropRequest(sourceData: data, display: display, photoId: photo.id)
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? L("画像を準備できませんでした", "Couldn't prepare the image")
        }
    }

    /// 保存の答えを書くか。**押した人が、まだその人のときだけ**
    nonisolated static func keepsSave(sender: String?, viewer: String?) -> Bool {
        sender != nil && sender == viewer
    }

    private func stage(_ item: PhotosPickerItem?, kind: ProfileService.ImageKind) async {
        guard let item else { return }
        guard preparingImage == nil, !isSaving else {
            coverItem = nil
            // 黙って選択だけ消すと壊れているように見える——忙しい理由を出す
            message = isSaving
                ? L("保存が終わるまでお待ちください", "Please wait until saving finishes")
                : L("いま準備中です。終わってから選んでください", "Still preparing. Please choose again when it finishes")
            return
        }
        preparingImage = kind
        message = kind == .avatar ? L("アイコンを準備しています…", "Preparing avatar…")
                                  : L("カバーを準備しています…", "Preparing cover…")
        defer {
            preparingImage = nil
            coverItem = nil
        }
        // 新しいカバーを読む前に、前に選んだ元を手放す（2つ同時に持たない）
        if kind == .cover { coverSource = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                message = L("画像を読み込めませんでした", "Couldn't load the image")
                return
            }
            if kind == .cover {
                // カバーは位置を合わせてから（owner 2026-10-28）。切り抜いた絵は `CoverCropMath.render` が
                // `ImagePreparer` と同じ関所（GPS/EXIF を落とせたと確かめたものだけ）を通す
                let display = try await Task.detached(priority: .userInitiated) {
                    try CoverCropMath.display(from: data)
                }.value
                message = nil
                coverCrop = CoverCropRequest(sourceData: data, display: display, photoId: nil)
                return
            }
            // GPS/EXIF を除去できた JPEG だけをプレビューと送信に使う。
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ImagePreparer.prepare(data: data, fileName: "profile")
            }.value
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
            message = L("写真を選びました。右上の「保存する」で反映されます。",
                        "Photo selected. Tap Save to apply it.")
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? L("画像を準備できませんでした", "Couldn't prepare the image")
        }
    }
}


/// 写真の上に置く、ガラスに白の字の小さな札（カバーの「ほかの写真から」「位置を調整」）。
/// 2026-11-25（Swift 6）: Xcode 27 の `PhotosPicker` は見出しの閉包をメインアクタの外で作るので、
/// ガラス（`jpGlass`・メインアクタ）は body で組む。見た目は前と同じ
private struct CoverGlassLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(JPFont.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.foreground)
            .padding(.horizontal, 14)
            .frame(minHeight: JPHeight.inlineButton)
            .jpGlass(in: Capsule())
            // 見た目は 36pt、押せる高さは 44pt
            .padding(.vertical, ProfileV2.tapSlack(visible: JPHeight.inlineButton))
            .contentShape(Rectangle())
    }
}
