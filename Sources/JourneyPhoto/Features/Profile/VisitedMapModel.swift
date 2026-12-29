import SwiftUI
import Combine

/// 行った県マップの画面の状態（札 #503）。記録の判定・保存は Core（`VisitedPrefectures`・
/// `VisitedPrefectureStore`）が持ち、ここは**画面の操作を記録の変更に結ぶ**だけ。
///
/// 2026-11-29 判断（札 #763）・案1「行った所を行った県にまとめる」（承認済みの頁: https://claude.ai/artifact/PUaGFFjg5bxSC8XU5XqMAr）:
/// - **写真で分かった県は押さなくても塗る**（`VisitedPrefectures.photoPrefectures`・メダル「都道府県」と同じ当て方）。
///   写真の候補・「候補から外す」はなくした
/// - **県を押すと札が開き、その県のスタンプが出る。** 回数は札の「−1 回」「＋1 回」で変える（写真の無い旅を足すときだけ）。
///   2026-11-10 の案 A（押す＝1 回足す・押した県の小さな帯）はやめた: 写真の県を見るために押すたびに回数が増えてしまうため
/// - 戻し方: 「ひとつ戻す」（20手）・札の ＋− のあとの「取り消す」（5秒）
/// - 祝い（`celebration`）は周が増えたときに1回だけ。開いた時点・写真を読んだ時点ですでにそろっていれば出さない
/// - 保存のたびに端末へ書く。サーバーには送らない
@MainActor
final class VisitedMapModel: ObservableObject {

    /// 写真から県を調べる状態（記録そのものとは別。失敗しても記録は残る）
    enum PhotosState: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    struct Toast: Equatable {
        let id: Int
        let message: String
        /// 読み上げの文（無ければ `message`）。回数は本当の数で読む（画面の字は「3+回」）
        var spoken: String? = nil
        /// 「取り消す」を添えるか（上限の知らせには添えない）
        var offersUndo = true
    }

    @Published private(set) var record = VisitedPrefectures()
    @Published private(set) var history = VisitedHistory()
    @Published private(set) var photosState: PhotosState = .idle
    /// 読めなかったあとの読み直しの最中。**状態は `failed` のまま**にし、帯と数を消さずに「もう一度」だけ止める
    @Published private(set) var isRereading = false
    /// 県ごとの自分の写真（新しい順・県の札の写真の帯・2026-11-12 判断）。画面が読んだ自分の写真から県で分けるだけ
    /// （新しい口なし・塗りと同じ当て方 `PrefectureResolver`）。数える写真（公開・`isCountable`）だけ——塗りと
    /// 「写真 n 枚」をそろえる（下書きの写真しかない県に写真の帯を出さない・札 #763 確かめ役 8）
    @Published private(set) var photosByPrefecture: [String: [Photo]] = [:]
    /// 足した合図の通し番号と県（地図の「＋1」）
    @Published private(set) var addPulse = 0
    private(set) var addPulsePrefecture: String?
    @Published private(set) var toast: Toast?
    /// 祝い。画面が閉じるまで出し続け、`dismissCelebration` で消す
    @Published private(set) var celebration: VisitedPrefectures.Celebration?
    /// 札（県）を開いている県
    @Published var selected: String?
    /// 数が変わったあとの読み上げ（`UIAccessibility.post` は画面が行う）
    @Published private(set) var announcement: String?
    /// 触覚の合図（値が変わったら鳴らす）。足す・引く・戻すは軽く、周がそろったときだけ成功
    @Published private(set) var lightTick = 0
    @Published private(set) var successTick = 0
    /// 上限（99回）に達して足せなかったときの警告の触覚
    @Published private(set) var warningTick = 0
    /// VoiceOver が動いているとき「取り消す」を長く残す（押す前に消えない・`VisitedMapScreen` が渡す）
    var voiceOverOn = false

    private(set) var userId: String?
    private let store: VisitedPrefectureStore
    /// 写真の県の置き場（マイページの札と同じ1つ）
    private let photoPrefectures: VisitedPhotoPrefectures
    private let now: () -> Date
    private let calendar: Calendar
    private var toastCounter = 0

    /// 「取り消す」を出しておく秒数
    nonisolated static let toastSeconds: Double = 5
    /// VoiceOver のときの秒数（読み上げを聞いてから押せる長さ）
    nonisolated static let voiceOverToastSeconds: Double = 30
    init(store: VisitedPrefectureStore = VisitedPrefectureStore(), now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current, photoPrefectures: VisitedPhotoPrefectures = .shared) {
        self.store = store
        self.photoPrefectures = photoPrefectures
        self.now = now
        self.calendar = calendar
    }

    // MARK: - 読む

    var today: String { VisitedDay.string(from: now(), calendar: calendar) }

    var breakdown: (fromPhotos: Int, byHand: Int) {
        let b = record.breakdown
        return (b.fromPhotos, b.recordedOnly)
    }

    /// 地図に塗られた県が無い（記録も写真の県も無い）
    var isEmpty: Bool { record.visitedCount == 0 }

