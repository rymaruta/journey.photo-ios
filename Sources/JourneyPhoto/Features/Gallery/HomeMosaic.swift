import SwiftUI

/// ホームの写真の並び（板 01c）。
///
/// **大きく1枚 → 2枚 → 2枚 の繰り返し**（`EditorialLayout` と同じリズム）を、
/// 端から端まで・隙間 4pt・角なしで組む。撮影地と撮った人は写真の上に重ね、
/// いいねは右下の黒い丸で押せる。
///
/// 以前は縦1列の札（作者・写真・題・説明・タグ・4つの操作）だった
/// （提案の絵・2026-09-21）。owner の「ホームをアーティファクト通りに・
/// 主に写真の表示部分」（2026-09-26）で板 01c の組みにした。
/// 題・説明・保存・共有・フォロー・通報・ブロックは写真の詳細にある。
/// 2026-12-11 判断（札 #875・12-02 の決定「ホームの写真の札の『…』を外す」）: 札ごとの「…」（通報・ブロック）は外した。
/// 写真の上に重ねる丸を減らす（写真が主役）。通報とブロックは写真の詳細の「…」から（審査 1.2 の道は詳細に残る）
struct HomeMosaic: View {

    let groups: [PhotoGroups.Group]
    /// 並びの最後の段に置くもの（「新着」の続きを読む目印・#426）。**この遅れて作る並びの中に置く**——画面に
    /// 入ったときだけ作られるので、目印の `onAppear` が下まで送ったときだけ走る
    var footer: AnyView? = nil
    /// `footer` の中身を決める値（`==` が比べる・`AnyView` は比べられない）。**`footer` を渡すときは必ず一緒に渡す**
    /// （2026-12-14 軽量化・札 #899）
    var footerState: HomeFeedFooterState? = nil
    /// 「あなたの投稿」の枠と札を付ける写真の id（投稿の前のプレビューだけ・札 #409）。ふだんは空
    var marked: Set<String> = []
    /// **はじめての投稿**の写真の id（札に印を出す・`HomeFreshMix.firstPostPhotoIds`・札 #537 案1）
    var firstPostIds: Set<String> = []

    /// 段どうし・段の中の隙間（板: 4px）
    private let gap: CGFloat = JPSpace.xxs

    /// **v2（2026-10-14・Main の板）: 写真は端 8 まで広げ、角 14 で丸める。**
    /// 板の付箋「フィードの1枚目は端 8 まで広げ」。ほかの中身（札・タブ）は端 16 なので、
    /// 写真だけが一段外へ出て主役に見える。1枚目だけ 8 にすると2段目から端が揃わないので、
    /// 並び全体を 8 にした（2026-10-14 判断）
    nonisolated static let edge: CGFloat = JPSpace.xs
    /// 写真の角（v2 の radius-m・写真の札）
    nonisolated static let corner: CGFloat = JPRadius.m
    /// 撮った人の行の右の余白（右下のいいねの丸を避ける・丸は見た目 32、外に 6 の当たり）
    nonisolated static let likeClearance: CGFloat = 70
    /// 撮影地の行の右の余白（2行目がいいねの丸の上の端にかかっても重ならない幅・丸 32 と外の 6 と間 6）
    nonisolated static let placeClearance: CGFloat = 44

    var body: some View {
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        let _ = PerfRecorder.shared.hit("home.mosaic.body")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07）
        let byCover = Dictionary(groups.map { ($0.cover.id, $0) }, uniquingKeysWith: { first, _ in first })
        LazyVStack(spacing: gap) {
            ForEach(EditorialLayout.rows(groups.map(\.cover))) { row in
                switch row {
                case .hero(let photo):
                    tile(photo, byCover: byCover, large: true)
                case .pair(let first, let second):
                    if let second {
                        HStack(spacing: gap) {
                            tile(first, byCover: byCover, large: false)
                            tile(second, byCover: byCover, large: false)
                        }
                    } else {
                        // **相方が無い段は1枚で横いっぱい**（半分だけ写真がある段を作らない）
                        tile(first, byCover: byCover, large: true)
                    }
                }
            }
            if let footer { footer }
        }
        .padding(.horizontal, Self.edge)
        // 押した札から写真の詳細が広がる（`PhotoZoom`）。**ホームの札は1つの投稿に1つ**（束の2枚目以降は札を持たない）ので、
        // 閉じるときはいつも開いた札へ戻る。並びは渡さない（並びが伸びるたびに札の環境を変えて描き直させない・`HomeFeedTile` の `==`）
        .photoZoomScope([])
    }

