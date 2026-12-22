import Combine
import Foundation

/// お知らせの「コメントに続けて返す」の入口（2026-12-22）。まだ返していないコメントが2件以上あるときだけ行を出す。
///
/// お知らせの一覧を読み終えてから、コメントの付いた写真のコメントの一覧を読む（`CommentAnswers.maxPhotos` 枚まで、
/// 同時に `lanes` 本まで）。返した・飛ばしたコメントは端末が覚えている（`SettledComments`）ので、
/// 残りが2件に満たなければ1本も読まない。読んだ一覧は `freshSeconds` の間使い回す（行を押して戻るたびに読み直さない）
@MainActor
final class CommentAnswersModel: ObservableObject {

    enum Entrance: Equatable {
        case hidden
        /// 読んでいる間（行と同じ高さの骨組み）
        case checking
        /// 件数は確かなときだけ（`CommentAnswers.Result.isExact`）
        case ready(count: Int?)
    }

    @Published private(set) var entrance: Entrance = .hidden
    /// 開いている「続けて返す」の画面
    @Published var session: CommentAnswerSession? {
        didSet {
            if session == nil, let oldValue { closed(oldValue) }
        }
    }

    nonisolated static let lanes = 4
    nonisolated static let freshSeconds: TimeInterval = 120

    private var result = CommentAnswers.Result()
    private var readings: [String: Kept] = [:]
    private var me: String?
    private var blocked: Set<String> = []
    private let defaults: UserDefaults

    /// 読んだコメントの一覧の控え
    private struct Kept {
        let reading: CommentAnswers.Reading
        let at: Date
        /// そのとき探していたコメント（一覧に無かった＝消されたものも含む）
        let asked: Set<String>
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// お知らせの一覧から決め直す。画面を開いている間は変えない（閉じたときに `closed` が合わせる）
    func refresh(rows: [AppNotification], me: String?, blocked: Set<String>, gone: Set<String>,
                 social: SocialService, now: Date = Date(),
                 source: (AppNotification) -> CommentAnswers.Source?) async {
        if me != self.me {
            session = nil
            readings = [:]
            show(CommentAnswers.Result())
        }
        guard session == nil else { return }
        self.me = me
        self.blocked = blocked
        let candidates = CommentAnswers.candidates(rows: rows, me: me, blocked: blocked, gone: gone,
                                                   settled: SettledComments.ids(for: me, defaults: defaults),
                                                   source: source)
        guard candidates.count >= CommentAnswers.minimum else { return show(CommentAnswers.Result()) }
        let photoIds = CommentAnswers.photoIds(candidates)
        let missing = photoIds.filter { !isFresh($0, asked: Self.asked($0, candidates), now: now) }
        var failed = false
        if !missing.isEmpty {
            if entrance == .hidden { entrance = .checking }
            let read = await Self.readAll(missing, social: social)
            // 画面を離れた・一覧が替わった回は書かない（次の回が決める）
            guard !Task.isCancelled, session == nil, me == self.me else { return }
            for (id, reading) in read {
                // 読めなかった写真は、前に読めた一覧があればそれで決める（行を引っ込めない。件数は書かない）
                if reading == .failed { failed = true; continue }
                readings[id] = Kept(reading: reading, at: now, asked: Self.asked(id, candidates))
            }
        }
        var found = CommentAnswers.evaluate(candidates, readings: readings.mapValues { $0.reading }, me: me, blocked: blocked)
        if failed { found.isExact = false }
        SettledComments.add(found.settled + found.missing, for: me, defaults: defaults)
        show(found)
    }

    /// 続けて返す画面を開く
    func open(social: SocialService) {
        guard session == nil, case .ready = entrance, let me else { return }
        // 閉じたあとに送り終えた返信など、行を出してから片づいた分を除く
        let settled = SettledComments.ids(for: me, defaults: defaults)
        result.items.removeAll { settled.contains($0.id) }
        guard !result.items.isEmpty else { return show(result) }
        session = CommentAnswerSession(items: result.items, me: me, blocked: blocked, social: social, defaults: defaults)
    }

    private func closed(_ ended: CommentAnswerSession) {
        ended.isClosed = true
        // 送っている途中で閉じた: 送り終えたら入口の件数からも外す
        ended.onAnswered = { [weak self] id in
            guard let self else { return }
            self.result.items.removeAll { $0.id == id }
            self.show(self.result)
        }
        result.items = ended.queue.pending
        show(result)
    }