    // MARK: - 開く

    /// 人が替わったら読み直す。**開いた時点ですでにそろっていれば祝わない**（`settleOnOpen`）
    func open(userId: String?) {
        if self.userId != userId {
            history.removeAll()
            toast = nil
            celebration = nil
            selected = nil
            photosByPrefecture = [:]
            photosState = .idle
            isRereading = false
        }
        self.userId = userId
        record = store.load(for: userId)
        // 写真の県は置き場から（この起動で読めた分・マイページの札と同じ数）。端末には書かない
        record.setPhotoPrefectures(photoPrefectures.prefectures(for: userId))
        let before = record
        record.settleOnOpen()
        if record != before { persist() }
    }

    /// 画面写真のための見本（Debug のみ・`PreviewSession.visitedMapSeed`）。端末には書かない
    func seedForPreview(_ seed: VisitedPrefectures) {
        record = seed
        record.settleOnOpen()
        history.removeAll()
    }

    /// 画面写真のための写真の県（Debug のみ・`PreviewSession.visitedMapPhotoSeed`）。自分の写真の口を叩かずに塗りを出す
    func seedPhotosForPreview(_ prefectures: [String]) {
        photoPrefectures.update(prefectures, for: userId)
        record.setPhotoPrefectures(prefectures)
        record.settleAfterPhotos()
        photosState = .loaded
    }

    func beginLoadingPhotos() {
        switch photosState {
        case .loaded: break
        case .failed: isRereading = true
        case .idle, .loading: photosState = .loading
        }
    }

    /// 読み終える前にやめた（画面を離れた）。「もう一度」を押せるように戻す
    func cancelLoadingPhotos(readBy reader: String?) {
        guard reader == userId else { return }
        isRereading = false
    }

    /// 自分の写真から写真の県を塗る。数える写真はメダルと同じ（`VisitedPhotoPrefectures.resolve`）。
    /// 結果は置き場へも書く（マイページの札がこの数を使う）
    func applyPhotos(_ photos: [Photo], spots: [OfficialSpot]) {
        applyPhotos(photos, spots: spots, readBy: userId)
    }

    /// 読み始めた人（`reader`）が今の人のときだけ書く。読んでいる間にログアウト・別の人に替わったら、
    /// 前の人の写真の県を次の人の分として書かない（札 #763 見直し 3）
    func applyPhotos(_ photos: [Photo], spots: [OfficialSpot], readBy reader: String?) {
        guard reader == userId else { return }
        let resolver = PrefectureResolver(spots: spots)
        let found = VisitedPhotoPrefectures.resolve(photos, spots: spots)
        photoPrefectures.update(found, for: userId)
        record.setPhotoPrefectures(found)
        // 写真で増えた周は、押して足したものではないので祝わない
        record.settleAfterPhotos()
        photosByPrefecture = Self.group(photos, by: resolver)
        photosState = .loaded
        isRereading = false
        persist()
    }

    /// 写真を県で分ける（数える写真だけ・県の分からない写真は入れない・並びは渡された順のまま）
    static func group(_ photos: [Photo], by resolver: PrefectureResolver) -> [String: [Photo]] {
        var out: [String: [Photo]] = [:]
        for photo in photos where PrefectureResolver.isCountable(photo) {
            guard let name = resolver.prefecture(of: photo) else { continue }
            out[name, default: []].append(photo)
        }
        return out
    }

    func failPhotos(readBy reader: String?) {
        guard reader == userId else { return }
        photosState = .failed
        isRereading = false
    }

    func failPhotos() { failPhotos(readBy: userId) }

    /// 読めなかった回に、前に読めた写真の県を塗ったままか（失敗の文を状態に合わせる）
    var showsSavedPhotoPrefectures: Bool { photosState == .failed && !record.photoPrefectures.isEmpty }

    /// 本人が足した記録があるか（「記録をすべて外す」を出すか。写真の県は外せない）
    var hasRecordedVisits: Bool { !record.visits.isEmpty }

    // MARK: - 地図・一覧を押す

    /// 県を押した（地図・一覧・読み上げの既定の操作）: 札を開く。回数は変えない
    func openCard(_ prefecture: String) {
        guard RegionList.prefectures.contains(prefecture) else { return }
        selected = prefecture
    }

    /// 地図の指を離したときの結果（`VisitedMapTouch.onRelease`）。押した・長押しした指は札を開く。
    /// 動かした・ピンチした・長押しで札を開き終えた指は何もしない
    func release(_ outcome: VisitedMapTouch.Outcome, on prefecture: String) {
        switch outcome {
        case .open: openCard(prefecture)
        case .none: break
        }
    }

    // MARK: - 記録の変更

