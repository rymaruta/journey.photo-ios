import Foundation

/// 写真の並べ替え（2026-12-30 owner「投稿したけど、並び順変えれたら嬉しい」）。画面は `PhotoArrangeView`。
///
/// 順の一覧は持たず、写真の行に値を1つ置く（`PUT /user/photos/order`）。だから読めていない写真があっても、その写真の場所は変わらない。
/// - `profile`: プロフィールの並び。`profileAt` を投稿した時刻の代わりに使う。新しい投稿は、いつもいちばん前に出る
/// - `post`: 1つの投稿の中の順。`postOrder` の小さい順（`PhotoGroups.inPostOrder`）
struct PhotoArrange: Identifiable {

    enum Kind: String { case profile = "profileAt", post = "postOrder" }

    let id = UUID()
    let kind: Kind
    /// 動かせる写真（いまの順）
    private(set) var photos: [Photo]
    /// 動かせない写真。「元の順に戻す」のときだけ値を消す
    private(set) var pinned: [Photo] = []
    private let opened: [Photo]
    private let openedPinned: [Photo]
    /// 送って失敗した写真。書けたかもしれないので、元の順に戻しても送り直す
    private var tried: Set<String> = []

    init(profile all: [Photo], pinned ids: [String]) {
        kind = .profile
        openedPinned = all.filter { ids.contains($0.id) }
        opened = Self.sorted(all.filter { !ids.contains($0.id) })
        (photos, pinned) = (opened, openedPinned)
    }

    init(post photos: [Photo]) {
        kind = .post
        (opened, openedPinned) = (photos, [])
        self.photos = photos
    }

    mutating func move(_ id: String, to target: Int) {
        guard let from = photos.firstIndex(where: { $0.id == id }), from != target, photos.indices.contains(target) else { return }
        let photo = photos.remove(at: from)
        photos.insert(photo, at: target)
        if photos.map(\.id) == opened.map(\.id) {
            // 開いたときの順に戻った。値も元のまま（何も変えていないのと同じ）
            (photos, pinned) = (opened, openedPinned)
        } else if kind == .post {
            for index in photos.indices { photos[index].postOrder = index }
        } else {
            retime(target)
        }
    }

    /// 動かした写真に、前後の写真の間の時刻を付ける。間が無ければ、下の写真を必要な所まで1ミリ秒ずつ下げる
    private mutating func retime(_ moved: Int) {
        if moved > 0, Self.time(photos[moved - 1]) == nil {
            // 時刻の無い写真は必ず末尾に並ぶ。その下へ置く回だけ、上の写真にも時刻を付ける
            for index in 0..<moved where Self.time(photos[index]) == nil {
                photos[index].profileAt = Self.text((index > 0 ? Self.time(photos[index - 1]) ?? 0 : 0) - 1)
            }
        }
        var next: Int
        switch (moved > 0 ? Self.time(photos[moved - 1]) : nil,
                moved + 1 < photos.count ? Self.time(photos[moved + 1]) : nil) {
        case let (above?, below?): next = min((above + below) >> 1, above - 1)
        case let (above?, nil): next = above - 1
        case let (nil, below?): next = below + 1
        case (nil, nil): next = 0
        }
        photos[moved].profileAt = Self.text(next)
        for index in photos.indices.dropFirst(moved + 1) {
            guard let time = Self.time(photos[index]), time >= next else { return }
            next -= 1
            photos[index].profileAt = Self.text(next)
        }
    }

    var canReset: Bool { kind == .profile && (photos + pinned).contains { $0.profileAt != nil } }

    /// 元の順（新しい順）に戻す
    mutating func reset() {
        for index in photos.indices { photos[index].profileAt = nil }
        for index in pinned.indices { pinned[index].profileAt = nil }
        photos = Self.sorted(photos)
    }

    mutating func noteFailed(_ sent: [Photo]) { tried.formUnion(sent.map(\.id)) }

    /// 送る写真。プロフィールは値の変わった写真だけ、投稿の中は1枚でも変われば全部
    var changes: [Photo] {
        let before = Dictionary((opened + openedPinned).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = (photos + pinned).filter {
            tried.contains($0.id) || $0.profileAt != before[$0.id]?.profileAt || $0.postOrder != before[$0.id]?.postOrder
        }
        return kind == .post && !changed.isEmpty ? photos : changed
    }

    // MARK: - 並びの決まり（Web の `arrangedForProfile` と同じ。答えの表は `Tests/Fixtures/photo-arrange.json`）

    /// プロフィールの並び。**1枚も並べていなければ、受け取った順のまま**
    static func arranged(_ photos: [Photo]) -> [Photo] {
        photos.contains { $0.profileAt != nil } ? sorted(photos) : photos
    }

    static func sorted(_ photos: [Photo]) -> [Photo] {
        func key(_ photo: Photo) -> String { photo.profileAt ?? photo.createdAt ?? "" }
        return photos.sorted { key($0) == key($1) ? $0.id < $1.id : key($0) > key($1) }
    }

    /// 同じ写真に、並び順の値だけを写す
    static func copyOrder(from source: [Photo], onto photos: [Photo]) -> [Photo] {
        let values = Dictionary(source.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return photos.map { photo in
            guard let value = values[photo.id] else { return photo }
            var out = photo
            (out.profileAt, out.postOrder) = (value.profileAt, value.postOrder)
            return out
        }
    }

    private static func time(_ photo: Photo) -> Int? {
        (photo.profileAt ?? photo.createdAt).flatMap(ServerDate.parse).map { Int(($0.timeIntervalSince1970 * 1000).rounded()) }
    }

    /// 0.1 ミリ秒足すのは、小数の誤差で1ミリ秒前の字にならないように
    private static func text(_ time: Int) -> String {
        ServerDate.string(Date(timeIntervalSince1970: (Double(time) + 0.1) / 1000), fractionalSeconds: true)
    }

    // MARK: - 画面の言葉

    var title: String {
        kind == .profile ? Self.arrangeTitle : Self.postTitle
    }
    static var arrangeTitle: String { L("並び順を変える", "Change order") }
    static var postTitle: String { L("写真の順番を変える", "Reorder photos in post") }

    var hint: String {
        let how = L("長押しして動かします。", "Touch and hold a photo to move it. ")
        if kind == .post { return how + L("1枚目が表紙になります。", "The first photo is the cover.") }
        return pinned.isEmpty ? how
            : how + L("ピン留めした写真は、いつも先頭に出ます。", "Pinned photos always come first.")
    }

    /// 送れなかった知らせ。サーバーにまだ口が無い回（404）は、そう分かる文にする
    static func failure(_ error: Error) -> String {
        if (error as? APIError)?.isMissingRoute == true {
            return L("いまは並び順を変えられません。時間をおいてもう一度お試しください。",
                     "You can't change the order right now. Try again later.")
        }
        return (error as? LocalizedError)?.errorDescription ?? L("保存できませんでした", "Couldn't save")
    }
}