    private func show(_ next: CommentAnswers.Result) {
        result = next
        let count = next.items.count
        let entrance: Entrance = count >= CommentAnswers.minimum ? .ready(count: next.isExact ? count : nil) : .hidden
        if entrance != self.entrance { self.entrance = entrance }
    }

    /// 読んだばかりの一覧か（そのあと新しく付いたコメントを探しているなら読み直す）
    private func isFresh(_ photoId: String, asked: Set<String>, now: Date) -> Bool {
        guard let kept = readings[photoId] else { return false }
        return abs(now.timeIntervalSince(kept.at)) < Self.freshSeconds && asked.isSubset(of: kept.asked)
    }

    private static func asked(_ photoId: String, _ candidates: [CommentAnswers.Candidate]) -> Set<String> {
        Set(candidates.filter { $0.source.photo.id == photoId }.map(\.commentId))
    }

    /// 同時に `lanes` 本まで読む
    private static func readAll(_ photoIds: [String], social: SocialService) async -> [String: CommentAnswers.Reading] {
        await withTaskGroup(of: (String, CommentAnswers.Reading).self,
                            returning: [String: CommentAnswers.Reading].self) { group in
            var out: [String: CommentAnswers.Reading] = [:]
            var waiting = photoIds[...]
            for id in waiting.prefix(lanes) { group.addTask { (id, await Self.read(id, social: social)) } }
            waiting = waiting.dropFirst(lanes)
            while let (id, reading) = await group.next() {
                out[id] = reading
                if let next = waiting.popFirst() { group.addTask { (next, await Self.read(next, social: social)) } }
            }
            return out
        }
    }

    nonisolated static func read(_ photoId: String, social: SocialService) async -> CommentAnswers.Reading {
        do {
            let page = try await social.comments(photoId: photoId, signedIn: true)
            return .comments(page.items, isWhole: page.items.count >= page.count)
        } catch {
            return SocialService.isNotFound(error) ? .gone : .failed
        }
    }
}

/// 「コメントに続けて返す」の1回ぶん。**送るのは写真の詳細と同じ `PhotoDetailViewModel`**（二度押しの止め、失敗の文、
/// 書きかけの控え、メンション、ログインの確かめ）で、ここは順番だけを持つ
@MainActor
final class CommentAnswerSession: ObservableObject, Identifiable {

    nonisolated let id = UUID()

    @Published private(set) var queue: CommentAnswerQueue
    /// いまのコメントへの返信の欄（終わっていれば nil）
    @Published private(set) var composer: PhotoDetailViewModel?
    @Published private(set) var isSending = false
    /// この画面で送れた返信の数
    @Published private(set) var sentCount = 0
    /// 画面を閉じた（送っている途中で閉じたら、失敗をお知らせの画面で言う）
    var isClosed = false
    /// 返し終えたコメントを知らせる（閉じたあとに送り終えた分を、入口の件数に合わせる）
    var onAnswered: ((String) -> Void)?
    /// いまの人にはもう返せている（送る間に書き足した文が欄に残っているので、次へ進んでいない）
    @Published private(set) var isAnswered = false

    private let me: String
    private let social: SocialService
    private let defaults: UserDefaults
    private var blocked: Set<String>
    /// `composer` を作ったコメント
    private var composerId: String?
    /// 送れなかった文。同じ文をもう一度送る前に、実は届いていなかったかを確かめる
    private var failedText: String?

    init(items: [CommentAnswers.Item], me: String, blocked: Set<String>, social: SocialService,
         defaults: UserDefaults = .standard) {
        queue = CommentAnswerQueue(items)
        self.me = me
        self.blocked = blocked
        self.social = social
        self.defaults = defaults
        prepareComposer()
    }