    @ViewBuilder
    private func tile(_ photo: Photo, byCover: [String: PhotoGroups.Group], large: Bool) -> some View {
        let group = byCover[photo.id]
        HomeFeedTile(photo: photo, siblings: group?.photos ?? [photo], large: large,
                     isFirstPost: firstPostIds.contains(photo.id),
                     marksAsYours: marked.contains(photo.id))
            // 並びが描き直されただけでは、札を描き直さない（`HomeFeedTile` の `==`・2026-11-26 判断）
            .equatable()
    }
}

/// ホームの並びを、**ホーム（`GalleryView`）が描き直されただけでは描き直さない**（2026-12-14 軽量化・札 #899）。
///
/// ホームは続きの目印を `AnyView` で渡すので、SwiftUI の比べ方ではいつも「違う」になり、ホームの body のたびに並びの body
/// （束の索引と段の組み）を作り直していた。比べるのは、描く中身を変える値だけにする。目印の中身は `footerState` で比べる
extension HomeMosaic: Equatable {
    nonisolated static func == (lhs: HomeMosaic, rhs: HomeMosaic) -> Bool {
        let same = lhs.drawnInputs == rhs.drawnInputs
        // 違ったら、どの値が違ったかを数える（UI テストのときだけ・`PerfChangeLog.noteDifferences`）
        if !same { PerfChangeLog.noteDifferences("HomeMosaic", lhs.drawnInputs, rhs.drawnInputs) }
        return same
    }

    /// 親から渡される値のうち、描く中身を変えるもの
    nonisolated var drawnInputs: HomeMosaicInputs {
        HomeMosaicInputs(groups: groups, footerState: footerState, marked: marked, firstPostIds: firstPostIds)
    }
}

/// ホームの並びが親から受け取る値のうち、描く中身を変えるもの（`HomeMosaic` の `==` が比べる・`AnyView` は入れない）
struct HomeMosaicInputs: Equatable {
    let groups: [PhotoGroups.Group]
    let footerState: HomeFeedFooterState?
    let marked: Set<String>
    let firstPostIds: Set<String>
}

/// ホームの札を、**並び（`HomeMosaic`）が描き直されただけでは描き直さない**（2026-11-26 判断・アプリを軽く）。
///
/// **数（Mac run 1804・`testUsageSurveyProbe`）**: ホームの外側が描き直されるたびに、並びの `HomeMosaic.@self` が起き
/// （ホームを速く送る 15 回・写真の詳細の往復 38 回・DM 14 回）、画面に出ている札の body がその数だけ評価し直されていた
/// （`chg.HomeFeedTile.@self` が 172・154・56 回）。引き金は、ホームが毎回新しく作る閉じた処理（当時の通報の口。比べられず、
/// いつも「違う」になる）。札の body は読み上げの文（撮影地・名前・何分前の日付の読み）を毎回作る。
///
/// 比べるのは、描く中身を変える値だけにする。札自身の状態（`@EnvironmentObject` のログイン）が
/// 変わったときは、今までどおり描き直す
extension HomeFeedTile: Equatable {
    nonisolated static func == (lhs: HomeFeedTile, rhs: HomeFeedTile) -> Bool {
        let same = lhs.drawnInputs == rhs.drawnInputs
        // 違ったら、どの値が違ったかを数える（UI テストのときだけ・2026-11-28 札 #594 の2回目の事実取り）
        if !same { PerfChangeLog.noteDifferences("HomeFeedTile", lhs.drawnInputs, rhs.drawnInputs) }
        return same
    }

    /// 親から渡される値のうち、描く中身を変えるもの
    nonisolated var drawnInputs: HomeFeedTileInputs {
        HomeFeedTileInputs(photo: photo, siblings: siblings, large: large, isFirstPost: isFirstPost,
                           marksAsYours: marksAsYours)
    }
}

/// ホームの札が親から受け取る値のうち、描く中身を変えるもの（`HomeFeedTile` の `==` が比べる・閉じた処理は入れない）
struct HomeFeedTileInputs: Equatable {
    let photo: Photo
    let siblings: [Photo]
    let large: Bool
    let isFirstPost: Bool
    let marksAsYours: Bool
}

/// ホームの1枚（板 01c）。写真・撮影地と撮った人の重ね・右下のいいね・複数枚の印
struct HomeFeedTile: View {

