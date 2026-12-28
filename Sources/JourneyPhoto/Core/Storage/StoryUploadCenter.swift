import Foundation
import Combine
// 背面に回っても送り終えるまで少し待ってもらう（`beginBackgroundTask`）
import UIKit

/// **ストーリーを裏で送る係**（板 27「投稿した直後——上がるまで自分の輪が進み具合を示す」）。
///
/// 以前は投稿画面の中で送り終えるまで待ち、その間は画面を閉じられなかった
/// （`interactiveDismissDisabled`）。いまは「ストーリーに投稿」で画面を閉じ、
/// ここが順に送る。ホームの自分の輪は `phase` を見て進み具合と「送信中…」を出す。
///
/// 🔴 **途中で失敗したら、そこで止める**（投稿画面にあった決まりをそのまま移した）。
/// 残りを出し続けると「何本出たのか」が誰にも分からなくなる。出たぶんは残し、
/// **送れなかった残りは捨てずに持つ**——輪から「もう一度送る」か「やめる」を選ぶ。
///
/// 🔴 **送り終えていない並びは端末にも書く**（`directory`）。以前はメモリだけで、
/// 送っている途中にアプリを強制終了すると投稿が黙って消えた。起動し直したら
/// 「送れませんでした」として戻し、輪から送り直すかやめるかを選ばせる
/// （黙って送り直さない——閉じた人が「出したつもりか」は分からない）。
@MainActor
final class StoryUploadCenter: ObservableObject {

    static let shared = StoryUploadCenter(directory: defaultDirectory, keepsAliveInBackground: true)

    /// 1本ぶん。**焼き込み済みの画像**を持つ（文字の配置は投稿画面の中の話）
    struct Job: Identifiable {
        let id: UUID
        /// 見せる相手。**既定の値を置かない**（`StoryAudience` の注記）。送り直しも、起動し直しも、この値のまま送る
        let audience: StoryAudience
        let imageData: Data
        let caption: String
        let location: String
        let coords: Photo.Coords?
        let song: Photo.Song?
        let durationSec: Int
        let archive: Bool
        /// 返信を受けるか（切ったときだけサーバーへ `false` を送る）
        let allowReplies: Bool
        /// 写真の上にデータで置くもの（投票と、そのときのひとこと・`StoryPostText.list`）。
        /// 無ければ送らない
        let texts: [StoryPostText]?
        /// 曲の札をこの写真に焼き込んだか（見る画面の ♪ の行を出さない）
        let songOnPhoto: Bool
        /// 撮影地の札をこの写真に焼き込んだか（見る画面は固定の撮影地の札を出さない・札 #499）
        let locationOnPhoto: Bool
        /// 動画の本体（札 #500）。**動画の1本は `imageData` に表紙の1コマ（JPEG）を持ち、本体はここ**。
        /// 無ければ写真
        var video: Video?
        /// 上げ終えた画像（送り直しで二重に出さないための目印・`StoryService.post`）
        var uploaded: StoryService.UploadedMedia?
        /// 紹介した写真の id（札 #541 の ①・写真の詳細の「ストーリーに載せる」）。紹介でなければ nil
        var sharedPhotoId: String? = nil
        /// 写真に焼き込んだ文字の文（`StoryTextEditing.photoText`）。無ければ nil
        var photoText: String? = nil
        /// 作る画面に戻すための、焼き込む前の1枚（文字・投票を動かせる形）。**メモリだけ**（端末には書かない）。
        /// 言葉の判定で断られたとき、作る画面へ戻して書いた文を直してもらう（`takeBackForEditing`・2026-11-26 判断）。
        /// 動画の1本・起動し直して戻した並びは nil（戻せないので「やめる」だけ）
        var editShot: StoryDraftStore.ShotInput? = nil