    /// いまの欄の文を、そのコメントへの返信として送る。送れたら次へ進む。
    /// - Returns: 送れなかったとき、その理由の文（送れた・送るものが無いときは nil）
    @discardableResult
    func send() async -> String? {
        guard !isSending, let item = queue.current, let composer else { return nil }
        let text = composer.draftComment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        isSending = true
        defer { isSending = false }
        // 返事だけが届かなかった回は、返信はもう付いている。同じ文を2件付けない
        if failedText == text, await isPosted(text, to: item) {
            TypingDrafts.sent(text, on: .commentReply(photoId: item.photo.id, commentId: item.id))
            finish(item)
            return nil
        }
        failedText = nil
        guard await composer.submitComment() != nil else {
            failedText = text
            return composer.commentPostError ?? composer.errorMessage
        }
        // 送っている間に続きを書いていたら、同じ人への返信のまま残す（打った文を失わない）
        if TypingDrafts.hasText(composer.draftComment) {
            if !isAnswered { sentCount += 1 }
            isAnswered = true
            onAnswered?(item.id)
            composer.replyingTo = item.comment
            return nil
        }
        finish(item)
        return nil
    }

    /// 「この人には返さない」。もう返せていれば、このコメントを終えて次へ（同じ人のほかのコメントは飛ばさない）
    func skip() {
        guard !isSending else { return }
        if isAnswered, let id = queue.currentId {
            queue.answer(id)
            return prepareComposer()
        }
        SettledComments.add(queue.skipCurrentPerson(), for: me, defaults: defaults)
        prepareComposer()
    }

    /// 飛ばした所へ戻る
    func undoSkip() {
        guard !isSending else { return }
        SettledComments.remove(queue.undoSkip(), for: me, defaults: defaults)
        prepareComposer()
    }

    /// 写真の画面から戻った。その写真のコメントを読み直し、あちらで返したもの、消えたものを外す。読めなければそのまま
    func recheck() async {
        // 写真の画面で返した分は端末がもう覚えている。読み直しを待つ間に、同じ人へもう一度返させない
        let known = SettledComments.ids(for: me, defaults: defaults)
        let answered = queue.pending.map(\.id).filter { known.contains($0) }
        if !answered.isEmpty, !isSending {
            answered.forEach { queue.answer($0) }
            prepareComposer()
        }
        guard let photoId = queue.current?.photo.id else { return }
        let reading = await CommentAnswersModel.read(photoId, social: social)
        guard reading != .failed, !isSending else { return }
        let targets = queue.pending.filter { $0.photo.id == photoId }
        let found = CommentAnswers.evaluate(targets.map(\.candidate), readings: [photoId: reading], me: me, blocked: blocked)
        SettledComments.add(found.settled + found.missing, for: me, defaults: defaults)
        found.settled.forEach { queue.answer($0) }
        queue.remove(Set(targets.map(\.id)).subtracting(found.items.map(\.id)).subtracting(found.settled))
        prepareComposer()
    }

    /// ブロックした人のコメントを外す（写真の画面でブロックして戻った）
    func drop(blocked: Set<String>) {
        self.blocked = blocked
        queue.remove(Set(queue.items.filter { blocked.contains($0.comment.uid) }.map(\.id)))
        prepareComposer()
    }

    private func finish(_ item: CommentAnswers.Item) {
        // 送る口も覚えるが、相手のコメントが消えていてふつうのコメントになった回は覚えないので、ここでも覚える
        SettledComments.add([item.id], for: me, defaults: defaults)
        // 書き足した分を送った回は、もう数えてある
        if !isAnswered { sentCount += 1 }
        queue.answer(item.id)
        onAnswered?(item.id)
        prepareComposer()
    }

    private func isPosted(_ text: String, to item: CommentAnswers.Item) async -> Bool {
        guard case .comments(let list, _) = await CommentAnswersModel.read(item.photo.id, social: social) else { return false }
        return CommentAnswers.isAnswered(item.id, by: me, text: text, in: list)
    }

    /// いまのコメントの欄を用意する（同じコメントのままなら作り直さない——打ちかけの文と失敗の知らせを残す）
    private func prepareComposer() {
        guard composerId != queue.currentId else { return }
        composerId = queue.currentId
        failedText = nil
        isAnswered = false
        composer = queue.current.map { item in
            let composer = PhotoDetailViewModel(photoId: item.photo.id, social: social, answering: item.comment)
            composer.setUser(me)
            return composer
        }
    }
}

extension NotificationsViewModel {
    /// コメントの知らせが指す写真（行を押したときと同じ引き当て）。手元に無ければ nil
    func commentSource(_ notification: AppNotification) -> CommentAnswers.Source? {
        guard case .comment(let photo, let fromPublicFeed, _) = destination(for: notification) else { return nil }
        return CommentAnswers.Source(photo: photo, fromPublicFeed: fromPublicFeed)
    }
}