    let photo: Photo
    /// 同じ投稿の写真（`photo` を含む）。2枚以上なら右上に印
    var siblings: [Photo] = []
    /// 大きい段（16:9・撮影地 22pt・投稿した時期も出す）か、2枚の段（1:1・18pt）か
    var large = false
    /// その人の**はじめての投稿**か（72 時間だけ・`HomeFreshMix.firstPostPhotoIds`）。左上に印を出す
    var isFirstPost = false
    /// 投稿の前のプレビューで、今回の投稿の札に白 2pt の枠と「あなたの投稿」の札を付ける（札 #409・模型どおり）。
    /// 写真の上なので白。**プレビューの中だけの印**で、ふだんのホームでは付かない
    var marksAsYours = false

    /// **札そのものが見る store はログインだけ**（読み上げの操作の「ストーリーで紹介」を出すか・2026-10-28 判断・重さの直し）。
    /// いいね（`FavoritesStore`・`LikeCountStore`）は、それを使う小さな部品
    /// （`HomeTileLikeButton`）だけが見る。以前は札が全部を見ていたので、どこかで
    /// ♥を1つ押すたびに、ホームに並ぶ札が全部描き直されていた
    @EnvironmentObject private var auth: AuthStore
    /// 写真を2回たたいた回数（右下のいいねに渡す。付けるだけで外さない）
    @State private var doubleTaps = 0
    /// 読み上げの「保存」「送る」をログインしていない間に選んだときのログインの案内（いいねと同じ `SignInPrompt`）
    @State private var signInAsk: SignInRequest?
    @State private var signInOpen: SignInRequest?
    var body: some View {
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        let _ = PerfRecorder.shared.hit("home.tile.body")
        ZStack(alignment: .bottomTrailing) {
            PhotoZoomLink(photo: photo, corner: HomeMosaic.corner) {
                PhotoDetailView(photo: photo, context: siblings.isEmpty ? [photo] : siblings)
            } label: {
                Color.clear
                    .aspectRatio(large ? 16.0 / 9.0 : 1, contentMode: .fit)
                    .overlay {
                        if large {
                            // 2026-10-21 判断: 大きい枠は**枠の大きさ×画面の倍率まで縮めて**読む（`DownsampledRemoteImage`）。
                            // `RemoteImage`（`AsyncImage`）は 1920px の元を縮めずに展開し、ホームを流すと段ごとに
                            // 約 11MB を抱えた。敷き方は `.fill` で、写真の縦横比から「枠を覆う大きさ」を出すので、
                            // 縦長の写真でもぼやけない（縦横比が無い写真は上限で読む）
                            // 読めなかったら押して読み直せる（2026-12-21・`allowsManualRetry`）
                            DownsampledRemoteImage(url: photo.detailImageURL, contentMode: .fill,
                                                   aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                                   alignment: photo.gridAlignment, allowsManualRetry: true)
                        } else {
                            DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                                   aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                                   alignment: photo.gridAlignment,
                                                   appearAnimation: .easeOut(duration: 0.15), allowsManualRetry: true)
                        }
                    }
                    .overlay(alignment: .bottomLeading) { caption }
                    .overlay(alignment: .topLeading) { firstPostMark }
                    .overlay(alignment: .topTrailing) { multipleMark }
                    .overlay(alignment: .topLeading) {
                        if marksAsYours { yoursMark }
                    }
                    // v2: 角 14（`HomeMosaic.corner`）。下の暗がりも同じ角で切る
                    .clipShape(RoundedRectangle(cornerRadius: HomeMosaic.corner))
                    .contentShape(RoundedRectangle(cornerRadius: HomeMosaic.corner))
                    .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            // 長押しのメニューに「リンクを送る」（最高の案 18i・2026-12-21 判断）。**送るのはページの URL だけ**で、
            // 画像は渡さない（他人の写真はその人のもの）。公開の範囲を絞った写真と下書きは Web で開けないので出さない
            .contextMenu {
                if let url = HomeTileText.shareURL(photo) {
                    ShareLink(item: url) { Label(HomeTileText.menuShareLink, systemImage: "link") }
                }
            }
            // 2回たたくといいね（案1・2026-12-11）。**付けるだけで、外さない**（`DoubleTapLike` と同じ約束）。
            // 1回押しは、2回押しが成り立たなかったときに詳細を開く（写真の詳細の `PinchToMapHero` と同じ形）
            .highPriorityGesture(TapGesture(count: 2).onEnded { doubleTaps += 1 })
            // 2回押しのいいねは、読み上げでは名前の付いた操作で届ける
            .accessibilityAction(named: L("いいね", "Like")) { doubleTaps += 1 }
            // 絵の上の文字（撮影地・撮った人・複数枚の印）も読む。題だけにすると、
            // 題のある写真では**画面に出ている撮影地と名前が読まれない**
            .accessibilityLabel(PostPreview.spokenTile(yours: marksAsYours, HomeTileText.readout(
                base: photo.accessibilityText,
                place: HomeTileText.place(photo.location),
                byline: byline,
                multiple: siblings.count > 1 ? L("複数枚の投稿", "Multiple photos") : nil,
                firstPost: isFirstPost ? HomeTileText.firstPost : nil)))
            // **実機の絵の道しるべ。** 「一覧の1枚目」を位置で探すと、
            // 今日のテーマの「参加する」に当たって**ログイン画面を
            // 『写真の詳細』として撮って**いた（run 49 の絵で判明）
            .accessibilityIdentifier("feed.photo")
            // UI テストのときだけ: どの写真の札か（`home.feed.probe` の `newestOtherId` と突き合わせる）。ふだんは空＝値なし
            .accessibilityValue(PreviewSession.feedProbe ? photo.id : "")
            // 読み上げの操作: 写真の操作の一覧に「とっておく・送る・ストーリーで紹介」（`PhotoLiftOverlay` が実行する）
            .accessibilityAction(named: L("保存", "Save")) { liftByAction(.save) }
            .accessibilityAction(named: L("送る", "Send")) { liftByAction(nil) }
            // ストーリーで紹介は自分の写真だけ（2026-11-12 判断・`PhotoLift.allowsStory`）
            .modifier(HomeTileStoryAction(enabled: PhotoLift.allowsStory(ownerId: ownerId, me: auth.userId)) {
                liftByAction(.story)
            })

            HomeTileLikeButton(photo: photo, doubleTaps: doubleTaps)
        }
        .signInPrompt(ask: $signInAsk, open: $signInOpen,
                      onSignedIn: { SignInReactions.shared.handOver($0, me: auth.userId) })
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeFeedTile
        typealias D = ViewTypeDepth
        return [
            ("HomeFeedTile.body", V.Body.self),
            ("HomeFeedTile.caption", D.type { (v: V) in v.caption }),
            ("HomeFeedTile.yoursMark", D.type { (v: V) in v.yoursMark }),
            ("HomeFeedTile.firstPostMark", D.type { (v: V) in v.firstPostMark }),
        ]
    }

