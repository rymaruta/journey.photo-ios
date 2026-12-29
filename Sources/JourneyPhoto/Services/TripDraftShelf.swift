import Foundation
import Combine

/// 投稿の入口の「旅の下書き」に出す旅（2026-12-27 判断・札 #874 の 6・板 EntryPostA）。
///
/// 旅は端末の一冊（`DeviceTripShelfStore`）、投稿済みかどうかは**ホームが読んだ自分の写真**で決める。
/// 写真の一覧を開くたびに読み直さないので、開いた瞬間から正しい数が出る。
/// ホームがまだ読めていない・端末の写真を読み終えていない間は空（少ない数や多い数を見せて、あとから跳ねさせない）
@MainActor
final class TripDraftShelf: ObservableObject {

    static let shared = TripDraftShelf()

    /// 一覧に出す1件
    struct Draft: Identifiable, Equatable {
        let trip: LibraryTrip
        let name: String?
        var id: String { trip.id }
        var title: String { DeviceTrips.tripTitle(of: trip, name: name) }
    }

    /// 自分の写真か、出さない旅が変わった回数
    @Published private(set) var revision = 0

    private var owner: String?
    private var photos: [Photo] = []
    /// いま上がったばかりの写真（`add`）。ホームの読み直しに入ってくるまで足しておく
    private(set) var added: [Photo] = []
    /// 投稿した日と位置（写真が変わったあと、初めて使うときに作る）
    private var posted: [LibraryTrips.PostedShot]?

    /// ホームが自分の写真を読んだ（`owner` が nil なら、読めていない・人が替わった）
    func note(photos: [Photo], owner: String?) {
        let ids = Set(photos.map(\.id))
        added = owner == nil || owner != self.owner ? [] : added.filter { !ids.contains($0.id) }
        let photos = photos + added
        guard self.owner != owner || self.photos != photos else { return }
        self.owner = owner
        self.photos = photos
        posted = nil
        revision += 1
    }

    /// 写真が上がった（一部だけ上がった回も・`PostUploadCenter`）。**ホームが読み直すのを待たない**——ほかの札にいる間は
    /// 読み直さないので、投稿の入口に、載せた写真も入った旅がそのまま並んでいた（2026-12-29）
    func add(_ posted: [Photo], for userId: String?) {
        guard !posted.isEmpty, let userId, owner == userId else { return }
        let had = Set(photos.map(\.id))
        let new = posted.filter { !had.contains($0.id) }
        guard !new.isEmpty else { return }
        added += new
        photos += new
        self.posted = nil
        revision += 1
    }

    /// 旅の写真が上がった（ホームの札を下ろす・`DevelopProgress.postedEnd`）。**送る前には下ろさない**
    /// （前は投稿の画面を開いただけで「二度と出さない」にしていて、やめた人にも戻らなかった・2026-12-28）
    func markPosted(_ trip: LibraryTrip, for userId: String?, store: DevelopProgressStore = .forHome(), now: Date = Date()) {
        store.markPosted(trip, for: userId, now: now)
        revision += 1
    }

    /// 送っている写真が変わった（`PostUploadCenter.heldShotIds`）
    func noteChanged() { revision += 1 }

    /// もう投稿の途中にある端末の写真（係が送っている写真と、送信の控えか下書きに残っている写真・2026-12-29）。
    /// **旅の id ではなく写真で見る**——同じ写真が、ホームの旅、今日撮った写真、旅行プランの一冊の別々の id に入っている
    func heldShotIds(for userId: String?, drafts: UploadDraftStore = UploadDraftStore()) -> Set<String> {
        guard let userId else { return [] }
        if kept?.userId != userId || kept?.changes != UploadDraftStore.changes {
            kept = (userId, UploadDraftStore.changes, drafts.tripShotIds(for: userId))
        }
        return PostUploadCenter.shared.heldShotIds.union(kept?.ids ?? [])
    }

    /// 下書きと控えの分（記録が書き換わったときだけ読み直す）
    private var kept: (userId: String, changes: Int, ids: Set<String>)?

    /// 同じ旅を前に載せた束の印（`TripBook.groupToContinue`）。自分の写真がまだ読めていなければ nil
    func groupToContinue(_ trip: LibraryTrip, for userId: String?) -> String? {
        guard let userId, owner == userId else { return nil }
        return TripBook.groupToContinue(trip, in: photos)
    }

    /// いま出す旅の下書き（新しい順）
    func drafts(for userId: String?, trips: DeviceTripShelfStore = .shared, store: DevelopProgressStore = .forHome(),
                now: Date = Date()) -> [Draft] {
        guard let userId else { return [] }
        let held = heldShotIds(for: userId)
        func closed(_ books: [LibraryTrip]) -> Set<String> { DevelopTrips.closed(store.closed(for: userId), books: books, held: held) }
        let preview = DevelopPreview.trips(now: now)
        if !preview.isEmpty {
            let names = DevelopPreview.names(now: now)
            return DevelopTrips.drafts(books: preview, now: now, closed: closed(preview))
                .map { Draft(trip: $0, name: names[$0.id]) }
        }
        guard owner == userId, trips.hasCompleted else { return [] }
        let shots = posted ?? LibraryTrips.postedShots(of: photos)
        posted = shots
        let books = trips.books(posted: shots, isMine: true)
        return DevelopTrips.drafts(books: books, now: now, closed: closed(books))
            .map { Draft(trip: $0, name: trips.names[$0.id]) }
    }
}
