import SwiftUI

/// サイトのリンクを引き当てた先
enum SiteLinkTarget {
    case spot(RequestedSpot)
    case photo(LinkedPhoto)
    case person(String)
}

/// 開く写真（サイトのリンク、会話の写真の札・札 #545 の第2段・2026-12-16）。写真の id で同じものとみなす（`PageBox` が同じ頁かを比べる）
struct LinkedPhoto: Equatable {
    let photo: Photo
    let fromPublicFeed: Bool

    static func == (a: LinkedPhoto, b: LinkedPhoto) -> Bool { a.photo.id == b.photo.id }
}

/// 開く観光スポットの頁（サイトのリンク、見頃のお知らせ・2026-11-15 札 #618）。綴りで同じものとみなす
struct RequestedSpot: Equatable {
    let spot: OfficialSpot
    /// 「近くの観光スポット」を引く索引（`OfficialSpotView.spots`）
    let spots: [OfficialSpot]

    static func == (a: RequestedSpot, b: RequestedSpot) -> Bool { a.spot.slug == b.spot.slug }
}

/// 引き当てた結果。開けないときは、画面に出す一言を持つ
enum SiteLinkFound {
    case target(SiteLinkTarget)
    /// 消えた・使えない（もう一度押しても同じ）
    case gone(String)
    /// 読めなかった（圏外など。もう一度で開けるかもしれない）
    case failed(String)
}

/// サイトのリンクの先を引き当てる。ホーム（`GalleryView`・LINE などから届いたリンク）と会話（`ConversationLinks`）で
/// 同じもの（2026-12-21 に `GalleryView.openSiteLink` から切り出した）。開く、知らせるは呼ぶ側
@MainActor
enum SiteLinkFinder {

    static func find(_ link: SiteLink, environment: AppEnvironment, me: String?, hiding: ModerationSnapshot,
                     offline: Bool) async -> SiteLinkFound {
        switch link {
        case .spot(let slug):
            switch await environment.spots.lookUp({ $0.slug == slug }) {
            case .found(let spot, let index): return .target(.spot(RequestedSpot(spot: spot, spots: index)))
            case .absent: return .gone(SiteLinkText.spotGone)
            case .unknown: return .failed(SiteLinkText.spotFailed)
            }
        case .person(let userId):
            return .target(.person(userId))
        case .pass(let pass):
            do {
                guard let userId = try await ProfileQRSources.current(api: environment.api).resolve(pass: pass) else {
                    return .gone(SiteLinkText.passNotValid)
                }
                return .target(.person(userId))
            } catch {
                return .failed(SiteLinkText.passCheckFailed)
            }
        case .photo(let photoId):
            return await findPhoto(environment: environment, me: me, hiding: hiding, offline: offline) { _ in photoId }
        case .shortPhoto(let short):
            return await findPhoto(environment: environment, me: me, hiding: hiding, offline: offline) { photos in
                SiteLinkPhotoLookup.photoId(short: short, in: photos) ?? short
            }
        }
    }

    /// 取り直した一覧と自分の写真から探し、無ければ1枚だけ引く（ほかの人の日常は一覧に無い・お知らせの `findPhoto` と同じ考え）
    private static func findPhoto(environment: AppEnvironment, me: String?, hiding: ModerationSnapshot, offline: Bool,
                                  id: ([Photo]) -> String) async -> SiteLinkFound {
        let published = (try? await environment.gallery.fetchPhotos(force: true)).map { hiding.visible($0) }
        // 自分の写真（下書き・非公開も）。ログインしていない・読めなかったら空
        let mine: [Photo] = me == nil ? [] : (try? await environment.photos.allMyPhotos()) ?? []
        let wanted = id(mine + (published ?? []))
        switch SiteLinkPhotoLookup.find(wanted, published: published, mine: mine, offline: offline) {
        case .found(let photo, let fromPublicFeed):
            return .target(.photo(LinkedPhoto(photo: photo, fromPublicFeed: fromPublicFeed)))
        case .gone:
            let found = me == nil ? try? await environment.daily.publicPhoto(id: wanted) : try? await environment.photos.photo(id: wanted)
            guard let photo = found ?? nil, !hiding.visible([photo]).isEmpty else { return .gone(NotificationText.photoGoneMessage) }
            return .target(.photo(LinkedPhoto(photo: photo, fromPublicFeed: false)))
        case .failed:
            return .failed(NotificationText.photoOpenFailedMessage)
        }
    }
}

/// 会話の本文にあるサイトのリンク（写真・人・観光スポットなど）を、Safari に出さずに会話の上に積む（2026-12-21・
/// 1対1とグループで同じ）。アプリで開けない頁とほかのサイトは、今までどおり Safari で開く
struct ConversationLinks: ViewModifier {
    /// 1対1の会話の相手（この人の頁と写真から「メッセージ」を押したら、元の会話へ戻る）
    var peerId: String? = nil
    /// 開けなかったときの一言（会話の欄の上に出す）
    @Binding var notice: String?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var connectivity: Connectivity
    /// 開いている頁の箱（`PageBox`）
    @State private var opened: PageBox<AppPage>?
    /// 引き当てている間（続けて押しても1つだけ開く）
    @State private var opening: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                guard let link = SiteLink.parseInApp(url) else { return .systemAction }
                follow(link)
                return .handled
            })
            .overlay {
                if opening != nil {
                    ProgressView()
                        .tint(WebTheme.foreground)
                        .accessibilityLabel(L("読み込み中", "Loading"))
                }
            }
            .boxedDestination(item: $opened)
            // 引き当てている間に会話から離れたら、戻った先に勝手に積まない
            .onDisappear {
                opening?.cancel()
                opening = nil
            }
    }

    private func follow(_ link: SiteLink) {
        guard opening == nil else { return }
        notice = nil
        opening = Task { @MainActor in
            let found = await SiteLinkFinder.find(link, environment: environment, me: auth.userId,
                                                  hiding: hidden.snapshot, offline: connectivity.isOffline)
            guard !Task.isCancelled else { return }
            opening = nil
            switch found {
            // 自分の頁ならマイページへ（人の頁の形で自分を出さない・`GalleryView.openSiteLink` と同じ）
            case .target(.person(let userId)) where userId == auth.userId: TabRouter.shared.openMyPage()
            case .target(let hit): opened = .opening(AppPage(hit, peerId: peerId), over: opened)
            case .gone(let text), .failed(let text): notice = text
            }
        }
    }
}