    /// 「あなたの投稿」の枠と札（`marksAsYours`）。札は左上・黒 60% の地に白の 12pt（マイページの「非公開」の札と同じ形）
    private var yoursMark: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: HomeMosaic.corner)
                .strokeBorder(Color.white, lineWidth: CGFloat(PostPreview.yoursFrameWidth))
            Text(PostPreview.yoursTag)
                .font(JPFont.caption.weight(.semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, JPSpace.xs)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.6), in: Capsule())
                .padding(JPSpace.xs)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 読み上げの操作から（指を使わない道）。行き先を直に選ぶ（送るは顔の段を開く）
    private func liftByAction(_ target: PhotoLift.Target?) {
        // 2026-12-21 判断: ログインしていない間は、黙って何もしないのをやめ、いいねと同じくログインの案内を出す
        // （起動直後の確認中は出さない・`SignInPrompt.request`）
        guard auth.userId != nil else {
            signInAsk = Self.liftSignInRequest(target, photoId: photo.id, userId: auth.userId, isResolving: auth.isResolving)
            return
        }
        let center = PhotoLiftCenter.shared
        switch target {
        case nil:
            center.openFaces(for: photo)
        case let target?:
            center.choose(photo, target: target)
        }
    }

    /// 読み上げの「保存」「送る」を、ログインしていない間に選んだときの案内。ログイン済みと確認中は nil。
    /// 保存はログインのあとに済ませる（`SignInReactions`）。送るは相手を選ぶ操作なので、続きは持たない
    nonisolated static func liftSignInRequest(_ target: PhotoLift.Target?, photoId: String, userId: String?,
                                              isResolving: Bool) -> SignInRequest? {
        if target == .save {
            return SignInPrompt.request(SignInPrompt.save, signUpReason: SignInPrompt.saveSignUp, followUp: .save(photoId: photoId),
                                        userId: userId, isResolving: isResolving)
        }
        return SignInPrompt.request(L("写真を送るにはログインしてください", "Sign in to send photos"),
                                    signUpReason: L("登録すると、写真を送れます", "Sign up to send photos"),
                                    userId: userId, isResolving: isResolving)
    }

    /// **`userId` が無く `uploadedBy` だけの写真もある**（詳細の `ownerId` と同じ読み方）
    private var ownerId: String? { photo.userId ?? photo.uploadedBy }

    private var byline: String {
        HomeTileText.byline(author: AuthorName.shown(profile: nil, photoDisplayName: photo.displayName),
                            ago: large ? RelativeTime.ago(photo.createdAt) : nil)
    }

    /// 撮影地と撮った人（板: 明朝の撮影地、その下に 11pt。本文系の最小に合わせて 12pt）。**撮影地が無い写真は
    /// 文字を重ねず、下を薄く暗くするだけ**（いいねの丸を読ませるため）
    @ViewBuilder
    private var caption: some View {
        let place = HomeTileText.place(photo.location)
        if !place.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                // 写真の上は白だけ（CLAUDE.md）。明朝は字の段の 22（大きい段）と 18（2枚の段・明朝の下限）
                // 2026-12-21 判断: 撮影地は右端まで使い、2行まで（2枚並びで5、6字で切れていた）。
                // 撮った人の行は丸と同じ高さなので 70 空け、撮影地の行は丸の幅だけ（44）空ける
                Text(place)
                    .font(large ? JPFont.cardTitle : JPFont.rowTitle)
                    .foregroundStyle(Color.white)
                    .shadow(color: Color.black.opacity(0.4), radius: 4, x: 0, y: 1)
                    .lineLimit(2)
                    .padding(.trailing, HomeMosaic.placeClearance)
                // 写真の上の副文は透過の白（不透明の灰は明るい写真の上で沈む・`WebTheme.muted2` の注記）
                Text(byline)
                    .font(large ? JPFont.footnote : JPFont.caption)
                    .foregroundStyle(WebTheme.muted)
                    .lineLimit(1)
                    // いいねの丸と重ならないよう右を空ける
                    .padding(.trailing, HomeMosaic.likeClearance)
            }
            .padding(.leading, JPSpace.m)
            .padding(.bottom, JPSpace.m)
            .padding(.top, JPSpace.emptyTop)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(stops: [
                    .init(color: Color.black.opacity(0), location: 0),
                    .init(color: Color.black.opacity(0.78), location: 0.6),
                    .init(color: Color.black.opacity(0.78), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .allowsHitTesting(false)
            .viewTypeBoundary()
        } else {
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.55)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 56)
                .allowsHitTesting(false)
                .viewTypeBoundary()
        }
    }

    /// **はじめての投稿**の印（札 #537 案1・2026-11-15 判断）。初めて載せた人の1枚に、見る人が気づいて反応を返せるように。
    ///
    /// 形はデザインの板（XN38・DesignSystem「ガラス（写真、地図の上）: 黒 55%＋ぼかし 18＋白 10% の縁」）の
    /// **ガラスの札**（`jpGlass`）。写真の上なので字は**白だけ**（板「写真の上には白しか置かない」・真鍮は沈む）。
    /// 字は 12pt の太字（本文系の最小・板の Caption）、高さ 24、左上の角から 8（右上の複数枚の印と同じ間）。
    /// 押すものではない（押す回数は増えない）。読み上げは札の1つの読み上げに入れる（`HomeTileText.readout`）。
    /// Web の `HomeMosaic.tsx` の `home-first-post` と同じ言葉と形
    @ViewBuilder
    private var firstPostMark: some View {
        if isFirstPost {
            Text(HomeTileText.firstPost)
                .font(JPFont.caption.weight(.semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, HomeTileText.firstPostInset)
                .frame(height: HomeTileText.firstPostHeight)
                .jpGlass(in: Capsule())
                .padding(JPSpace.xs)
                // 読み上げは札の1つの読み上げに入れてある（UI テストも札の読み上げで探す）
                .accessibilityHidden(true)
        }
    }

    /// 複数枚の印（板: 右上の重なった四角）
    @ViewBuilder
    private var multipleMark: some View {
        if siblings.count > 1 {
            Image(systemName: "square.on.square")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white)
                .shadow(color: Color.black.opacity(0.5), radius: 3)
                .padding(8)
                .accessibilityLabel(L("複数枚の投稿", "Multiple photos"))
        }
    }

}