        init(id: UUID = UUID(), audience: StoryAudience, imageData: Data, caption: String, location: String,
             coords: Photo.Coords?, song: Photo.Song?, durationSec: Int, archive: Bool,
             allowReplies: Bool = true, texts: [StoryPostText]? = nil,
             songOnPhoto: Bool = false, locationOnPhoto: Bool = false,
             video: Video? = nil,
             uploaded: StoryService.UploadedMedia? = nil,
             sharedPhotoId: String? = nil, photoText: String? = nil) {
            self.id = id
            self.audience = audience
            self.imageData = imageData
            self.caption = caption
            self.location = location
            self.coords = coords
            self.song = song
            self.durationSec = durationSec
            self.archive = archive
            self.allowReplies = allowReplies
            self.texts = texts
            self.songOnPhoto = songOnPhoto
            self.locationOnPhoto = locationOnPhoto
            self.video = video
            self.uploaded = uploaded
            self.sharedPhotoId = sharedPhotoId
            self.photoText = photoText
        }
    }

    /// 動画の本体（端末の中のファイル）と送る種類（`StoryVideoRules.allowedFileTypes`）
    struct Video: Equatable {
        let fileURL: URL
        let fileType: String
    }

    /// 1本を送る手順。2つ目の引数で「上げ終えた画像」を係に覚えさせる（nil で忘れる）
    // 控えに書く口は送る糸へ渡すので @Sendable（2026-11-25 Swift 6）
    typealias Send = (Job, @escaping @MainActor @Sendable (StoryService.UploadedMedia?) -> Void) async throws -> Void

    enum Phase: Equatable {
        case idle
        /// `done` 本出して、全部で `total` 本
        case sending(done: Int, total: Int)
        /// 止まった。`remaining` 本が手元に残っている
        case failed(message: String, remaining: Int)
    }

    @Published private(set) var phase: Phase = .idle
    /// 止まった理由が言葉の判定の断り（`content_rejected`・2026-11-26）。**同じ文では通らないので送り直さない**
    /// （`retry` が受けない）。作る画面へ戻して直す（`takeBackForEditing`）か、やめるかを選ぶ
    @Published private(set) var needsEditing = false
    /// **全部送り終えた回数。** 輪はこれを見て一覧を読み直す
    /// （回数で伝えるのは `TabRouter` と同じ理由——真偽値だと2回目が効かない）
    @Published private(set) var finished = 0

    private var pending: [Job] = []
    private var total = 0
    private var send: Send?
    private var onAllSent: (() -> Void)?
    /// 様子の知らせ（`ToastCenter` へ・板 P41 案3）。どの画面の上でも出る
    private weak var toasts: ToastCenter?
    /// 試験で出来事を受ける口（渡されていれば `toasts` より先に呼ぶ）
    var onNotice: ((StoryUploadNotice.Event) -> Void)?
    /// 🔴 **誰の投稿か。** 係はアプリに1つなので、ログインし直した別の人の
    /// トークンで前の人の写真を出してしまわないよう、送る前に毎回照らす
    private var ownerId: String?
    private var currentUserId: (() -> String?)?
    /// 🔴 **捨てた並びの送信を続けさせない番号。** 送信の返事を待つ間に捨てる
    /// （ログアウト・やめる）と、戻ってきた `run` が空の並びから取り出して落ちる
    private var generation = 0
    /// 本人が輪の「送信をやめる」を押した（`cancelSending`）。いま送っている1本のあとで止める
    private var stopRequested = false

    /// 起動し直して戻した並びを送るための手順（`configure`）。
    /// 戻した並びには投稿画面が渡した手順が無いので、アプリが起動時に渡す
    private var defaultSend: Send?
    private var defaultCurrentUserId: (() -> String?)?
    /// 捨てた並びの、上げ終えていた画像を片づける
    private var discardUpload: ((String) async -> Void)?
    /// 戻した並びを送り終えたときに下書きを片づける（`draftToClear` を渡す）。
    /// 戻した並びには投稿画面の `onAllSent` が無いので、アプリが起動時に渡す
    private var clearDraft: ((String) -> Void)?
    /// 送り終えたら片づける下書きの印（`StoryDraftStore.Draft.savedAt`）。
    /// 端末にも書く——書かないと、起動し直して送った回に下書きが残り、
    /// 「続きから」で同じ投稿をもう1本出しやすい
    private var draftToClear: String?

