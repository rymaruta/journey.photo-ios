import SwiftUI

// 友達が、あなたの行きたい場所で撮った（札 #710 の案9・`FriendWish`）の画面の部品。
// ホームの上の札の「話す」と ⋯、写真の詳細の1行、「話す」で開くメッセージのシート

extension FriendWish.Hit: Identifiable {
    var id: String { photo.id }
}

extension View {
    /// 札の右上の ⋯（「この知らせは出さない」）と右下の「話す」。当たりはどちらも 44
    func friendWishActions(inCarousel: Bool, talk: @escaping () -> Void, mute: @escaping () -> Void) -> some View {
        self
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button(FriendWish.muteTitle, action: mute)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text2)
                        .padding(.trailing, JPSpace.s)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                // 2026-12-21 判断: 中の言葉「札」を読み上げない。中身の名前で言う
                .accessibilityLabel(L("行きたい場所の知らせのメニュー", "Wish list update menu"))
                .accessibilityIdentifier("home.friendWish.menu")
                .viewTypeBoundary()
                .padding(.trailing, inCarousel ? 0 : JPSpace.gutter)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: talk) {
                    // 行の中の小ボタン（見た目 36・当たり 44・線 白 14%）。札は黒地なので白の字
                    Text(FriendWish.talk)
                        .jpOutlineButton(.inline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.friendWish.talk")
                .viewTypeBoundary()
                .padding(.trailing, (inCarousel ? 0 : JPSpace.gutter) + JPSpace.xs)
            }
    }
}

/// 写真の詳細の1行「あなたの行きたい場所です　話す ›」（札 #710 の案9）。**人の写真で、行きたい場所に当たるときだけ**。
/// 押すと（行全体）その観光スポットの頁ではなく、持ち主への「話す」のシートを開く——行き先を1つにする
struct FriendWishPhotoLine: View {
    let photo: Photo

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var environment: AppEnvironment
    @State private var spots: [OfficialSpot] = []
    @State private var talking = false

    var body: some View {
        Group {
            if let owner = photo.userId ?? photo.uploadedBy,
               FriendWish.wishedKey(of: photo, keys: wishlist.spotIds, spots: spots, me: auth.userId) != nil {
                Button { talking = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "flag.fill")
                            .font(.footnote)
                            .accessibilityHidden(true)
                        Text(FriendWish.yourPlace)
                            .font(.footnote)
                        Spacer(minLength: 8)
                        Text(FriendWish.talk + " ›")
                            .font(.footnote)
                            .foregroundStyle(WebTheme.text2)
                    }
                    // 黒地の上の手がかりなので真鍮（行きたい＝旗・owner の好み「デザインの箇所は白より真鍮」）
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .overlay(alignment: .top) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("photo.friendWish")
                .sheet(isPresented: $talking) {
                    FriendWishTalkSheet(photo: photo, place: LocationMatch.display(photo.location), peerId: owner)
                }
            }
        }
        // 観光スポットの鍵（`SPOT-<slug>`）を当てるための索引。行きたい場所に観光スポットが無ければ読まない
        .task(id: wishlist.spotIds.contains(where: SavedSpotKey.isOfficial)) {
            guard spots.isEmpty, wishlist.spotIds.contains(where: SavedSpotKey.isOfficial), photo.spotId != nil else { return }
            let index = try? await environment.spots.fetchIndex()
            if let index { spots = index }
        }
    }
}

/// 「話す」で開くメッセージのシート（札 #710 の案9）。今の写真を引用するメッセージの道（`DMPhotoSend`）をそのまま使う。
/// 言葉の候補は決まった3つで、押すと欄に入るだけ（勝手に送らない・AI は使わない）。写真は持ち主の写真への引用だけで、
/// 保存や書き出しの道は作らない（CLAUDE.md「他人の写真は、その人のもの」）
struct FriendWishTalkSheet: View {
    let photo: Photo
    let place: String

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: FriendWishTalkModel
    /// 当たりの一辺（下の高さのシートの中は 46・`jpSheetDetents`・札 #768）
    @Environment(\.jpTapTarget) private var tapTarget