/// ホームの札のいいね（右下の黒い丸）。
///
/// **いいねの store（`FavoritesStore`・`LikeCountStore`）を見るのはこの部品だけ**（2026-10-28 判断・重さの直し）。
/// 札が見ていたころは、どこかで♥を1つ押す・数が1つ届くたびに、ホームに並ぶ札が全部（写真の読み直しの判定ごと）
/// 描き直されていた。いまは押した札の丸だけが描き直される
struct HomeTileLikeButton: View {
    let photo: Photo
    /// 写真を2回たたいた回数（`HomeFeedTile`）。増えたら**付けるだけ**——付いていれば合図だけ出す
    var doubleTaps: Int = 0
    /// 形。ホームの札は右下の丸（`chip`）、発見フィードは右の列の印と数（`column`・頁31 a）
    var style: Style = .chip

    enum Style { case chip, column }

    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    /// サーバーが答えたいいねの数（詳細画面で押したぶんもここに来る）
    @EnvironmentObject private var likeCounts: LikeCountStore
    @EnvironmentObject private var environment: AppEnvironment
    /// 未ログインで押した♥の「ログインする」とログイン画面（`SignInPrompt`・2026-10-11）
    @State private var signInAsk: SignInRequest?
    @State private var signInOpen: SignInRequest?
    /// いいねを付けた回数（ハートが震えて弾み、真鍮の粒が散る合図・`LikePop`・案1）
    @State private var pops = 0