    /// 1 回足す（札の「＋1 回」・読み上げの操作）。同じ日でも確かめずに足す（2026-11-10 owner）
    func add(_ prefecture: String) {
        guard record.count(prefecture) < VisitedPrefectures.maxCount else {
            // 黙って何も起きないままにしない: 一言と警告の触覚
            warningTick += 1
            announcement = VisitedMapText.limitReached(prefecture)
            toastCounter += 1
            let notice = Toast(id: toastCounter, message: VisitedMapText.limitReached(prefecture), offersUndo: false)
            toast = notice
            scheduleToastEnd(notice.id)
            return
        }
        guard let change = record.add(prefecture, day: today, photoDay: firstPhotoDay(prefecture)) else { return }
        history.push(change)
        addPulsePrefecture = prefecture
        addPulse += 1
        finish(message: VisitedMapText.recorded(prefecture, count: record.count(prefecture)), name: prefecture,
               messageSpoken: VisitedMapText.recorded(prefecture, count: record.count(prefecture), spoken: true))
    }

    /// その県のいちばん古い写真の日（写真の 1 回ぶんの日・`VisitedPrefectures.add`）
    func firstPhotoDay(_ prefecture: String) -> String? {
        (photosByPrefecture[prefecture] ?? []).compactMap(StampBook.day(of:)).min()
    }

    /// 札の「−1 回」: 1 回減らす（0 回で記録を外す。写真の県は 1 回より下げない）。
    /// 写真の県で減らせないとき（読み上げの操作から来る）は、黙らず理由を読み上げる
    func remove(_ prefecture: String) {
        if record.isFromPhotos(prefecture), !record.canRemove(prefecture) {
            warningTick += 1
            announcement = VisitedMapText.photoFloorNote
            return
        }
        apply(record.removeLast(prefecture)) { name, count, spoken in VisitedMapText.reduced(name, count: count, spoken: spoken) }
    }

    /// 「47県ぜんぶ行った」（確認のあとで）
    func markAllVisited() {
        guard let change = record.markAllVisited(day: today) else { return }
        history.push(change)
        finish(message: VisitedMapText.recordedAllToast, name: nil, celebrates: false)
    }

    /// 「記録をすべて外す」（確認のあとで）
    func clearAll() {
        guard let change = record.clearAll() else { return }
        history.push(change)
        finish(message: VisitedMapText.clearedAllToast, name: nil)
    }

    /// 日付を直す（札の日付の行）
    func changeDay(_ prefecture: String, at index: Int, to day: String) {
        guard VisitedDay.isValid(day), let change = record.changeDay(prefecture, at: index, to: day) else { return }
        history.push(change)
        persist()
        objectWillChange.send()
    }

    /// 「取り消す」（直後のトースト）・「ひとつ戻す」（右上）はどちらも一手戻す
    func undo() {
        guard let change = history.undo(on: &record) else { return }
        toast = nil
        lightTick += 1
        persist()
        if change.after.count == 1, let name = change.after.keys.first {
            announcement = VisitedMapText.changeAnnouncement(name, count: record.count(name), visited: record.visitedCount)
        } else {
            announcement = VisitedMapText.ratio(record.visitedCount)
        }
    }

    var canUndo: Bool { history.canUndo }

    func dismissCelebration() { celebration = nil }

    func clearAnnouncement() { announcement = nil }

    // MARK: - 内部

    /// 1 県の変更を記録の履歴・保存・トースト・読み上げ・祝いに結ぶ
    private func apply(_ change: VisitedChange?, message: (String, Int, Bool) -> String) {
        guard let change, let name = change.after.keys.first else { return }
        history.push(change)
        finish(message: message(name, record.count(name), false), name: name,
               messageSpoken: message(name, record.count(name), true))
    }

    /// - celebrates: false なら、そろった周は「見せた」ことにだけして祝わない（「47県ぜんぶ行った」の一括は
    ///   本人がまとめて申告したもので、祝う場面ではない）
    private func finish(message: String?, name: String?, celebrates: Bool = true, messageSpoken: String? = nil) {
        let celebrated = record.takeCelebration()
        let celebrating = celebrated != nil && celebrates
        if celebrating, let celebrated {
            celebration = celebrated
            // 触覚は成功の1回だけ（軽い触覚と重ねない）
            successTick += 1
        } else {
            lightTick += 1
        }
        persist()
        if let message {
            toastCounter += 1
            let current = Toast(id: toastCounter, message: message, spoken: messageSpoken)
            toast = current
            scheduleToastEnd(current.id)
        } else {
            toast = nil
        }
        var spoken = name.map {
            VisitedMapText.changeAnnouncement($0, count: record.count($0), visited: record.visitedCount)
        } ?? VisitedMapText.ratio(record.visitedCount)
        // 祝いは目で見る札なので、VoiceOver の人にも文で伝える
        if celebrating, let celebrated {
            spoken = "\(VisitedMapText.celebrationTitle(celebrated))。\(spoken)"
        }
        announcement = spoken
    }

    private func scheduleToastEnd(_ id: Int) {
        Task { [weak self] in
            let seconds = self?.voiceOverOn == true ? Self.voiceOverToastSeconds : Self.toastSeconds
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, self.toast?.id == id else { return }
            self.toast = nil
        }
    }

    private func persist() { store.save(record, for: userId) }
}
