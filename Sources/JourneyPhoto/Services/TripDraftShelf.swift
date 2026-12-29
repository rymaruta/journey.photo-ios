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
    /// 投稿した日と位置（写真が変わったあと、初めて使うときに作る）
    private var posted: [LibraryTrips.PostedShot]?

    /// ホームが自分の写真を読んだ（`owner` が nil なら、読めていない・人が替わった）
    func note(photos: [Photo], owner: String?) {
        guard self.owner != owner || self.photos != photos else { return }
        self.owner = owner
        self.photos = photos
        posted = nil
        revision += 1
    }

    /// 旅の写真が上がった（ホームの札を下ろす・`DevelopProgress.postedEnd`）。**送る前には下ろさない**
    /// （前は投稿の画面を開いただけで「二度と出さない」にしていて、やめた人にも戻らなかった・2026-12-28）
    func markPosted(_ trip: LibraryTrip, for userId: String?, store: DevelopProgressStore = .forHome(), now: Date = Date()) {
        store.markPosted(trip, for: userId, now: now)
        revision += 1
    }

    /// 送っている旅が変わった（`PostUploadCenter.heldTripIds`）
    func noteChanged() { revision += 1 }

    /// 同じ旅を前に載せた束の印（`TripBook.groupToContinue`）。自分の写真がまだ読めていなければ nil
    func groupToContinue(_ trip: LibraryTrip, for userId: String?) -> String? {
        guard let userId, owner == userId else { return nil }
        return TripBook.groupToContinue(trip, in: photos)
    }

    /// 撮った日（`YYYY-MM-DD`）だけが分かっている写真で同じことをする（「旅の写真から」で選んだ写真）
    func groupToContinue(days: [String], for userId: String?) -> String? {
        guard let userId, owner == userId, let first = days.min(), let last = days.max() else { return nil }
        return TripBook.groupToContinue(from: String(first.prefix(10)), to: String(last.prefix(10)), in: photos)
    }

    /// いま出す旅の下書き（新しい順）
    func drafts(for userId: String?, trips: DeviceTripShelfStore = .shared, store: DevelopProgressStore = .forHome(),
                now: Date = Date()) -> [Draft] {
        guard let userId else { return [] }
        let closed = store.closed(for: userId).union(PostUploadCenter.shared.heldTripIds)
        let preview = DevelopPreview.trips(now: now)
        if !preview.isEmpty {
            let names = DevelopPreview.names(now: now)
            return DevelopTrips.drafts(books: preview, now: now, closed: closed)
                .map { Draft(trip: $0, name: names[$0.id]) }
        }
        guard owner == userId, trips.hasCompleted else { return [] }
        let shots = posted ?? LibraryTrips.postedShots(of: photos)
        posted = shots
        return DevelopTrips.drafts(books: trips.books(posted: shots, isMine: true), now: now, closed: closed)
            .map { Draft(trip: $0, name: trips.names[$0.id]) }
    }
}