    var body: some View {
        likeButton
            .signInPrompt(ask: $signInAsk, open: $signInOpen,
                          onSignedIn: { SignInReactions.shared.handOver($0, me: auth.userId) })
            .onChange(of: doubleTaps) { old, new in
                guard new > old else { return }
                // 付いていれば外さず、合図だけ（うっかり2回たたいて消えると、本人は気づけない）
                switch HomeLikeGate.doubleTap(alreadyLiked: liked) {
                case .popOnly: pops += 1
                case .toggle: Task { await toggleLike() }
                }
            }
    }

    /// いいね（板: 右下の丸・32pt・等幅の数。ぼかしは外した・2026-10-28）
    private var likeButton: some View {
        Button {
            Task { await toggleLike() }
        } label: {
            switch style {
            case .chip: chipLabel.viewTypeBoundary()
            case .column: columnLabel.viewTypeBoundary()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(likeCount > 0 ? L("いいね \(likeCount)", "Like, \(likeCount)") : L("いいね", "Like"))
        .accessibilityIdentifier(style == .chip ? "home.like" : "discover.like")
        // 色で分けないので、押したかどうかは形と読み上げで伝える
        .accessibilityAddTraits(liked ? .isSelected : [])
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeTileLikeButton
        typealias D = ViewTypeDepth
        return [
            ("HomeTileLikeButton.body", V.Body.self),
            ("HomeTileLikeButton.chipLabel", D.type { (v: V) in v.chipLabel }),
            ("HomeTileLikeButton.columnLabel", D.type { (v: V) in v.columnLabel }),
        ]
    }

    /// 発見フィードの右の列（下に等幅の数）。大きさは `DiscoverColumnMetrics`。写真の上なので白だけ
    private var columnLabel: some View {
        VStack(spacing: 2) {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: DiscoverColumnMetrics.icon, weight: DiscoverColumnMetrics.weight))
                .likePop(pops, spread: 20)
            Text(likeCount > 0 ? "\(likeCount)" : DiscoverFeed.like)
                .font(JPFont.mono(12))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(Color.white)
        .shadow(color: Color.black.opacity(0.45), radius: 4, x: 0, y: 1)
        .frame(width: DiscoverColumnMetrics.width, height: DiscoverColumnMetrics.height)
        .contentShape(Rectangle())
    }

    private var chipLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: 13, weight: .semibold))
                // 付けたときだけ。小さい丸なので粒の広がりも小さく
                .likePop(pops, spread: 12)
            // 0 は出さない（2026-12-12 判断: 探す・写真の詳細と同じ。数が分からない回も 0 に見えていた）
            if likeCount > 0 {
                Text("\(likeCount)")
                    .font(JPFont.mono(12))
            }
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10)
        .frame(minWidth: 44, minHeight: 32)
        // 2026-10-28 判断（重さの直し・owner 承認）: 板はガラスの丸（黒 55% ＋ぼかし）だが、ぼかし
        // （`.ultraThinMaterial`）は外した。ホームの札1枚に丸が2つ（いいね・「…」）あり、それぞれ背後の写真を
        // 毎コマぼかし直すので、流す時の重さの元になる。黒 55% の地はそのまま——写真の上の白い字は同じ地で読める
        .background(Color.black.opacity(0.55), in: Capsule())
        // **押せる範囲は丸の外まで広げる**（見た目は 32pt のまま、押せる高さは
        // 44pt）。丸の縁の少し上を押すと、背後の写真が拾って詳細が開いていた
        .padding(6)
        .contentShape(Rectangle())
    }

    private var liked: Bool { favorites.contains(photo.id) }

    /// いいね。**サーバーへ送る。**
    ///
    /// 🔴 ここは長いあいだ端末の控えを反転するだけで、**押しても
    /// サーバーには一度も届いていなかった**（詳細画面を開くと
    /// 押していない状態に戻る）。控えは送れたときだけ合わせる。
    private func toggleLike() async {
        // **答えを待っている間は押させない。** 二度目が古い `liked` を見て
        // 逆向きに飛ぶと、ハートと数が押した結果と食い違う（詳細画面も
        // 同じ `LikeCountStore` の印で止める）
        // 待っている印はカードの外（`LikeCountStore`）に持つ——カードが作り直されても消えない
        // **ログインしていなければ送らずに「ログインする」を出す。** 送ると認証で断られて
        // 黙って戻り、一瞬灯って消えるだけのボタンになっていた（詳細画面も同じ扱い）。
        // 🔴 2026-10-11: 以前は3秒の知らせだけで、ログインする手段が無かった（`SignInPrompt`）
        switch HomeLikeGate.decide(auth) {
        case .send: break
        case .ignore: return
        case .askToSignIn:
            // ログインできたら、押したいいねまで済ませる（`SignInReactions`）
            signInAsk = SignInPrompt.request(SignInPrompt.like, signUpReason: SignInPrompt.likeSignUp, followUp: .like(photoId: photo.id),
                                             userId: auth.userId, isResolving: auth.isResolving)
            return
        }
        let photoId = photo.id
        guard pendingDelta == 0, likeCounts.beginSending(photoId) else { return }
        let wasLiked = liked
        // 答えは押した人の控えにだけ書く（待っている間に人が替わったら書かない）
        let owner = favorites.owner
        // 先に画面を変える（押した手応えを待たせない）。付けるときだけ震えて弾む（外すときは静かに）
        favorites.set(photo.id, favorite: !wasLiked)
        if !wasLiked { pops += 1 }
        pendingDelta = wasLiked ? -1 : 1
        defer {
            pendingDelta = 0
            likeCounts.endSending(photoId)
        }
        // 答えの書き方・届かなかったときの戻し方と一言は `HomeLikeGate.send`
        let social = environment.social
        await HomeLikeGate.send(photoId, wasLiked: wasLiked, owner: owner,
                                favorites: favorites, likeCounts: likeCounts, toasts: toasts) {
            wasLiked ? try await social.unlike(photoId: photoId) : try await social.like(photoId: photoId)
        }
    }

    /// 押して答えを待っている間だけの ±1。**答えが来たら 0 に戻す**
    @State private var pendingDelta = 0

    /// 出すいいねの数。
    ///
    /// 土台は、押した答え（`LikeCountStore`・ここで押した回も詳細で押した回も
    /// 入る）と一覧の数（いまの数に差し替え済み）の**新しい方**。
    /// 待っている間だけ ±1 を足す。
    ///
    /// 🔴 以前は「端末でいいね済みなら一覧の数に +1」だった。一覧の数には
    /// **自分のいいねが既に入っている**ので、押したことのある写真は
    /// いつも1つ多く出ていた（しかも一覧の数はサイトを建てた時点の古い数）。
    private var likeCount: Int {
        LiveLikes.displayCount(base: LiveLikes.base(for: photo, stored: likeCounts.entry(for: photo.id)),
                               pendingDelta: pendingDelta)
    }

}

