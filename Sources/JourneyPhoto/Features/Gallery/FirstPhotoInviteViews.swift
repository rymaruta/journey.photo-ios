import SwiftUI

// MARK: - 写真の無い観光スポットへの誘いの札（2026-11-29・集客の計画の案3・`FirstPhotoInvite`）

/// 誘いの札の状態と操作（ホームの上の札 `HomeTopCardView` から切り出した・2026-11-29）。
///
/// **1つだけ持つ**（`shared`）: ホームの札が誘いを探し、投稿の画面（`RootView`）が投稿できたことを知らせる。
/// 誘いの印は端末の中だけ（`FirstPhotoInviteMemory`・人ごと）
@MainActor
final class FirstPhotoInviteModel: ObservableObject {

    static let shared = FirstPhotoInviteModel()

    /// 押して写真を読んでいる間（札の「投稿する」を丸にする・二度押しを止める）
    @Published private(set) var preparing = false
    /// 読めなかった写真（札の3行目で知らせる）
    @Published private(set) var unreadable: String?
    /// 材料（結びの表・誘いの印）を書き換えた番号。**中身が変わったときだけ上げる**（探し直しの鍵）
    @Published private(set) var revision = 0

    /// 自動の結びの表（読めていなければ nil）
    private(set) var links: SpotPhotoLinks?
    private let memory: FirstPhotoInviteMemory
    /// 索引の升（索引の書き換えの番号ごとに1回だけ作る）
    private let grids = DerivedMemo<Int, SpotGrid>()
    private let hits = DerivedMemo<Key, FirstPhotoInvite.Hit?>()

    /// 探す材料の鍵（索引は書き換えの番号・結びの表と印は `revision`）
    struct Key: Equatable {
        let trips: [LibraryTrip]
        let spotsRevision: Int
        let photos: [Photo]
        let photosKnown: Bool
        let offline: Bool
        let me: String
        let revision: Int
    }

    init(memory: FirstPhotoInviteMemory = FirstPhotoInviteMemory()) {
        self.memory = memory
    }

    /// 結びの表を入れる。**前と同じ中身なら何もしない**（ホームの読み直しのたびに探し直さない）
    func useLinks(_ table: SpotPhotoLinks) {
        guard table != links else { return }
        links = table
        revision &+= 1
    }

    /// 誘う1件（材料が変わったときだけ探す）。ログインしていなければ nil
    ///
    /// - Parameters:
    ///   - photos: 公開の一覧（**ブロックで絞る前**の全件・`GalleryViewModel.allPhotosForTheme`。頁に並ぶ写真を数える）
    ///   - photosKnown: その一覧を読めたか
    func hit(me: String?, trips: [LibraryTrip], spots: [OfficialSpot], spotsRevision: Int,
             photos: [Photo], photosKnown: Bool, offline: Bool) -> FirstPhotoInvite.Hit? {
        guard let me else { return nil }
        let key = Key(trips: trips, spotsRevision: spotsRevision, photos: photos, photosKnown: photosKnown,
                      offline: offline, me: me, revision: revision)
        return hits.value(for: key) {
            let grid = grids.value(for: spotsRevision) { SpotGrid(spots: spots) }
            return FirstPhotoInvite.pick(.init(trips: trips, spots: spots, photos: photos, photosKnown: photosKnown,
                                               links: links.flatMap(FirstPhotoInvite.knownLinks), offline: offline,
                                               declined: memory.declined(for: me)), grid: grid)
        }
    }

    /// 札を押した: その写真を読み、観光スポットを入れた投稿の画面を開く（`RootView` の投稿のシート・現像と同じ道）。
    /// **ここでは印を付けない**——投稿できたとき（`notePosted`）と「出さない」（`decline`）だけ。読めなければ札で知らせる
    func open(_ hit: FirstPhotoInvite.Hit,
              prepare: @escaping (FirstPhotoInvite.Hit) async -> [ImagePreparer.Prepared] = FirstPhotoInviteModel.prepare,
              router: TabRouter = .shared) async {
        guard !preparing else { return }
        preparing = true
        let photos = await prepare(hit)
        preparing = false
        guard !photos.isEmpty else {
            unreadable = hit.shot.id
            return
        }
        unreadable = nil
        router.openDevelopUpload(photos, published: FirstPhotoInvite.startsPublic,
                                 spot: UploadSpotTarget(hit.spot).announcing(true))
    }

    /// 写真を投稿の形に整える（端末の写真を読む・`DevelopPhotos.prepare`）
    nonisolated static func prepare(_ hit: FirstPhotoInvite.Hit) async -> [ImagePreparer.Prepared] {
        await DevelopPhotos.prepare(ids: [hit.shot.id], trip: hit.trip).photos
    }

    /// その観光スポットをもう誘わない（⋯ の「出さない」）
    func decline(_ spotId: String, userId: String?) {
        memory.decline(spotId, for: userId)
        revision &+= 1
    }

    /// 誘いから開いた投稿の画面で、その観光スポットの写真が上がった（`RootView` の `onSaved`）。もう誘わない
    func notePosted(_ photo: Photo, spot: UploadSpotTarget?, userId: String?) {
        guard let spot, SpotAutoLink.explicitSpotId(photo) == spot.spotId else { return }
        decline(spot.spotId, userId: userId)
    }
}

extension View {
    /// 誘いの札の右上の「⋯」（「この観光スポットは出さない」）と、右下の「載せる」。友達の行きたい場所の札
    /// （`friendWishActions`）と同じ形——どちらも札のボタンの**外**に重ねる（中に入れると、押した所でどちらが動くかが決まらない）。
    /// 写真を読めなかった（iCloud から落とせなかった）ときは、札の3行目で知らせて札は残す（`FirstPhotoInviteModel.open`）
    func firstPhotoInviteActions(inCarousel: Bool, preparing: Bool,
                                 post: @escaping () -> Void, mute: @escaping () -> Void) -> some View {
        self
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button(FirstPhotoInvite.muteTitle, action: mute)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text2)
                        .padding(.trailing, JPSpace.s)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                // 2026-12-21 判断: 中の言葉「札」を読み上げない。中身の名前で言う
                .accessibilityLabel(L("最初の1枚の案内のメニュー", "First photo suggestion menu"))
                .accessibilityIdentifier("home.firstPhoto.menu")
                .viewTypeBoundary()
                .padding(.trailing, inCarousel ? 0 : JPSpace.gutter)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: post) {
                    // 行の中の小ボタン（見た目 36・当たり 44・線 白 14%）。札は黒地なので白の字。読んでいる間は丸
                    Group {
                        if preparing {
                            ProgressView().tint(WebTheme.text)
                        } else {
                            Text(FirstPhotoInvite.postLabel)
                        }
                    }
                    .jpOutlineButton(.inline)
                }
                .buttonStyle(.plain)
                .disabled(preparing)
                // 読んでいる間は中が輪だけになるので、名前を外から付ける（名前の無いボタンと読まれていた・2026-12-12）
                .accessibilityLabel(FirstPhotoInvite.postLabel)
                .accessibilityValue(preparing ? L("読み込み中", "Loading") : "")
                .accessibilityHint(FirstPhotoInvite.hint)
                .accessibilityIdentifier("home.firstPhoto.post")
                .viewTypeBoundary()
                .padding(.trailing, (inCarousel ? 0 : JPSpace.gutter) + JPSpace.xs)
            }
    }
}