    init(photo: Photo, place: String, peerId: String) {
        self.photo = photo
        self.place = place
        _model = StateObject(wrappedValue: FriendWishTalkModel(photoId: photo.id, peerId: peerId))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                Spacer(minLength: 0)
                // 引用の札（写真の小さな絵と場所の名前。押しても何も持ち出さない）
                HStack(spacing: 10) {
                    DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                           aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                           assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place)
                            .font(.footnote)
                            .foregroundStyle(WebTheme.foreground)
                            .lineLimit(1)
                        Text(L("\(photo.displayName ?? "")さんの写真", "Photo by \(photo.displayName ?? "")"))
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.field))
                // 言葉の候補（押すと欄に入るだけ）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: JPSpace.xs) {
                        ForEach(Array(zip(FriendWish.suggestionChips, FriendWish.suggestions)), id: \.0) { chip, line in
                            Button { model.text = line } label: {
                                Text(chip)
                                    .font(.footnote)
                                    .foregroundStyle(WebTheme.chipText)
                                    .padding(.horizontal, 14)
                                    .frame(height: 34)
                                    .background(Color.white.opacity(0.07), in: Capsule())
                                    .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                                    // 見た目 34・当たりは枠で広げる
                                    .webTappable(width: false)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("friendWish.suggestion")
                        }
                    }
                }
                if let failure = model.failure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(WebTheme.danger)
                }
                HStack(spacing: JPSpace.xs) {
                    JPTextField(L("メッセージを書く", "Write a message"), text: $model.text, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 16)
                        // 欄は当たりだけを広げられないので、欄そのものを当たりの高さにする
                        .frame(minHeight: tapTarget)
                        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(WebTheme.outline, lineWidth: JPStroke.hairline))
                        .accessibilityIdentifier("friendWish.field")
                    // 2026-12-12 判断: メッセージの画面の送るボタンと同じ形（黒地の上の真鍮の丸・読み上げは「送信」）。
                    // 送っている間は印を輪に替え、押したことが見て分かるようにする
                    Button { Task { await send() } } label: {
                        ZStack {
                            if model.sending {
                                ProgressView().tint(WebTheme.accentText)
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(WebTheme.accentText)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .background(WebTheme.accentFill, in: Circle())
                        .webTappable()
                    }
                    .buttonStyle(.plain)
                    .disabled(model.sending)
                    .accessibilityLabel(Labels.Common.send)
                    .accessibilityValue(model.sending ? L("送っています", "Sending") : "")
                    .accessibilityIdentifier("friendWish.send")
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.bottom, JPSpace.s)
            .background(Color.black)
            .viewTypeBoundary()
            // 下の高さのシートなので、「閉じる」は中身の見出しの行（バーの「閉じる」は縮んで 44pt を割る・札 #779）
            .jpSheetHeader(photo.displayName ?? FriendWish.talk, closeIdentifier: "friendWish.close",
                           closeDisabled: model.sending, background: .black)
        }
        .jpSheetDetents([.medium])
        // 送っている間は閉じさせない（閉じると、送れなかったときの訳が見えない）
        .sheetSwipeGuard(.busy(model.sending))
    }

    /// 送れたら知らせてシートを閉じる。送れなければ訳を出して残る
    private func send() async {
        guard await model.send(service: environment.dm, me: auth.userId) else { return }
        toasts.show(L("送りました", "Sent"))
        dismiss()
    }
}

/// 「話す」のシートの中身（2026-12-28 に画面から分けた）。打ちかけの文と送り直しの鍵はシートの外（`TypingDrafts`）に
/// 置き、シートを閉じて開き直しても続きから書ける・同じ1通として送り直せる
@MainActor
final class FriendWishTalkModel: ObservableObject {
    /// 欄の文。打つたびに覚える
    @Published var text: String {
        didSet { TypingDrafts.remember(text, on: place, in: drafts) }
    }
    @Published private(set) var sending = false
    @Published private(set) var failure: String?

    private let photoId: String
    private let peerId: String
    private let drafts: Locked<TypingDrafts>
    private var place: TypingDrafts.Place { .photoTalk(photoId: photoId, peerId: peerId) }

    init(photoId: String, peerId: String, drafts: Locked<TypingDrafts> = TypingDrafts.session) {
        self.photoId = photoId
        self.peerId = peerId
        self.drafts = drafts
        text = TypingDrafts.recalled(.photoTalk(photoId: photoId, peerId: peerId), from: drafts)
    }

    /// 写真の引用と文を1通で送る（相手には「行きたい場所と合った」とは知らせない）。送れたら true
    func send(service: DMService, me: String?) async -> Bool {
        guard !sending else { return false }
        sending = true
        defer { sending = false }
        failure = nil
        // 送っている間も欄は打てるので、押した時点の文で送り、同じ文で鍵を片づける
        let line = text
        let key = drafts.withLock { $0.sendKeys.key(for: .direct(itemId: photoId, peerId: peerId), text: line) }
        do {
            try await DMPhotoSend.send(service: service, me: me, peerId: peerId, photoId: photoId, text: line, clientId: key)
            drafts.withLock { $0.sendKeys.sent(.direct(itemId: photoId, peerId: peerId), text: line) }
            // 送っている間に続きを打っていたら、その文は残す（`TypingDrafts.sent`）
            TypingDrafts.sent(line, on: place, in: drafts)
            return true
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? L("送れませんでした", "Couldn't send")
            return false
        }
    }
}