/// ホームの1枚に重ねる文字（画面を持たない計算だけ）
enum HomeTileText {

    /// 撮影地の短い名前（板: 「金沢」）。**最初の区切りまで**
    /// （「パリ, フランス」→「パリ」）。無ければ空
    static func place(_ location: String?) -> String {
        let trimmed = (location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let head = trimmed.split(whereSeparator: { ",、，".contains($0) }).first.map(String.init) ?? trimmed
        return head.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 長押しのメニューの「リンクを送る」（最高の案 18i）
    static var menuShareLink: String { L("リンクを共有", "Share link") }

    /// 長押しで送るリンク。**写真のページの URL だけ**（画像は渡さない）。
    /// Web で開けない写真（公開の範囲を絞った写真、下書き）は nil
    static func shareURL(_ photo: Photo) -> URL? {
        guard CollectionScreen.isShareable(photo) else { return nil }
        return PhotoLink.url(photoId: photo.id, isPublished: true)
    }

    /// はじめての投稿の印の文（札 #537 案1・Web と同じ）
    static var firstPost: String { L("はじめての投稿", "First post") }
    /// 印の高さと字の左右（Web の `home-first-post` と同じ 24 と 8）
    nonisolated static let firstPostHeight: CGFloat = 24
    nonisolated static let firstPostInset: CGFloat = JPSpace.xs

    /// 読み上げ（題 → はじめての投稿 → 撮影地 → 撮った人 → 複数枚）。題が無い写真は
    /// `base` が既に撮影地を含む（「パリ, フランス の写真」）ので二度読まない
    static func readout(base: String, place: String, byline: String, multiple: String?,
                        firstPost: String? = nil) -> String {
        var parts = [base]
        if let firstPost, !firstPost.isEmpty { parts.append(firstPost) }
        if !place.isEmpty, !base.contains(place) { parts.append(place) }
        if !byline.isEmpty { parts.append(byline) }
        if let multiple, !multiple.isEmpty { parts.append(multiple) }
        return parts.joined(separator: ", ")
    }

    /// 撮影地の下の1行（板: 「名前 · 2日前」、2枚の段は名前だけ）
    static func byline(author: String, ago: String?) -> String {
        guard let ago, !ago.isEmpty else { return author }
        return "\(author)\u{2002}\(ago)"
    }
}

/// ホームのカードの♥を押したときに、送るか・黙るか・ログインを促すか。
enum HomeLikeGate {
    enum Decision: Equatable { case send, ignore, askToSignIn }

    /// **送るのはログイン済み（ID がある）ときだけ。** 黙るのは起動直後の確認中だけ
    /// ——確認中に促すと、ログイン済みの人にも出る。
    ///
    /// ID が取れなかった起動（`isSignedOutUncertain`）も**促す**。ほかのタブはログイン画面を
    /// 出し、詳細画面も同じ言葉で断る。黙らせると、その起動のあいだ♥が何も言わずに
    /// 効かなくなる（`RootView` の「ログインしていない回は黙らない」と同じ）。
    /// ID が無いまま送ると、ログアウトの表示のまま前の人のトークンでいいねが付くか、
    /// 一瞬灯って消える
    static func decide(userId: String?, isResolving: Bool) -> Decision {
        if userId != nil { return .send }
        return isResolving ? .ignore : .askToSignIn
    }

    /// 画面から呼ぶ形。**式を呼び出し側に置かない**（試験がそこを通らない）
    @MainActor
    static func decide(_ auth: AuthStore) -> Decision {
        decide(userId: auth.userId, isResolving: auth.isResolving)
    }

    /// 写真を2回たたいたとき（案1・2026-12-11）。**付けるだけで外さない。**
    enum DoubleTap: Equatable {
        /// 押したのと同じ道で送る（ログインしていなければ、その道が「ログインする」を出す）
        case toggle
        /// もう付いている。合図だけ出し、何も送らない
        case popOnly
    }

    static func doubleTap(alreadyLiked: Bool) -> DoubleTap {
        alreadyLiked ? .popOnly : .toggle
    }

    /// 送って、答えを控えに書く（ホームのカードのハート）。
    ///
    /// - **返ってきた数と状態を使う。** 自分で数えない。
    ///   **数を返さない答え（見えなくなった写真の 404 を読み替えた回）は数を書かない。**
    ///   押している間の ±1 を含んだ数を「押した答え」として控えに残すと、
    ///   詳細・検索にも作った数が広がる（詳細の下のハートと同じ扱い）
    /// - **届かなかったら戻す。** 画面だけ「いいね済み」にしない
    /// - 🔴 **届かなかったと言う**（バグ探し 2026-10-03）。以前は戻すだけで、先に灯した
    ///   ハートが黙って消え、押せなかったのか押し損ねたのか分からなかった。
    ///   大きく見る画面と同じ一言（`ViewerLike.failureNotice`）を出す
    /// - `owner`: 押した人。答えはその人の控えにだけ書く（待っている間に人が替わったら書かない）
    @MainActor
    static func send(_ photoId: String, wasLiked: Bool, owner: String?,
                     favorites: FavoritesStore, likeCounts: LikeCountStore, toasts: ToastCenter,
                     request: () async throws -> SocialService.LikeResult) async {
        do {
            let result = try await request()
            // 数の無い答えでも答えた時刻は残す（詳細の♥の勝ち負けに使う。`LikeCountStore.recordAnswer`）
            likeCounts.recordAnswer(photoId, count: result.likes)
            favorites.set(photoId, favorite: result.liked, for: owner)
        } catch {
            favorites.set(photoId, favorite: wasLiked, for: owner)
            toasts.show(ViewerLike.failureNotice(error), kind: .failure)
        }
    }
}

/// 読み上げの操作「ストーリーで紹介」。**自分の写真のときだけ**付ける（2026-11-12 判断・他人の写真を作者名なしで
/// 自分のストーリーに出さない。owner の判断待ち）
private struct HomeTileStoryAction: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: L("ストーリーで紹介", "Share to story"), action)
        } else {
            content
        }
    }
}

