import SwiftUI

/// 写真を大きく見る（板 14・v2 の板 PhotoViewer）。**送りと拡大、それに共有といいねだけ**。
///
///     (✕)             1 / 3             (共有)     ← ガラスの丸 44
///                    （写真）
///     題（明朝 20）                          ♡     ← ハートは白・細い線
///     機種 · レンズ                                 ← 等幅の数字 12・白 72%
///     24mm · f/8 · 1/125s · ISO 100
///
/// **全部が写真の上**（写真は画面いっぱいに収める）なので、字と印は白と白の透過だけ。
/// 不透明の灰（`text2`・`text3`）と真鍮は置かない（CLAUDE.md・`PhotoScreensV2Tests` が見張る）。
///
/// 一覧から開いた写真は、たいてい隣も見たい。詳細画面に戻ってから
/// もう1枚押す、をさせない（Web のモーダルが左右送りを持っているのと同じ理由）。
///
/// 板に無いサムネイルの帯は残す——20枚ある束で好きな1枚へ跳べるのはここだけ。
/// 板の点の列は、帯が同じことを言うので置かない。
struct PhotoViewerView: View {

    let photos: [Photo]
    @State var index: Int
    /// その写真にいいねを付けているか（詳細画面が知っている）。
    ///
    /// 🔴 **写真ごとに聞く。** 以前は詳細画面の1枚の値を1つ受け取り、
    /// 隣へ送ってから2回叩くと**元の1枚にいいねが付いていた**
    /// （元の1枚がいいね済みなら、隣の写真には何も起きなかった）
    var isLiked: (Photo) -> Bool = { _ in false }
    var isSignedIn: Bool = false
    /// 起動直後でログインしているかまだ分からない（その間は2回叩いても促さない・`DoubleTapLike`）
    var signInResolving: Bool = false
    /// その写真にいいねを付けられるか（非公開の写真は付けられない・`PhotoDetailRules.acceptsReactions`）
    var acceptsLike: (Photo) -> Bool = { _ in true }
    /// ダブルタップでいいねを送る。**いま見ている写真**を渡す。
    /// 解除はしない（`DoubleTapLike`）
    var onDoubleTapLike: (Photo) -> Void = { _ in }
    /// 下のハートを押した（板 14）。**こちらは付け外しの両方**
    /// ——ダブルタップと違い、押し直せば外れるのがボタンの約束
    var onToggleLike: (Photo) -> Void = { _ in }
    /// 共有するページの URL。**個別ページが無い写真は nil**（ボタンを出さない）
    /// ——配るのは画像ではなくページ（`PhotoDetailView` の共有と同じ）
    var shareURL: (Photo) -> URL? = { _ in nil }

    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    /// 拡大と移動（離しても保つ・写真を送ったら戻す）。計算は `ZoomPan`
    @State private var zoom = ZoomPan()
    /// つまんでいる最中の量（離したら `zoom` に畳む）。**`@GestureState`**——着信やシステムの
    /// 身振りで取り消されたときも自動で初期値へ戻る（`@State` だと `onEnded` が来ず量が残り、
    /// 見た目は2倍なのに「拡大していない」扱いになる）
    @GestureState private var pinch: Double = 1
    /// つまみ始めたページ（`ZoomPan.appliesPinchEnd`）。つまみ終えたら・取り消されたら外す
    @State private var pinchStartPage: Int?
    /// 動かしている最中の量（同上）
    @GestureState private var drag: CGSize = .zero
    /// 画面（写真を置く枠）の大きさ
    @State private var container: CGSize = .zero
    /// 写真ごとの、画面に収めたときの大きさ（移動できる範囲の計算に使う）
    @State private var fitted: [Int: CGSize] = [:]
    /// ハートを弾けさせる回数。値が変わるたびに演出が走る
    @State private var burst = 0
    /// いいねを付けた回数（下のハートが震えて弾む合図・`LikePop`・案1）
    @State private var likePops = 0
    /// 未ログインで2回叩いたとき、ハートを押したときの「ログインする」とログイン画面（`SignInPrompt`・2026-10-11）。
    /// 全画面の上に出すので、詳細画面ではなくここに持つ
    @State private var signInAsk: SignInRequest?
    @State private var signInOpen: SignInRequest?
    /// 1回押して上下の情報を隠したか（2026-11-12 判断・決まりは `ViewerChrome`）。
    /// **送っても戻さない**（`onChange(of: index)` では触らない・iPhone の「写真」と同じ）
    @State private var chrome = ViewerChrome()
    /// 写真を下へ引いている量（2026-11-14 判断・点検「写真を大きく見る」・`PhotoDetailPull.viewerStarts`）。
    /// 写真の詳細（札 #592）と同じ箱と入れ物を使う——**画面が出たときに1回だけ作り、引いている間にこの画面の
    /// `body` を描き直さない**（見張るのは `DetailPullFollow` だけ・`PhotoDetailPullHolder` の注記）
    @StateObject private var pullHolder = PhotoDetailPullHolder()
    /// 見ていない頁に渡す、いつも 0 の箱（隣の頁が指に付いて動かない）
    @StateObject private var stillHolder = PhotoDetailPullHolder()
    private var pull: PhotoDetailPullDrag { pullHolder.drag }
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(Array(photos.enumerated()), id: \.offset) { offset, photo in
                    let shown = offset == index
                    // 下へ引くと、写真が指に付いて縮み、離すと閉じる（写真の詳細 #592 と同じ部品・`PhotoDetailPull`）。
                    // 動かすのは見ている1枚だけ
                    DetailPullFollow(drag: shown ? pull : stillHolder.drag, part: .photo, reduceMotion: reduceMotion,
                                     content: RemoteImage(url: photo.detailImageURL, contentMode: .fit,
                                                          onLayout: { size in fitted[offset] = size },
                                                          // 「もう一度」は、小さい写真も出せないときだけ出る
                                                          allowsManualRetry: true, smallPhoto: photo.smallPhoto)
                        // **拡大・移動は見ている1枚にだけ掛ける**（送りの途中で隣が拡大されて見えない）
                        .scaleEffect(shown ? zoom.liveScale(pinch: pinch) : 1)
                        .offset(x: shown ? Double(liveOffset.width) : 0, y: shown ? Double(liveOffset.height) : 0),
                                     // 2026-11-14 確かめ役: 引いている間は**写真の形**で切り抜いて角を丸める（写真の詳細と同じ見た目）。
                                     // 引いていない時は切り抜かない（拡大した写真を切らない・`PhotoDetailPull.clipRect`）
                                     photoSize: content(for: offset))
                        // **両指で広げて拡大。離しても倍率を保つ**（2026-09-30 のレビュー:
                        // 以前は離すと 1 倍に戻り、細部を見ていられなかった）
                        .gesture(
                            MagnificationGesture()
                                .updating($pinch) { value, state, _ in state = value }
                                .onChanged { _ in
                                    if pinchStartPage == nil { pinchStartPage = index }
                                }
                                .onEnded { value in
                                    // 🔴 つまんでいる間にページが替わっていたら畳まない（替わった先に倍率を掛けない）
                                    defer { pinchStartPage = nil }
                                    guard ZoomPan.appliesPinchEnd(startedOn: pinchStartPage ?? offset,
                                                                  current: index) else { return }
                                    zoom.endPinch(value, container: container, content: content(for: offset))
                                }
                        )
                        // **拡大中だけ、1本指で写真を動かす。** 等倍のときは受けない（`.subviews`）
                        // ので、横スワイプは下の送り（TabView）に渡る。
                        // **同時に受ける（simultaneous）**——優先（highPriority）にすると2本指で
                        // つまんだときの重心の動きで移動が先に成立し、拡大中につまみ直せなかった
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 8)
                                .updating($drag) { value, state, _ in state = value.translation }
                                .onEnded { value in
                                    // つまんでいる最中なら、その倍率で範囲を取る（離す順で跳ねない）
                                    zoom.endDrag(value.translation, scale: zoom.liveScale(pinch: pinch),
                                                 container: container, content: content(for: offset))
                                },
                            including: zoom.isZoomed ? .all : .subviews
                        )
                        // **2回叩いていいね**（Web のモーダルと同じ）。
                        // 拡大中だけは倍率を戻す側に倒す（`DoubleTapLike`）。
                        // 🔴 **叩いたページの写真を渡す**——`index` は送りの直後に遅れて替わるので、
                        // そこから引くと隣の写真に付く窓があった（`DoubleTapLike.tap`）
                        // 2026-11-12 判断: **押せる所はページ全体**（写真の上下の黒い余白も）。収めた写真の
                        // 大きさだけだと、横長の写真で余白を押しても隠す・出すが効かない（「写真」と同じに）
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        // 下へ引くパン（UIKit・送りの UIScrollView に付く）は見ている頁にだけ置く（1本だけにする）
                        .background { if shown { pullCatcher } }
                        .onTapGesture(count: 2) { handleDoubleTap(photo, at: offset) }
                        // **1回押すと上下の情報を隠す・もう1回で出す**（2026-11-12 owner の要望・`ViewerChrome`）。
                        // 🔴 **2回押しの後ろに付ける**——こうすると1回押しは2回押しが成り立たなかったときだけ
                        // 届き、2回押し（いいね・拡大を戻す）で隠れたり出たりしない。拡大中は倍率を保ったまま
                        .onTapGesture { toggleChrome() }
                        .accessibilityLabel(PhotoSpoken.label(photo))
                        .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // **拡大中・つまんでいる最中は送りを止める**（`ZoomPan.locksPaging`）。写真を動かして
            // いるつもりで隣へ送られない（SwiftUI の身振りの優先だけでは、ページ式 TabView の
            // 下のスクロールを止め切れない）
            .scrollDisabled(zoom.locksPaging(pinch: pinch))
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { container = geo.size }
                        .onChange(of: geo.size) { _, size in container = size }
                }
            }
            // **どの経路で送っても倍率と位置を戻す**（横スワイプ・サムネイル）。
            // 拡大したまま次の写真が出ない
            .onChange(of: index) { _, _ in resetZoom() }
            // つまむのが取り消された（着信など・`onEnded` が来ない）ときも、始めたページを忘れる
            // ——残すと次のつまみが「別のページで始めた」扱いになり、倍率が畳まれない
            .onChange(of: pinch) { _, value in
                if value == 1 { pinchStartPage = nil }
            }

            // 下: サムネイルの帯と、題・撮影情報・いいね（板 14）。**下に重ねる**。
            // 写真を下へ引いている間は薄れて消える（写真の詳細の説明・コメントと同じ・`DetailPullFollow` の `.rest`）
            DetailPullFollow(drag: pull, part: .rest, reduceMotion: reduceMotion, content: VStack(spacing: 14) {
                Spacer()
                thumbnailStrip
                caption
            }
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
            .modifier(ChromeVisibility(shown: showsChrome, edge: .bottom, reduceMotion: reduceMotion)))

            // ダブルタップの演出。Web も同じ位置（画面の中央）で出す
            if burst > 0 {
                Image(systemName: "heart.fill")
                    .font(.system(size: 96))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .shadow(radius: 12)
                    .transition(.scale.combined(with: .opacity))
                    .id(burst)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            DetailPullFollow(drag: pull, part: .rest, reduceMotion: reduceMotion, content: topBar
                .modifier(ChromeVisibility(shown: showsChrome, edge: .top, reduceMotion: reduceMotion)))

            // **全画面の中の知らせ**（いいねが届かなかった）。アプリの下の知らせ（`RootView`）と
            // 裏の詳細画面の赤字は全画面に隠れるので、ここにも置く（`StoryReelView` と同じ）。
            // 下の題・ハートに重ねないよう、上の列の下に出す
            ToastOverlay()
                .padding(.top, 56)
        }
        // UI テストのときだけ: 上下の情報を出しているかを見えない要素に出す（`PreviewSession.viewerProbe`・2026-11-12 run 1193）
        .overlay(alignment: .topLeading) {
            if PreviewSession.viewerProbe {
                Text(" ")
                    .font(.system(size: 1))
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("viewer.chrome.probe")
                    .accessibilityValue(showsChrome ? "shown" : "hidden")
                // 拡大しているか（2026-11-14 確かめ役・`testViewerPullDownCloses`）。広げた後に下へ動かしても閉じないことを、
                // 本当に拡大できた回だけで見る（シミュレーターで広げられない回を「閉じない」と取り違えない）
                Text(" ")
                    .font(.system(size: 1))
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("viewer.zoom.probe")
                    .accessibilityValue(zoom.isZoomed ? "zoomed" : "flat")
            }
        }
        .statusBarHidden()
        // VoiceOver の「戻る」（2本指で Z）で閉じる。✕ に届かなくても出られる（2026-11-12 判断）
        .accessibilityAction(.escape) { dismiss() }
        .signInPrompt(ask: $signInAsk, open: $signInOpen,
                      onSignedIn: { SignInReactions.shared.handOver($0, me: auth.userId) })
    }

    /// **写真を下へ 120pt 引いて閉じる**（2026-11-14 判断・点検「写真を大きく見る画面は左上の × でしか閉じられない」）。
    /// 写真の詳細（札 #592）・人のストーリーと同じ手ごたえ。判定は `PhotoDetailPull`（閾値・止めた指の速さを 0 にする
    /// `releaseVelocity`・勢いを足した行き先）、指の受け方は `DetailPullCatcher`（送りのパンはこちらが「始めない」と
    /// 決まってから動く）をそのまま使う。✕・VoiceOver の「戻る」は残す。
    ///
    /// **始めないとき**（`PhotoDetailPull.viewerStarts`）: 拡大中（1本指は写真を動かす指）・つまんでいる最中・横に払う
    /// （写真を送る）・上へ払う。「視差効果を減らす」では縮めない（`PhotoDetailPull.scale`）
    private var pullCatcher: some View {
        DetailPullCatcher(
            isEnabled: PhotoDetailPull.viewerAccepts(zoom: zoom, pinch: pinch),
            shouldBegin: { [pull, zoom, pinch] dx, dy, _ in
                // この画面は縦に送らないので、送りの「上に居るか」は見ない（ページ式の送りは横だけ）
                !pull.closing && PhotoDetailPull.viewerStarts(dx: dx, dy: dy, zoom: zoom, pinch: pinch)
            },
            onChange: { [pull] dx, dy in
                pull.translation = CGSize(width: dx, height: dy)
            },
            onEnd: { dy, velocityY in
                // 写真は引いた所に残したまま閉じる・届かなければ戻す（写真の詳細と同じ `PhotoDetailPullDrag.release`）
                if pull.release(dy: dy, velocityY: velocityY, reduceMotion: reduceMotion) { dismiss() }
            },
            onCancel: { pull.reset(reduceMotion: reduceMotion) }
        )
    }

    /// 上下の情報を出しているか（VoiceOver 中はいつも出す・`ViewerChrome`）
    private var showsChrome: Bool { chrome.shows(voiceOver: voiceOver) }

    private func toggleChrome() {
        withAnimation(.easeInOut(duration: ViewerChrome.fadeDuration)) {
            chrome.singleTap(voiceOver: voiceOver)
        }
    }

    /// いま見ている写真。送っている途中で添字が外れていたら nil
    private var current: Photo? { DoubleTapLike.shown(photos, at: index) }

    /// いま見ている写真の撮影地（無ければ出さない）
    private var currentPlace: String? {
        // 画面に出す形（`LocationMatch.display`・郵便番号・国を落とす）
        let place = LocationMatch.display(current?.location)
        return place.isEmpty ? nil : place
    }

    /// 上の列（v2 の板 PhotoViewer）: 左に閉じる・真ん中に「1 / N」・右に共有。
    ///
    /// **閉じるは左上**（板どおり）。v2 で閉じる・共有を**ガラスの丸（44pt）**に入れた——縦長の写真は
    /// 上の端まで届くので、素の白い印だと明るい空の上で沈む（写真の詳細の戻る・「…」と同じ形）
    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(WebTheme.foreground)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .jpGlass(in: Circle())
                    // 角の物は当たりを角の側へ 60pt 四方まで広げる（見た目はそのまま・`CornerTapArea`・2026-11-14）
                    .cornerTapArea(.topLeading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Labels.Common.close)
            .accessibilityIdentifier("viewer.close")

            Spacer()

            // **何枚目か**（v2: 「1 / 3」・13 の太字の等幅の数字）。読み上げは「3枚中1枚目」
            if let position = PhotoMetaLine.viewerPosition(index, of: photos.count) {
                Text(position)
                    .font(JPFont.number(JPTypeScale.footnote, weight: .semibold, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.foreground)
                    .jpPhotoTextShadow()
                    .allowsHitTesting(false)
                    .accessibilityLabel(PhotoMetaLine.viewerPositionSpoken(index, of: photos.count) ?? position)
            }

            Spacer()

            if let photo = current, let url = shareURL(photo) {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(WebTheme.foreground)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .jpGlass(in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel(Labels.Common.share)
            } else {
                // 真ん中の数をずらさないための空き（閉じるボタンと同じ幅）
                Color.clear.frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
            }
        }
        .padding(.horizontal, JPSpace.s)
        .padding(.top, 6)
    }

    /// 下の題・撮影地・撮影情報と、いいね（v2 の板 PhotoViewer）。
    ///
    /// v2: 題は明朝 20、機材（機種 · レンズ）と撮影設定（焦点距離 · f · s · ISO）を等幅の数字 12 で2行に
    /// （以前は1行に詰めて、長い機種名で設定が切れていた）。色は写真の上なので白 72%（`muted2`）。
    /// 撮影地は板に無いが、以前ここに札で出していたので消さない（題の下に1行で）。
    /// 2026-12-28 判断: **ハートはログインしていない人にも出す**。押すとログインを案内し、ログインできたらいいねまで済ませる
    /// （ホームと写真の詳細のハート、2回たたいたときと同じ）
    @ViewBuilder
    private var caption: some View {
        if let photo = current {
            HStack(alignment: .bottom, spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: 6) {
                    let standIn = PhotoTitle.standIn(photo)
                    if let title = standIn?.place ?? (photo.displayTitle.isEmpty ? nil : photo.displayTitle) {
                        Text(title)
                            .font(JPFont.display(JPTypeScale.stateTitle, relativeTo: .title3))
                            .foregroundStyle(WebTheme.foreground)
                            .lineLimit(2)
                    }
                    if let when = standIn?.when {
                        Text(when)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.muted2)
                    }
                    if standIn == nil, let place = currentPlace {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin")
                            Text(place).lineLimit(1)
                        }
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.muted2)
                    }
                    if let gear = PhotoMetaLine.gearLine(photo.exif) {
                        Text(gear)
                            .font(JPFont.meta)
                            .foregroundStyle(WebTheme.muted2)
                            .lineLimit(1)
                    }
                    if let settings = PhotoMetaLine.settingsLine(photo.exif) {
                        Text(settings)
                            .font(JPFont.meta)
                            .foregroundStyle(WebTheme.muted2)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .jpPhotoTextShadow()

                if acceptsLike(photo) {
                    let liked = isLiked(photo)
                    Button {
                        pressHeart(photo, liked: liked)
                    } label: {
                        // v2 の板: 26 の細い線のハート。**白のまま**（写真の上・CLAUDE.md の owner の決まり）
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: Self.heartSize, weight: .light))
                            .foregroundStyle(WebTheme.foreground)
                            // 付けたときだけ震えて弾む（案1・`LikePop`）
                            .likePop(likePops)
                            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("いいね", "Like"))
                    .accessibilityIdentifier("viewer.like")
                    .accessibilityAddTraits(liked ? .isSelected : [])
                }
            }
            .padding(.leading, JPSpace.m)
            .padding(.trailing, JPSpace.xs)
            // UI テストが「1回押すと消え、もう1回で戻る」を見る下の情報（2026-11-12 判断）。サムネイルの帯は2枚以上の投稿だけ
            // なので（`thumbnailStrip`）、1枚の写真でも必ずある題・撮影情報の段で見る（run 1182: 1枚の写真で帯を待って落ちた）
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("viewer.caption")
            .recordsPhotoView(photo)
        }
    }

    /// 下のハートの大きさ（v2 の板の 26）
    nonisolated static let heartSize: CGFloat = 26

    /// サムネイルの帯。**1枚しか無いときは出さない**（送る先が無い）
    @ViewBuilder
    private var thumbnailStrip: some View {
        if photos.count > 1 {
            // 2026-12-21 判断: 写真を払って送ったら、帯も今の1枚を真ん中へ送る（帯が付いてこず、今の1枚が帯の外に隠れていた）
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    // 2026-10-28 判断: **`LazyHStack` で並べる**（見えている札だけを作る）。束が長いと `HStack` は
                    // 全部の札と写真の読み込みを一度に作っていた。札は 52pt の決まった大きさなので並びは同じ
                    LazyHStack(spacing: 6) {
                        ForEach(Array(photos.enumerated()), id: \.offset) { offset, photo in
                            Button {
                                index = offset
                                // 送ったら倍率は戻す（拡大したまま別の写真に移らない）
                                resetZoom()
                            } label: {
                                RemoteImage(url: photo.gridImageURL, alignment: photo.gridAlignment)
                                    .frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                                        offset == index ? Color.white : Color.white.opacity(0.25),
                                        lineWidth: offset == index ? 2.5 : 1))
                                    .opacity(offset == index ? 1 : 0.65)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("\(offset + 1)枚目", "Photo \(offset + 1)"))
                            // 今の1枚は読み上げでも「選択中」と分かる
                            .accessibilityAddTraits(offset == index ? .isSelected : [])
                            .id(offset)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(height: 60)
                // UI テストが「1回押すと消え、もう1回で戻る」を見る所
                .accessibilityIdentifier("viewer.strip")
                .onAppear { proxy.scrollTo(index, anchor: .center) }
                .onChange(of: index) { _, now in
                    // 動きを減らす設定のときは動かさずに送る
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        proxy.scrollTo(now, anchor: .center)
                    }
                }
            }
        }
    }

    private func pressHeart(_ photo: Photo, liked: Bool) {
        guard isSignedIn else {
            // ログインを確かめている途中は nil（何もしない）
            signInAsk = SignInPrompt.request(SignInPrompt.like, signUpReason: SignInPrompt.likeSignUp,
                                             followUp: .like(photoId: photo.id),
                                             userId: nil, isResolving: signInResolving)
            return
        }
        if !liked { likePops += 1 }
        onToggleLike(photo)
    }

    private func handleDoubleTap(_ tapped: Photo, at offset: Int) {
        let tap = DoubleTapLike.tap(tapped, at: offset, shownIndex: index, isZoomed: zoom.isZoomed,
                                    alreadyLiked: isLiked(tapped), signedIn: isSignedIn,
                                    acceptsLike: acceptsLike(tapped), signInResolving: signInResolving)
        switch tap.action {
        case .resetZoom:
            resetZoom()
        case .like:
            onDoubleTapLike(tap.target)
            // 2回たたいて付けたときも、下のハートで付けたときと同じく震えて弾む（案1）
            likePops += 1
            showBurst()
        case .burstOnly:
            showBurst()
        case .askToSignIn:
            // **ハートは出さない**（何も送っていないのに付いたように見えた）。ログインを促し、ログインできたら
            // **叩いた写真に**いいねまで済ませる（`SignInReactions`）
            signInAsk = SignInRequest(reason: SignInPrompt.like, signUpReason: SignInPrompt.likeSignUp,
                                      followUp: .like(photoId: tap.target.id))
        case .ignore:
            break
        }
    }

    /// 動かしている最中の位置（範囲に収める）
    private var liveOffset: CGSize {
        // **つまんでいる最中の倍率で範囲を取る**（縮めている間に写真の端が内側へ入らない）
        zoom.liveOffset(drag: drag, scale: zoom.liveScale(pinch: pinch),
                        container: container, content: content(for: index))
    }

    /// その写真の、画面に収めたときの大きさ（まだ測れていなければ画面の大きさで代える）
    private func content(for offset: Int) -> CGSize {
        fitted[offset] ?? container
    }

    private func resetZoom() {
        zoom.reset()
    }

    private func showBurst() {
        // 🔴 2026-12-11: `withAnimation` の外で変えていたので、`.transition(.scale…)` が効かず、
        // ハートが拡大せずにぱっと出ていた。「動きを減らす」では動かさない（出る・消えるだけ）
        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6)) { burst += 1 }
        let shown = burst
        // **消すのは自分が出したぶんだけ。** 続けて叩かれたとき、
        // あとから出たハートまで一緒に消えないように
        Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if burst == shown {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { burst = 0 }
            }
        }
    }
}

/// 上下の情報の消え方・出方（2026-11-12 判断・`ViewerChrome`）。
///
/// **消しても形は残す**（濃さを 0 にする）——サムネイルの帯を作り直すと、送った位置が先頭に戻るため。
/// そのかわり、隠している間は押せない・読み上げない（下の写真に1回押しが届き、もう一度出せる）
private struct ChromeVisibility: ViewModifier {
    let shown: Bool
    /// 寄っていく端（上の列は上へ・下の重ねは下へ）
    let edge: VerticalEdge
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        let slide = ViewerChrome.slide(reduceMotion: reduceMotion)
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : (edge == .top ? -slide : slide))
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }
}