    /// 送り終えていない並びを書く場所。nil ならメモリだけ（試験）
    private let directory: URL?
    private let keepsAliveInBackground: Bool

    /// 送っている最中か、失敗した残りを持っているか（新しい投稿を受けない）
    var isBusy: Bool { phase != .idle }

    /// いま送っている（送れずに持っている）並びの元の下書きの印。投稿画面はこの下書きに
    /// 「続きから」を出さない——送っている最中の下書きを戻すと、同じ投稿を二重に出しやすい
    var pendingDraftStamp: String? { draftToClear }

    static var defaultDirectory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("story-uploads", isDirectory: true)
    }

    init(directory: URL? = nil, keepsAliveInBackground: Bool = false) {
        self.directory = directory
        self.keepsAliveInBackground = keepsAliveInBackground
        restore()
    }

    /// 起動し直して戻した並びを送る手順を渡す（アプリの起動時に1回）
    func configure(toasts: ToastCenter? = nil,
                   currentUserId: @escaping () -> String?,
                   send: @escaping Send,
                   discardUpload: @escaping (String) async -> Void,
                   clearDraft: @escaping (String) -> Void = { _ in }) {
        if let toasts { self.toasts = toasts }
        defaultCurrentUserId = currentUserId
        defaultSend = send
        self.discardUpload = discardUpload
        self.clearDraft = clearDraft
    }

    /// 送り始める。**前の投稿が片付いていなければ受けない**（false）——
    /// 2つの並びが混ざると、どれが出たのか分からなくなる
    @discardableResult
    func start(_ jobs: [Job],
               ownerId: String,
               currentUserId: @escaping () -> String?,
               draftToClear: String? = nil,
               send: @escaping Send,
               onAllSent: @escaping () -> Void = {}) -> Bool {
        guard !isBusy, !jobs.isEmpty, !ownerId.isEmpty else { return false }
        pending = jobs
        self.draftToClear = draftToClear
        total = jobs.count
        self.ownerId = ownerId
        self.currentUserId = currentUserId
        self.send = send
        self.onAllSent = onAllSent
        // 🔴 **その場で「送信中」にする。** 裏の `Task` が動き出すまで `.idle` のままだと、
        // その隙の二度押しをもう1本として受けてしまう（テストで捕まえた）。
        // 輪もこの瞬間から「送信中…」を出せる
        phase = .sending(done: 0, total: total)
        persist(writingImages: true)
        // 作る画面はすぐ閉じるので、移った先の画面で「送っています」を出す
        notice(.sending(done: 0, total: total))
        Task { await run() }
        return true
    }

    /// 送っているストーリーをやめる（輪の「送信をやめる」・写真の投稿の `PostUploadCenter.cancelSending` と同じ形）。
    /// **いま送っている1本は最後まで通し、残りは上げ始めない。** 残りは捨てずに持ち、送れなかった並びとして
    /// 輪から「もう一度送る」「送れていない分を削除」を選べる（2026-11-30。前は送っている間に輪を押しても何も起きなかった）
    func cancelSending() {
        guard case .sending = phase else { return }
        stopRequested = true
    }

    /// 失敗した残りをもう一度送る
    func retry() {
        // 言葉の判定で断られた並びは送り直さない（同じ文では何度送っても断られる）
        guard case .failed = phase, !pending.isEmpty, !needsEditing else { return }
        stopRequested = false
        phase = .sending(done: total - pending.count, total: total)
        notice(.sending(done: total - pending.count, total: total))
        Task { await run() }
    }

    /// 失敗した残りを捨てる（出せたぶんはそのまま）。
    /// **上げ終えていた画像も片づける**（使われている鍵はサーバーが消さない）。
    /// 🔴 **1本でも出ていたら、元の下書きも片づける**（送り終えたときと同じ `clearDraft`）。
    /// 残すと印が消えて「続きから」が出て、出た1本をもう一度出しやすい。
    /// 1本も出ていなければ残す（下書きから出し直せる）
    func discard() {
        guard case .failed = phase else { return }
        if total - pending.count > 0, let draftToClear { clearDraft?(draftToClear) }
        let keys = pending.compactMap { $0.uploaded?.key }
        if let discardUpload, !keys.isEmpty {
            Task {
                for key in keys { await discardUpload(key) }
            }
        }
        reset()
    }

    /// 作る画面へ戻せるか（言葉の判定で断られ、残りの全部に焼き込む前の1枚がある）
    var canTakeBackForEditing: Bool {
        guard case .failed = phase, needsEditing, !pending.isEmpty else { return false }
        return pending.allSatisfy { $0.editShot != nil }
    }

    /// 作る画面へ戻す中身（残りの写真と、全部で1つの欄）
    struct TakenBack {
        let audience: StoryAudience
        let shots: [StoryDraftStore.ShotInput]
        let caption: String
        let location: String
        let song: Photo.Song?
        let durationSec: Int
        let archive: Bool
        let allowReplies: Bool
        /// 元の下書きの印（作る画面がこの下書きの続きとして開く。出したら片づく）
        let draftStamp: String?
    }

    /// 言葉の判定で断られた残りを、作る画面へ戻す（2026-11-26 判断）。**並びからは外す**——戻した画面の
    /// 「ストーリーに投稿」でまた並びに入る。出せたぶんがあれば元の下書きは片づける（`discard` と同じ決まり）
    func takeBackForEditing() -> TakenBack? {
        guard canTakeBackForEditing, let first = pending.first else { return nil }
        let posted = total - pending.count
        let back = TakenBack(audience: .narrowest(pending.map(\.audience)), shots: pending.compactMap(\.editShot), caption: first.caption, location: first.location,
                             song: first.song, durationSec: first.durationSec, archive: first.archive,
                             allowReplies: first.allowReplies, draftStamp: posted > 0 ? nil : draftToClear)
        discard()
        return back
    }

    /// ログインしている人が変わった（ログアウト・別の人でログイン・退会）。
    /// **投稿した本人でなくなったら、送っている最中でも残りを捨てる**
    func userChanged(to userId: String?) {
        guard isBusy, userId != ownerId else { return }
        reset()
        notice(.ended)
    }

    private func run() async {
        guard let send = send ?? defaultSend else { return }
        let currentUserId = currentUserId ?? defaultCurrentUserId
        let myGeneration = generation
        phase = .sending(done: total - pending.count, total: total)
        // **背面に回っても、送り終えるまで少し待ってもらう。** 待ってもらわないと、
        // 送っている途中にホームへ戻っただけで通信が止まり、失敗になりやすかった
        let background = beginBackground()
        defer { endBackground(background) }
        while let job = pending.first {
            // **本人のままか、送る前に毎回照らす**（別の人のトークンで出さない）
            let current = currentUserId?()
            // **誰か分からない（ログインしていない・圏外で起動して確かめられない）
            // ときは捨てない。** 残したまま止める——捨てると、圏外で起動して
            // 「もう一度送る」を押しただけで、送信待ちが知らせも無く消えていた。
            // 本人に戻れば送り直せ、別の人が入れば `userChanged` が捨てる
            guard let current else {
                // 何本出たかは残す（輪の「もう一度送る」の文言に出る）。
                // **知らせ（トースト）は出さない**——本当のログアウトでは直後に
                // `userChanged(nil)` が残りを捨てるので、「送り直して」と言うと嘘になる
                let message = StoryQueue.partialFailure(
                    posted: total - pending.count, total: total,
                    reason: L("ログインしてから、もう一度送ってください",
                              "Sign in, then try sending again"))
                phase = .failed(message: message, remaining: pending.count)
                // 「送っています」は下ろす（送ってはいない）。失敗の知らせは出さない（上の理由）
                notice(.ended)
                return
            }
            guard current == ownerId else {
                reset()
                notice(.ended)
                return
            }
            do {
                let jobId = job.id
                try await send(job) { [weak self] media in
                    // 捨てた並び・別の1本には書かない
                    guard let self, myGeneration == self.generation,
                          let i = self.pending.firstIndex(where: { $0.id == jobId }) else { return }
                    self.pending[i].uploaded = media
                    self.persist(writingImages: false)
                }
                // 待っている間に捨てられた並びなら、ここで手を引く
                guard myGeneration == generation else { return }
                pending.removeFirst()
                phase = .sending(done: total - pending.count, total: total)
                removeImage(of: job)
                persist(writingImages: false)
                // 本人が「送信をやめる」を押していたら、残りは上げ始めない（送れなかった並びとして持つ）。
                // 知らせは出さない（輪の確かめで本人が選んだ）
                if stopRequested, !pending.isEmpty {
                    stopRequested = false
                    phase = .failed(message: StoryQueue.stoppedMessage(posted: total - pending.count, total: total),
                                    remaining: pending.count)
                    notice(.ended)
                    return
                }
                if !pending.isEmpty { notice(.progressed(done: total - pending.count, total: total)) }
            } catch {
                guard myGeneration == generation else { return }
                stopRequested = false
                let reason = (error as? LocalizedError)?.errorDescription
                    ?? L("投稿できませんでした", "Couldn't post")
                needsEditing = APIError.isContentRejected(error)
                let message = StoryQueue.partialFailure(posted: total - pending.count,
                                                        total: total, reason: reason)
                phase = .failed(message: message, remaining: pending.count)
                // **失敗は知らせる。** ホームの輪が見えない画面にいる人にも届くように。
                // 言葉の判定の断りは「もう一度」を付けない（同じ文では通らない。輪から作る画面へ戻して直す）
                notice(.failed(message: message, canRetry: !needsEditing))
                return
            }
        }
        if let onAllSent {
            onAllSent()
        } else if let draftToClear {
            // 起動し直して戻した並び（投稿画面の片づけが無い）
            clearDraft?(draftToClear)
        }
        let sent = total
        reset()
        finished += 1
        notice(.posted(total: sent))
    }

    /// 様子を知らせる（`StoryUploadNotice` が中身を決める）。試験の口があればそちらへ
    private func notice(_ event: StoryUploadNotice.Event) {
        if let onNotice {
            onNotice(event)
            return
        }
        guard let toasts else { return }
        if let toast = StoryUploadNotice.toast(for: event) {
            let retry: (() -> Void)? = toast.action == .retry ? { [weak self] in self?.retry() } : nil
            toasts.show(toast.text, detail: toast.detail, kind: toast.kind,
                        tag: event.isSending ? .storySending : nil, seconds: toast.seconds,
                        actionTitle: retry == nil ? nil : PostUploadOutcome.retryAction, action: retry)
        } else if case .progressed = event {
            toasts.updateDetail(StoryUploadNotice.progressDetail(for: event), tagged: .storySending)
        } else {
            toasts.dismiss(tagged: .storySending)
        }
    }

    private func reset() {
        generation += 1
        stopRequested = false
        pending = []
        total = 0
        send = nil
        onAllSent = nil
        ownerId = nil
        currentUserId = nil
        draftToClear = nil
        needsEditing = false
        phase = .idle
        clearStorage()
    }

    // MARK: - 背面

    /// 背面での猶予をもらう（`BackgroundWindow`）。送る回ごとに別の窓——捨てた回の片づけが、
    /// 次の回の猶予を返してしまわないように。猶予が切れたら札は返す（返さないとアプリごと
    /// 止められる）。画像の転送は背景の URLSession が続け、終わって起こされたら窓を取り直す
    /// （`BackgroundTransfer`）。それでも落ちた1本は失敗として戻り、並びは端末に残る
    private func beginBackground() -> BackgroundWindow? {
        guard keepsAliveInBackground else { return nil }
        return BackgroundWindow(name: "story-upload")
    }

    private func endBackground(_ window: BackgroundWindow?) {
        window?.end()
    }

    // MARK: - 端末に書く

    /// 並びの記録（画像は別のファイル）
    private struct Manifest: Codable {
        struct Entry: Codable {
            let id: UUID
            let caption: String
            let location: String
            let latitude: Double?
            let longitude: Double?
            let song: Photo.Song?
            let durationSec: Int
            let archive: Bool
            /// 前の版の並びには無い（nil＝返信を受ける。切ったときだけ `false` を書く）
            let allowReplies: Bool?
            let uploaded: StoryService.UploadedMedia?
            /// 写真の上にデータで置くもの（投票など）。**書かないと、途中で落ちて戻したときに
            /// 投票の無いストーリーとして出た**（274951f のレビュー）。前の版には無い
            let texts: [StoryPostText]?
            /// 曲の札を焼き込んだ印。**書かないと、途中で落ちて戻したときに曲名が2か所に出た**
            /// （686566d のレビュー・`texts` と同じ形）。前の版には無い（nil＝立てない）
            let songOnPhoto: Bool?
            /// 撮影地の札を焼き込んだ印（札 #499）。**書かないと、途中で落ちて戻したときに撮影地が2か所に出る**。前の版には無い
            let locationOnPhoto: Bool?
            /// 動画の本体の拡張子（`<id>.<拡張子>` で並びの置き場に写す・札 #500）。前の版には無い（nil＝写真）
            let videoExtension: String?
            let videoFileType: String?
            /// 紹介した写真の id（札 #541）。**書かないと、途中で落ちて戻したときに「写真を見る」の無い
            /// ストーリーとして出て、持ち主にも知らせが届かない**。前の版には無い（nil＝紹介ではない）
            let sharedPhotoId: String?
            /// 写真に焼き込んだ文字の文。**書かないと、途中で落ちて戻したときに題と読み上げが無くなる**。前の版には無い
            let photoText: String?
            /// 見せる相手（札 #1108）。**フォロワーのときも書く**——欄が無いのは前の版だけなので、フォロワーに戻してよい。
            /// 読めない値は親しい友達に戻る（`StoryAudience`）
            let audience: StoryAudience?
        }
        let ownerId: String
        let total: Int
        let jobs: [Entry]
        /// 前の版には無い（nil＝片づける下書きなし）
        let draftToClear: String?
    }

    private var manifestURL: URL? { directory?.appendingPathComponent("queue.json") }

    private func imageURL(_ id: UUID) -> URL? {
        directory?.appendingPathComponent("\(id.uuidString).jpg")
    }

    /// いまの並びを書く。画像は並びを受けたときに1回だけ書く（`writingImages`）
    private func persist(writingImages: Bool) {
        guard let directory, let manifestURL, let ownerId, !pending.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if writingImages {
                for job in pending {
                    guard let url = imageURL(job.id) else { continue }
                    try job.imageData.write(to: url, options: .atomic)
                }
                // 動画の本体は並びの置き場へ移す（一時フォルダは強制終了のあとに消えることがある）。
                // 写したら送るときもそちらを読む（`pending` の URL を差し替える）
                for index in pending.indices {
                    guard let video = pending[index].video,
                          let copy = videoURL(pending[index].id, ext: Self.videoExtension(video)),
                          copy != video.fileURL else { continue }
                    if !FileManager.default.fileExists(atPath: copy.path) {
                        try FileManager.default.moveItem(at: video.fileURL, to: copy)
                    }
                    pending[index].video = Video(fileURL: copy, fileType: video.fileType)
                }
            }
            let manifest = Manifest(ownerId: ownerId, total: total, jobs: pending.map { job in
                Manifest.Entry(id: job.id, caption: job.caption, location: job.location,
                               latitude: job.coords?.lat, longitude: job.coords?.lng,
                               song: job.song, durationSec: job.durationSec,
                               archive: job.archive, allowReplies: job.allowReplies ? nil : false,
                               uploaded: job.uploaded, texts: job.texts,
                               songOnPhoto: job.songOnPhoto ? true : nil,
                               locationOnPhoto: job.locationOnPhoto ? true : nil,
                               videoExtension: job.video.map { Self.videoExtension($0) },
                               videoFileType: job.video?.fileType,
                               sharedPhotoId: job.sharedPhotoId, photoText: job.photoText,
                               audience: job.audience)
            }, draftToClear: draftToClear)
            try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
        } catch {
            // 書けなくても送信は続ける（メモリの並びは生きている）。強制終了に
            // 備えられないだけ
        }
    }

    private func removeImage(of job: Job) {
        guard let url = imageURL(job.id) else { return }
        try? FileManager.default.removeItem(at: url)
        if let video = job.video, let copy = videoURL(job.id, ext: Self.videoExtension(video)),
           copy != video.fileURL {
            try? FileManager.default.removeItem(at: copy)
        }
    }

    /// 動画の本体の置き場（`<id>.<拡張子>`）
    private func videoURL(_ id: UUID, ext: String) -> URL? {
        directory?.appendingPathComponent("\(id.uuidString).\(ext)")
    }

    static func videoExtension(_ video: Video) -> String {
        let ext = video.fileURL.pathExtension.lowercased()
        return ext.isEmpty ? (StoryVideoRules.fileExtension(forFileType: video.fileType) ?? "mp4") : ext
    }

    private func clearStorage() {
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    /// 前の起動で送り終えていなかった並びを戻す。**画像が1本でも読めなければ、
    /// 読めたぶんだけを戻す**（読めないものは送りようがない）
    private func restore() {
        guard let manifestURL,
              let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
            clearStorage()
            return
        }
        let jobs: [Job] = manifest.jobs.compactMap { entry in
            guard let url = imageURL(entry.id), let image = try? Data(contentsOf: url) else { return nil }
            let coords: Photo.Coords? = {
                guard let lat = entry.latitude, let lng = entry.longitude else { return nil }
                return Photo.Coords(lat: lat, lng: lng)
            }()
            // 動画の1本は本体も読めなければ戻さない（表紙だけの動画は送りようがない）
            var video: Video?
            if let ext = entry.videoExtension {
                guard let copy = videoURL(entry.id, ext: ext), FileManager.default.fileExists(atPath: copy.path)
                else { return nil }
                video = Video(fileURL: copy, fileType: entry.videoFileType
                    ?? StoryVideoRules.fileType(forExtension: ext) ?? StoryVideoRules.exportFileType)
            }
            return Job(id: entry.id, audience: .restored(entry.audience), imageData: image, caption: entry.caption, location: entry.location,
                       coords: coords, song: entry.song, durationSec: entry.durationSec,
                       archive: entry.archive, allowReplies: entry.allowReplies != false,
                       texts: entry.texts, songOnPhoto: entry.songOnPhoto == true,
                       locationOnPhoto: entry.locationOnPhoto == true, video: video, uploaded: entry.uploaded,
                       sharedPhotoId: entry.sharedPhotoId, photoText: entry.photoText)
        }
        guard !jobs.isEmpty, !manifest.ownerId.isEmpty else {
            clearStorage()
            return
        }
        // 出せた数は「記録の全部 − 記録に残っていた本数」。**画像を読めずに落とした
        // ぶんを「出せた」に数えない**（全部の数から一緒に引く）
        let posted = max(0, manifest.total - manifest.jobs.count)
        pending = jobs
        total = posted + jobs.count
        ownerId = manifest.ownerId
        draftToClear = manifest.draftToClear
        let reason = L("アプリが閉じられたため、送信が途中で止まりました",
                       "Sending stopped because the app was closed")
        phase = .failed(message: StoryQueue.partialFailure(posted: posted,
                                                           total: total, reason: reason),
                        remaining: jobs.count)
    }
}
