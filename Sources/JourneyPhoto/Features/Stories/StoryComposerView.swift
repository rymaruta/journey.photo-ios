import SwiftUI
import PhotosUI
// UIImage を使う（SwiftUI / PhotosUI から見えることに頼らない）
import UIKit

/// ストーリーを投稿する。24時間で消える。
///
/// **かんたん版**（owner・2026-10-02 に候補を見て「めっちゃいい」）。3つの段:
///  1. 写真を選ぶ — 写真が0枚なら、開いてすぐ最近の写真の格子（埋め込みの写真選び）。下の白い「次へ（N枚）」
///  2. 仕上げる — 写真を見る人と同じ枠で大きく。写真の右端に丸3つ（文字・足す・整える・`StoryComposeRail`）。
///     足すは スタンプ・曲・撮影地・描く、整えるは フィルター・表示秒数（動画は切り取り）・写真の合わせ方を戻す
///  3. 誰に見せる — 上の真ん中の「フォロワーへ ⌄」（親しい友達を選ぶと「★ 親しい友達へ ⌄」）でシート（`StoryAudienceSheet`）、下の白い「載せる」で投稿。
///     下書き保存は上の右（2026-12-21 案6。前は写真の下に名前つきの札4つと2段のボタン、右上に「…」）
///
/// 段は**写真の有無で決める**（`shots.isEmpty` なら1）。段の状態は新しく持たない——
/// 下書き・送信・文字のデータ・写真の合わせ方の中身は前のまま、置き場所だけを変えた。
struct StoryComposerView: View {

    @EnvironmentObject private var environment: AppEnvironment
    /// この画面の下書き（**1件**・2026-10-29・#400「下書きを複数持つ」）。新しいストーリーは新しい ID
    /// （保存するまで記録は無い）、一覧から開いた下書きはその ID（`select(entry:)`）。
    /// 「下書きに保存」「この下書きを更新」はこの1件に書き、ほかの下書きには触らない
    @StateObject private var drafts = StoryDraftStore(slot: .entry(UUID().uuidString))
    /// 下書きの一覧（件数・入口）
    @ObservedObject private var draftLibrary = DraftLibrary.shared
    /// 写真選びの上の「下書き n ›」から開く一覧（#400）
    @State private var showDrafts = false
    /// いっぱいで保存できない書きかけから「下書きを整理する」で開いた一覧
    @State private var tidyingDrafts = false
    /// 下書きの件数（上限に数えるもの）と合計の大きさ
    @State private var draftCount = 0
    @State private var draftMegabytes = 0
    /// 上の段の「下書きに保存」を下書きから開いた回に押した（「この下書きを更新／別の下書きとして保存」）
    @State private var showSaveChoice = false
    /// 下書きの一覧から開いた下書き（`DraftLibrary.Entry.id`）。尋ねずに戻す
    private let openDraft: String?
    /// 開いたらカメラを先頭に出す（札 #500・アイコン長押しの「ストーリーを撮る」）。2026-11-15（札 #627）から
    /// ホームの輪の「＋」はこれを使わず、写真と動画の一覧（先頭のマスがカメラ）から開く。
    /// 写真選びの段を飛ばして撮れる。撮らずに閉じれば写真選びの段に戻る。下書きの続き・送れなかった残りの問いが
    /// あるときは出さない（先に答えてもらう）
    private let startsWithCamera: Bool
    /// **写真を紹介する札の1枚**（札 #541 の ①・写真の詳細の「共有 → ストーリーに載せる」）。在れば開いてすぐ
    /// その1枚を置く（写真選び・下書きの問いを飛ばす）。札は端末で描いた絵（`SharedPhotoStoryCard`）
    private let sharing: StoryShareSeed?

    /// 「24時間後も自分用に残す」を入れて始める（ハイライトの空の状態の「ストーリーを作る」から・2026-11-12）。
    /// その入口は「残したストーリー」を作りに行く所なので、既定や人ごとの覚えに関わらず**明示で入れる**
    private let keepsInArchive: Bool
    /// ②「1年前」の「ストーリーに出す」から開いたときの写真と文字（2026-11-12 札 #543）。
    /// 写真は端末の1枚、文字は「1年前の今日、竹富町」（最初から置いてある・動かせる・消せる）
    private let seed: StoryComposerSeed?
    /// 送り始めた（裏の係に渡して画面を閉じる直前）。②の輪を「出した」にする
    private let onStarted: (() -> Void)?

    init(openDraft: String? = nil, startsWithCamera: Bool = false, sharing: StoryShareSeed? = nil,
         keepsInArchive: Bool = false, seed: StoryComposerSeed? = nil, onStarted: (() -> Void)? = nil) {
        self.openDraft = openDraft
        self.startsWithCamera = startsWithCamera
        self.sharing = sharing
        self.keepsInArchive = keepsInArchive
        self.seed = seed
        self.onStarted = onStarted
    }
    /// 裏に回ったときに黙って残す書きかけ（本人の下書きとは別の枠・2026-10-16）
    @StateObject private var autoDrafts = StoryDraftStore(slot: .auto)
    @Environment(\.scenePhase) private var scenePhase
    /// 「書きかけの続きがあります」（アプリが途中で終了した回・開いた直後に1回）
    @State private var showRestoreAuto = false
    /// この画面が自動の枠に触ってよいか（開いたとき空だった・尋ねた・`StorySimpleRules.ownsAutoSlot`）
    @State private var autoSlotOwned = false
    /// 開いている本人の下書きの印（`savedAt`）。自動の書きかけに `basedOn` として書く
    @State private var openedDraftStamp: String?
    /// 送るのは裏の係（画面を閉じても続く・板 27）
    @ObservedObject private var uploads = StoryUploadCenter.shared
    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    @Environment(\.dismiss) private var dismiss
    /// 写真を許可していない人の「設定で写真へのアクセスを許可」（札 #627）
    @Environment(\.openURL) private var openURL
    /// 投稿の入口（下の「投稿」・2026-11-18 案 B1）の中で開いたか。中なら一覧を見ている間を知らせる
    @Environment(\.createFlow) private var createFlow

    /// ライブラリから選んだもの。**まとめて選べる**（モック4-5）
    /// ——1枚ずつしか選べないと、10枚出すのに10回開くことになる
    @State private var pickerItems: [PhotosPickerItem] = []
    /// 選んだ写真と動画を読む係（進みと「残りの読み込みをやめる」）
    @StateObject private var picks = StoryPickLoader()
    /// カメラで撮った物を整えている最中の回数
    @State private var preparingCaptures = 0
    /// 読み込んでいる最中の回数。**0 より大きい間は投稿・下書き保存を止める**——届いていない写真が黙って落ちる
    private var loadingPicks: Int { picks.running + preparingCaptures }
    /// 選んだ写真の並び（モック4-5 のメディアストリップ）。
    ///
    /// **1枚＝1本のストーリー。** サーバーは `POST /stories` に1枚ずつ渡す形で、
    /// 複数枚を1本に入れる口は無い。閲覧側は同じ人のストーリーを順に流すので、
    /// **並びの順に出せば、モックの「スライドショー」になる**。
    /// 文字は**写真ごと**に持つ（焼き込みは写真ごとに起きるため）。
    @State private var shots: [StoryShot] = []
    /// いま編集している写真の位置
    @State private var current = 0
    /// 前の版のひとこと。2026-12-22 から新しく書く入口は無い（「文字」1つにまとめた）が、下書きに在るものは
    /// そのまま出して直せる（2026-12-14 軽量化・札 #899）。**画面は箱を見張らずに持ち、欄の部品（`TextDraftReader`）だけが見る。**
    /// 前は画面の `@State` の文で、1字打つたびに（変換の途中の字も）約 3,500 行の画面全体を描き直していた。
    /// 読むのも書くのも `caption` を通す（下書き・自動の書きかけ・投稿は、いつも今の字を読む）
    @State private var captionDraft = TextDraft()
    /// ひとことのうち、画面全体の見え方が変わる所だけの写し（空か・開いた下書きのひとことと同じか）。
    /// 変わったときだけ画面を描き直す（欄の出し入れ・帯・文字があるかの判定・閉じる確認は、どれもこの2つでしか変わらない）
    @State private var captionMark = CaptionMark(caption: "", restored: nil)
    /// 撮影地と、その候補（`StorySpotSuggestion.Place`）。撮影地が変わるのは本人が決めたときだけ
    @State private var place = StorySpotSuggestion.Place()
    /// 24時間のあとも残すか（ハイライトの材料になる）。
    /// **2026-11-11 判断（owner「最初からオンでいい」）: 既定はオン、最後に選んだ値を人ごとに覚える**
    /// （`StoryArchivePreference`）。開いたときにその人の値を読み（`loadKeepInArchive`）、「誰に見せる？」で
    /// 切り替えたときだけ書く。下書きを開いた回は下書きの値（`restoreDraft`）
    @State private var keepInArchive = StoryArchivePreference.defaultValue
    /// 「自分用に残す」をどの人の覚えから読んだか。**同じ人では読み直さない**——カメラから戻る・
    /// 期限切れで一度 nil になって戻るたびに読むと、開いた下書きの値を覚えの値で上書きする
    @State private var keepInArchiveOwner: String?
    /// 見せる相手（札 #1108）。**毎回フォロワーから始める**（前に選んだ相手は覚えない）。下書きを開いた回は下書きの値
    @State private var audience = StoryAudience.followers
    /// 親しい友達の人数（シートの行と、0人のまま載せる前の知らせ）
    @StateObject private var closeFriends = StoryCloseFriendsModel()
    /// 返信を受けるか（Web の「返信を許可」。既定は入）
    @State private var allowReplies = true
    /// 「撮影地の位置を付ける」（2026-10-18 判断）。**投稿と同じ人ごとの覚え**（`UploadLocationPreference`）を
    /// 使う——Web はストーリーにも同じ設定を効かせている。オフなら写真の位置を送らず、撮影地の候補も写真の位置から
    /// 探さない（`StorySpotSuggestion.Place.coordsToSend`）。変えるのは「誰に見せる？」のシート。
    /// ログアウト・期限切れ（`auth.userId` が nil）では替えない（投稿の画面と同じ）
    @State private var attachesLocation = UploadLocationPreference.defaultValue
    @State private var showCamera = false
    /// カメラで「写真から選ぶ」を押した（閉じたあとに写真選びへ・2026-11-12）
    @State private var libraryAfterCamera = false
    /// 切り取りで「別の動画を選ぶ」を押した（閉じたあとに写真選びへ・2026-11-12）
    @State private var libraryAfterTrim = false
    /// 「別の動画を選ぶ」で外す、開けなかった1本（閉じたあとに外してから写真選びを開く）
    @State private var unopenableShotId: UUID?
    /// 開いたときの「書きかけの下書き」で「キャンセル（残す）」を選んだか
    /// 「続きから」で**残すと決めた下書きの印**（`savedAt`）。真偽では持たない——
    /// 裏の送信や人の替わりでその下書きが消えた後まで「守る下書きがある」ことにしていた
    @State private var keptDraftStamp: String?
    /// 開いたときに在った下書きで、**まだ問いに答えていない**ものの印。
    /// 「送れなかったストーリー」の問いが先に出ると下書きの問いは出ないので、
    /// 答えていない下書きをこの回の投稿のついでに消さない
    @State private var unansweredDraftStamp: String?
    /// 前に送れなかったストーリーが残っているときの問い（開いた直後に1回）
    @State private var showPendingFailure = false
    /// ストーリーのBGM（30秒の試聴だけ）と、表示秒数
    @State private var song: Photo.Song?
    /// 曲のジャケット（曲の札に描く・2026-10-28）。**読めないうちは nil**（札は ♪ の四角）。
    /// 作る画面と焼き込みが同じ絵を使う（`songArt`）。**どの URL の絵かと組で持つ**——曲を変えた直後は
    /// 前の曲の絵が残っているので、`songArt` が曲の `artwork` と合うときだけ渡す（2026-10-28 のレビュー）
    @State private var songArtwork: SongStickerPainter.LoadedArtwork?
    @State private var durationSec = StoryService.defaultDurationSec
    @State private var showSongPicker = false
    /// 曲の流し始めを選ぶ（30秒の試聴のどこから鳴らすか）
    @State private var showSongStart = false
    /// 付けた曲をその場で流す（Issue #403・`StoryComposerSong`）。この画面が鳴らした回（`MusicPreviewPlayer.session`）と中身
    @StateObject private var songOwner = StoryComposerSong.Owner()
    @StateObject private var saveScreen = PhotoSaveScreen(.story)
    @State private var message: String?
    /// 前に書きかけて閉じたもの。**開いた直後に一度だけ尋ねる**
    @State private var showRestore = false
    /// 開いたときの問いを済ませた（`onAppear` はカメラを閉じたときにも走る）
    @State private var askedOnOpen = false

    // 写真の上の文字と札（owner・2026-09-30「使いづらい」で「文字と札」の編集モードを外した。
    // 文字は写真の上で直接打ち、札はトレイから選び、置いたものは指で直接動かす）
    /// **写真の上で直接打っている札**（`StoryTextTypingView`）。nil なら打っていない
    @State private var typingId: UUID?
    /// 打っている札が載っている写真。**写真の読み込みで表示中の写真が移っても、打つ先を取り違えない**
    /// （移った先には札が無く、打った字が消え、元の写真に見えない空の札が残った・4ffb74f のレビュー）
    @State private var typingShotId: UUID?
    /// 写真の枠の大きさ（**キーボードで縮む前**）。打つ画面の文字を焼き込みと同じ大きさで見せる
    @State private var canvasSize: CGSize = .zero
    /// 前の版のひとことの欄（撮影地の札・候補を含む）の高さ（pt）。曲の札を欄に重ねずに置くため（0 は未計測）
    @State private var captionHeight: CGFloat = 0
    /// 打ち始めた瞬間の `canvasSize`（打っている間はキーボードで枠が縮むので、こちらで測る）
    @State private var typingCanvas: CGSize = .zero
    /// 写真の枠を**キーボードで縮めない**か。打ち始めで立て、ひとことの欄・投票の欄（どちらも
    /// キーボードを避けたい欄）にピントが入るまで下ろさない。`typingId` だけで切り替えると、
    /// 「完了」の瞬間はキーボードがまだ出ているので、枠が一度縮んで写真が切り直された（b40f96dd のレビュー）
    @State private var photoIgnoresKeyboard = false
    /// 打っている札が**付けた曲の札**だったか（打ち始めの時点）。空にして閉じたら曲も外す
    @State private var typingSongSticker = false
    /// 打っている札が付けた撮影地の札か（打ち終えたら撮影地の文字も合わせる・`PlaceSticker`・札 #499）
    @State private var typingPlaceSticker = false
    /// 打ち始める前の札（「キャンセル」で戻す先）。**nil は打つ画面を開くときに新しく足した札**
    /// （キャンセルで消す）。`StoryTextEditing.cancel`
    @State private var typingOriginal: TextOverlay?
    /// 打っている文字を、打ち終えたらほかの写真にも入れる（`StoryTextEditing.offersAllShots`）
    @State private var typingForAllShots = false
    /// 置いた直後の案内「指で動かす · 2本指で回す」（板 v2・端末に1回だけ）
    @State private var showPlaceHint = false
    /// 札を指で動かしている最中（周りの道具を隠し、下のゴミ箱を見せる）
    @State private var draggingOverlay = false
    /// 投票の札を選んでいる（下に投票の欄を出す）
    @State private var voteSelected = false
    /// 札とスタンプのトレイ（`StickerTray`）
    @State private var showStickerTray = false
    /// トレイで選んだもの。**トレイが閉じ切ってから置く**（閉じる動きの最中に打つ画面を開くと、
    /// キーボードが出ないことがある・bf7bb00 のレビュー）
    @State private var pendingPick: StickerTray.Pick?

    /// 投票の欄を開いている（足元と右の丸を隠す——残すとキーボードで写真の枠が縮み、小さい画面で
    /// 欄が上のバーに潜った・bf7bb00 のレビュー）
    private var votePanelOpen: Bool { voteSelected && typingId == nil && vote.wrappedValue != nil }
    /// 足元と並びを隠して下に欄を出している（2026-11-09・フィルター。描画の段で足す）。投票の欄と同じ扱い
    private var sidePanelOpen: Bool { filterPanelOpen || drawMode }
    /// ひとことを打っている（上に「完了」を出す。複数行なので Return では閉じない）
    @FocusState private var captionFocused: Bool
    /// 入口の案内「写真を押すと、文字を書けます」（端末に1回だけ・数秒で消える・2026-10-29 判断 #404）
    @State private var showTextHint = false
    /// 撮影地を打つ（写真の下の道具の「場所」）
    @State private var showPlaceEditor = false
    /// 写真を選ぶ画面（並びの帯の「＋」から開く・足すとき）
    @State private var showLibrary = false
    /// 埋め込みの写真選び（写真が0枚のとき）で選んでいるもの。**「次へ」まで読み込まない**
    /// （`pickerItems` は変わった瞬間に読み込むので別に持つ）
    @State private var librarySelection: [PhotosPickerItem] = []
    /// 最近の写真と動画の一覧（札 #627・写真が0枚のとき、許可があれば埋め込みの写真選びの代わりに出す）
    @StateObject private var libraryFeed = LibraryFeed()
    /// 一覧の「選択」を入れている（印を付けて「次へ（N枚）」で進む）
    @State private var librarySelecting = false
    /// 一覧で印を付けたマス（選んだ順）
    @State private var libraryMarked: [String] = []
    /// 一覧で読み込んでいるマス（丸を出す）
    @State private var loadingAssetId: String?
    /// 「誰に見せる？」のシート
    @State private var showAudience = false
    /// 撮影スポットの索引（静的な JSON・一度だけ読む）。**取れなかった回は空**＝候補を出さないだけ
    @State private var spotIndex: [OfficialSpot] = []
    /// 送る前の支度を待っている（撮影スポットの索引・動画の書き出し・写真の焼き込み。`post`・押し直しを受けない）
    @State private var isWaitingForSpots = false
    /// 動画を書き出している間(札 #500)。**この間は編集を止める**(札・文字・追加・削除・並べ替えを触らせない)
    @State private var isExportingVideo = false
    /// 写真に文字と札を焼き込んでいる間（`post`・2026-12-25）。載るのは押した時点の中身なので、**この間は編集を受けない**
    @State private var isBurning = false
    /// 裏にいる間（裏では GPU を使えず、フィルターの色が付かない）と、焼き込みの途中で裏に回ったか
    @State private var isAway = false
    @State private var leftWhileBurning = false
    /// 切り取りの画面を開いている動画の印（`StoryShot.id`・2026-11-09）。nil なら閉じている
    @State private var trimmingShotId: UUID?
    /// フィルターの欄を開いている（2026-11-09）。開いている間は足元と並びを隠す（投票の欄と同じ）
    @State private var filterPanelOpen = false
    /// 帯の見本（id → 絵）と、それを作った写真の印
    @State private var filterSwatches: [String: Image] = [:]
    @State private var filterSwatchesShotId: UUID?
    /// 写真ごとの、作る画面の絵を描いている仕事（選び直したら前のを取り消す）
    @State private var filterRenders: [UUID: Task<Void, Never>] = [:]
    /// 描画の道具を開いている（2026-11-09）。開いている間は足元・並び・ひとことを隠し、**写真の上の指は全部描く面が受ける**
    /// （文字・札・写真の操作は効かない＝誤って掴まない）
    @State private var drawMode = false
    /// いまの筆（筆・色・筆ごとの太さ）。画面の間だけ持つ
    @State private var pen = StoryPen()
    /// いま描いている1本の置き場。**持つだけで購読しない**（`StoryLiveStroke` の注記）
    @State private var liveStroke = StoryLiveStroke()
    /// 取り消し・やり直しの触覚
    @State private var drawHistoryTick = 0
    /// 取り込んだ動画の一時ファイルの持ち主。この画面が本当に無くなったとき(閉じた・やめた)に消す
    @StateObject private var videoTemp = StoryVideoTempHolder()
    /// その待ちの仕事。🔴 **閉じた・下書きに保存した・画面が消えたら取り消す**（`stopWaitingToPost`）。
    /// 取り消さないと、「保存せずに閉じる」を選んだあとに待ちが明けて、閉じたはずのストーリーが出た
    @State private var spotWait: Task<Void, Never>?
    /// ✕ で閉じる前の「下書きに保存／捨てる／キャンセル」
    @State private var showLeaveConfirm = false
    /// 「続きから」で戻した直後の中身。**ここから何も変えていなければ**、
    /// 閉じても失うものは無い（同じものが下書きに残っている）
    @State private var restoredContent: StoryComposerContent?

    /// いま編集している写真。**無ければ nil**（まだ1枚も選んでいない）
    private var prepared: ImagePreparer.Prepared? {
        shots.indices.contains(current) ? shots[current].prepared : nil
    }

    private var preview: Image? {
        shots.indices.contains(current) ? shots[current].shownPreview : nil
    }

    /// いま編集している写真の大きさ（文字を焼き込みと同じ基準で置くため）
    private var previewSize: CGSize? {
        shots.indices.contains(current) ? shots[current].imageSize : nil
    }

    /// いま編集している写真の文字。**`shots` の中を直に書き換える**
    /// ——別に持つと、写真を切り替えた瞬間にどちらが本物か分からなくなる
    private var overlays: Binding<[TextOverlay]> {
        Binding(
            get: { shots.indices.contains(current) ? shots[current].overlays : [] },
            set: { if shots.indices.contains(current) { shots[current].overlays = $0 } }
        )
    }

    /// いま編集している写真の投票。文字と同じく `shots` の中を直に書き換える
    private var vote: Binding<StoryVoteDraft?> {
        Binding(
            get: { shots.indices.contains(current) ? shots[current].vote : nil },
            set: { if shots.indices.contains(current) { shots[current].vote = $0 } }
        )
    }

    /// いま編集している写真の合わせ方（拡大・位置・回し）。文字と同じく `shots` の中を直に書き換える
    private var framing: Binding<PhotoFraming> {
        Binding(
            get: { shots.indices.contains(current) ? shots[current].framing : .identity },
            // 動画には合わせ方(拡大・回し)を効かせない(書き出しに載らないので、効かない操作を出さない)
            set: { if shots.indices.contains(current), shots[current].video == nil { shots[current].framing = $0 } }
        )
    }

    /// 写真の上のひとこと。中身は箱（`captionDraft`）にある。書くと、見え方の変わり目（`captionMark`）も合わせて直す
    private var caption: String {
        get { captionDraft.text }
        nonmutating set {
            // 同じ字は書かない（前の `@State` と同じく、同じ値では描き直さない）
            if captionDraft.text != newValue { captionDraft.text = newValue }
            noteCaption()
        }
    }

    /// `captionMark` を今のひとことと開いた下書き（`restoredContent`）に合わせる。変わったときだけ書く
    private func noteCaption() {
        let mark = CaptionMark(caption: captionDraft.text, restored: restoredContent?.caption)
        if mark != captionMark { captionMark = mark }
    }

    /// ひとことのうち画面全体の見え方を決める所（2026-12-14 軽量化・札 #899）。
    /// 画面がひとことを読むのは「空か」（欄を出すか・案内の帯・`currentHasText`）と、
    /// 閉じる確認（`leave`）の「開いた下書きと同じか」だけ。この2つが変わったときだけ画面全体を描き直す
    struct CaptionMark: Equatable {
        let isEmpty: Bool
        let matchesRestored: Bool

        init(caption: String, restored: String?) {
            isEmpty = caption.isEmpty
            matchesRestored = caption == restored
        }
    }

    /// 下書きに残る中身（写真の並び・写真ごとの文字と合わせ方・ひとこと・撮影地・曲・秒数・残すか）
    private var content: StoryComposerContent {
        StoryComposerContent(shotIds: shots.map(\.id), overlays: shots.map(\.overlays),
                        framings: shots.map(\.framing), votes: shots.map(\.vote),
                        caption: caption, location: place.location, song: song,
                        durationSec: durationSec, archive: keepInArchive,
                        allowReplies: allowReplies, filters: shots.map(\.filter),
                        audience: audience, drawings: shots.map(\.drawing))
    }

    /// ✕ と下へ払うのを通すか（`UnsavedLeave`）
    private var leave: UnsavedLeave {
        // ひとことの変わり目を読む（読まないと、ひとことだけを直したときに閉じる確認が古いまま残る・札 #899）
        _ = captionMark
        return Self.leave(content, restored: restoredContent)
    }

    /// 開いたときに何を出すか（2026-10-16 判断・行き止まりの直し）
    enum Stage: Equatable {
        /// 起動直後のログインの確認中（ログイン済みの人にログイン画面を見せない）
        case resolving
        /// ログインしていない。**開いた時点でログインを求める**（写真の投稿 `UploadView` と同じ作法）
        case signIn
        /// 作る
        case compose
    }

    /// 🔴 以前は未ログインでも作る画面が開き、写真を選んで文字を置いて「ストーリーに投稿」を押すと、
    /// 送る所（`post`）の `guard … auth.userId` で**黙って抜けた**（何も起きない）。
    /// 決め方は、いいね・保存の「ログインする」と同じ（`HomeLikeGate.decide`）
    nonisolated static func stage(userId: String?, isResolving: Bool) -> Stage {
        switch HomeLikeGate.decide(userId: userId, isResolving: isResolving) {
        case .send: return .compose
        case .ignore: return .resolving
        case .askToSignIn: return .signIn
        }
    }

    /// ログイン画面の上に出す一言（写真の投稿の「写真を投稿するにはログインしてください」と同じ形）
    nonisolated static var signInReason: String {
        L("ストーリーを投稿するにはログインしてください", "Sign in to post a story")
    }

    /// 作る画面の主ボタンの文。2026-12-21 判断: 入口（送る札、ふり返り、1年前の今日、ホームの輪）は
    /// 「ストーリーに載せる」（`SendSheetLayout.storyLabel`）にそろえ、ここは同じ動きの「載せる」にした。
    /// 前は「シェアする」で、同じ動きの名前が画面ごとに4通りあった
    nonisolated static var postLabel: String { L("載せる", "Share") }

    var body: some View {
        switch Self.stage(userId: auth.userId, isResolving: auth.isResolving) {
        case .resolving:
            ZStack {
                Color.black.ignoresSafeArea()
                ProgressView()
            }
            // 2026-10-30 判断 #406: 画面いっぱいで出すので下へ払って閉じられない。ログインの確かめが
            // 長引いても出られるよう、ここにも閉じる口を置く（失うものは無い）
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton(action: { dismiss() })
                }
            }
        case .signIn:
            // 既存のログイン画面（`SignInView`）。ログインできたら、そのまま作る画面に変わる。
            // 作る画面は見出しのバーを隠すので、ここでは閉じる口を見出しに置く（`SignInSheet` と同じ形）
            SignInView(reason: Self.signInReason, signUpReason: SignInPrompt.storySignUp)
                .webScreen()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton(action: { dismiss() })
                    }
                }
        case .compose:
            composer
                .viewTypeBoundary()
                // 動画の切り取り（2026-11-09）。長い修飾子の鎖（`composer`）に足さず、外に付ける
                .sheet(isPresented: trimSheetShown, onDismiss: {
                    guard libraryAfterTrim else { return }
                    libraryAfterTrim = false
                    // 開けなかった1本は外してから写真選びへ（並びに送れない1本を残さない・選び直した分の枠も空く）
                    if let id = unopenableShotId, let index = shots.firstIndex(where: { $0.id == id }) {
                        remove(at: index)
                    }
                    unopenableShotId = nil
                    showLibrary = true
                }) { trimSheet }
                .allowsHitTesting(!isBurning)
        }
    }

    /// 作る画面の中身（いちばん内側の段。段の頭は型の境目で切る・`ScreenTypeStackTests`）
    private var composerStage: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            // 写真が0枚なら写真を選ぶ段。全部外したときもここへ戻る
            // 写真の上・黒い面の上の飾りは文字の大きさに付いてくるが、xxLarge で止める
            // （`StoryViewerView.chromeTypeLimit`。広さが決まっている）。シートは止めない。
            // 2026-11-14: 写真の上の帯と、写真の枠を測って打つため高さを変えられない足元の帯だけ上限を残す（押せる字には
            // 長押しで大きく見せる仕組みを付ける・`StoryViewerView.chromeTypeLimit` の注記）
            if shots.isEmpty {
                pickStage
                    .viewTypeBoundary()
                    .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
            } else {
                VStack(spacing: 0) {
                    // 上の段を黒い帯に分ける形（`StoryComposeRail.topBarPlacement`）なら、写真の上に置く
                    if typingId == nil && StoryComposeRail.topBarPlacement == .aboveFrame {
                        topBarRow.viewTypeBoundary()
                    }
                    photoArea
                        .viewTypeBoundary()
                        .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
                        // 撮った物を写真アプリに残せなかった知らせ（1回だけ・`PhotoSaveCenter`）。写真に重ねず「載せる」の上
                        .photoSaveNoticeBelow(.story, shown: typingId == nil)
                        .ignoresSafeArea(edges: StoryComposeRail.topBarPlacement == .overPhoto ? .top : [])
                    if !votePanelOpen && !sidePanelOpen {
                        footer
                            .viewTypeBoundary()
                            .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
                            // 打っている間は**隠すだけ**（枠の大きさは変えない——変えると写真の枠が伸びて、
                            // 打ち始めに測った枠とずれる）。暗幕越しに「ストーリーに投稿」が
                            // 書体の列の下に透けて重なっていた（2026-09-30 の owner の画面）
                            .opacity(typingId == nil ? 1 : 0)
                            .allowsHitTesting(typingId == nil)
                    }
                }
                // **打っている間はキーボードで写真の枠を縮めない。** 縮めると写真が縮んだ枠に合わせて
                // 切り直され、下に（隠した足元の分の）黒い帯が残った（2026-09-30 の owner の画面
                // 「画面の上の方おかしい」）。キーボードを避けるのは上に重ねた打つ画面だけ。
                // ひとことを打つ間は今まで通り避ける（欄がキーボードの下に隠れないように）
                .ignoresSafeArea(.keyboard, edges: photoIgnoresKeyboard ? .bottom : [])
                // 打っている間は後ろを読ませない（VoiceOver で投稿・他の札へ移れた）
                .accessibilityHidden(typingId != nil)
                if typingId == nil && StoryComposeRail.topBarPlacement == .overPhoto {
                    topBarRow.viewTypeBoundary()
                }
                // 写真の右端の丸3つ（案6）。欄を開いている間・札を運んでいる間は隠す
                if railShown {
                    rail
                        .viewTypeBoundary()
                        .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
                        // 上の段（高さ 44＋上 2）の下。上の段をどちらに置いても同じ高さ
                        .padding(.top, StoryComposeRail.railTop)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .opacity(draggingOverlay ? 0 : 1)
                        .allowsHitTesting(!draggingOverlay)
                        .accessibilityHidden(draggingOverlay)
                }
                // 写真の上で直接打つ（開いたらすぐキーボード）
                if let typingId {
                    StoryTextTypingView(overlay: typingBinding(id: typingId),
                                        photoShortSide: photoShortSide,
                                        canvas: typingCanvas,
                                        photo: TextOverlay.filledRect(
                                            image: shots.first { $0.id == typingShotId }?.imageSize ?? typingCanvas,
                                            in: typingCanvas),
                                        allShots: offersAllShots ? $typingForAllShots : nil,
                                        onDelete: { deleteTyping() },
                                        onCancel: { cancelTyping() }) { finishTyping() }
                }
                // UI テストのときだけ: 読み込みの段の時刻（`StoryPickLoader`）を読めるように、この画面の中にも置く
                if PerfRecorder.shared.isEnabled { PerfProbeOverlay() }
                // UI テストのときだけ: 札の動きの記録を見えない要素 `story.probe` に出す（`-JPPreviewStoryProbe YES`・札 #499）
                if StoryComposeProbe.isEnabled {
                    StoryComposeProbeView(snapshot: storyProbeSnapshot)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var composerBase: some View {
        composerStage
        .viewTypeBoundary()
        // 見出しのバーは使わない（板 24 は写真の上に ✕ と「下書きに保存」を重ねる）
        .toolbar(.hidden, for: .navigationBar)
        // 写真が入ったら、埋め込みの写真選びの選択は空にする（全部外して戻ったとき、前の選択のまま
        // 「次へ」を押すと同じ写真がもう一度入る）
        .onChange(of: shots.isEmpty) { _, empty in if !empty { librarySelection = [] } }
        // 誰に見せる（前は足元にあった「フォロワーが見られます」と2つのスイッチ）
        .sheet(isPresented: $showAudience) {
            StoryAudienceSheet(audience: $audience, closeFriends: closeFriends,
                               allowReplies: $allowReplies,
                               // 切り替えたら人ごとに覚える（2026-11-11 判断・`StoryArchivePreference`）
                               keepInArchive: Binding(
                                   get: { keepInArchive },
                                   set: { value in
                                       keepInArchive = value
                                       StoryArchivePreference().set(value, userId: auth.userId)
                                   }),
                               attachesLocation: Binding(
                                   get: { attachesLocation },
                                   set: { value in
                                       attachesLocation = value
                                       UploadLocationPreference().set(value, userId: auth.userId)
                                   }),
                               keepToggle: StorySharedPhoto.keepToggle(sharedFlags: shots.map { $0.sharedPhotoId != nil }),
                               loadCloseFriends: { await loadCloseFriends(clearing: $0) },
                               onDone: { showAudience = false })
            .presentationBackground(WebTheme.background)
        }
        .sheet(isPresented: $showStickerTray, onDismiss: {
            if let pick = pendingPick {
                pendingPick = nil
                place(pick)
            }
        }) {
            // この写真の光は、いま見ている写真の撮った時刻と場所から（下書きから戻した写真には無い・`LightSticker`）
            StickerTray(count: overlays.wrappedValue.count, hasVote: vote.wrappedValue != nil,
                        lights: LightSticker.labels(for: prepared?.placeHint)) { pick in
                pendingPick = pick
                showStickerTray = false
            }
            .jpSheetDetents([.medium, .large])
        }
    }

    /// ひとことと投票の欄の動きの段
    private var composerCaptionEvents: some View {
        composerBase
        .viewTypeBoundary()
        // 写真を切り替えたら投票の欄を閉じる（別の写真の投票の欄が出たままになった）
        .onChange(of: current) { _, _ in voteSelected = false }
        // キーボードを避けたい欄に移ったら、写真の枠もキーボードを避ける側へ戻す
        .onChange(of: captionFocused) { _, focused in
            if focused { photoIgnoresKeyboard = false; clearSongStickersOfCaption() }
        }
        // 打っている間に欄が伸びたときも、置いたままの曲の札を欄の外へ（`clearSongStickersOfCaption` は
        // 打っていなければ何もしない）
        .onChange(of: captionHeight) { _, _ in clearSongStickersOfCaption() }
        // 写真が入ったら、入口の案内を一度だけ（`StoryTextEditing.shouldShowTextHint`）
        .onChange(of: preview != nil) { _, loaded in if loaded { offerTextHint() } }
        .onAppear { if preview != nil { offerTextHint() } }
        .onChange(of: votePanelOpen) { _, open in if open { photoIgnoresKeyboard = false } }
    }

    /// 曲の段
    private var composerSongSheets: some View {
        composerCaptionEvents
        .viewTypeBoundary()
        .sheet(isPresented: $showSongPicker) {
            NavigationStack {
                SongPickerView { picked in applySong(picked) }
            }
        }
        .sheet(isPresented: $showSongStart) {
            if let song {
                NavigationStack {
                    // **曲の札は変えない**（題と歌い手は同じ）。流し始めだけを入れ替える
                    SongStartSheet(song: song, durationSec: durationSec) { picked in self.song = picked }
                }
                // 2026-11-12（設計の案 03）: 曲の絵・帯・下の「この位置にする」まで一度に見えるよう、画面いっぱいで出す
                .presentationDetents([.large])
            }
        }
        // **表示秒数を延ばしたら、流し始めを収まる所まで引き戻す**（Web と同じ）。
        // そのままだと、見る人には試聴の終わりの数秒がくり返し鳴る
        .onChange(of: durationSec) { _, window in
            if let song, song.fitting(window: window) != song {
                self.song = song.fitting(window: window)
            }
        }
        // 付けた曲をその場で流す（Issue #403・2026-10-29 判断は `StoryComposerSong`）。付けた・替えた・流し始めや
        // 表示秒数を直した → 流し直す。外した → 止める。シートで覆われた間は一時停止
        .onChange(of: songCue) { _, _ in syncSong() }
        .onChange(of: songHeldOnScreen) { _, _ in syncSong() }
        // 曲のジャケット（曲の札に描く）。曲の `artwork` を読むだけ（新しい通信先は無い・`SongArtwork`）
        .task(id: song?.artwork) {
            guard let url = song?.artwork else { songArtwork = nil; return }
            if let hit = SongArtwork.cached(song) ?? PreviewStorySample.artwork(for: song) {
                songArtwork = .init(url: url, image: hit)
                return
            }
            songArtwork = nil
            guard let loaded = await SongArtwork.load(song), !Task.isCancelled else { return }
            songArtwork = .init(url: url, image: loaded)
        }
    }

    private var composerMiddle: some View {
        composerSongSheets
        .viewTypeBoundary()
        // 撮影地の候補のための索引。**写真を選んでから**読む（選ぶ段では使わない）
        .task(id: shots.isEmpty) {
            guard !shots.isEmpty, spotIndex.isEmpty else { return }
            let fetched = try? await environment.spots.fetchIndex()
            guard !Task.isCancelled, let fetched else { return }
            spotIndex = fetched
        }
        // 候補は**写真の位置か索引が変わったときだけ**解く（描き直しのたびに全件を当てない）
        // 「撮影地の位置を付ける」がオフなら、写真の位置から候補を探さない（2026-10-18・候補が消える）
        .task(id: SuggestionKey(coords: suggestionCoords, spots: spotIndex.count)) {
            place.resolve(coords: suggestionCoords, spots: spotIndex)
        }
        // 親しい友達を選んだ・その下書きを開いた・人が替わったら、人数を読む（0人のまま載せる前に知らせるため）
        .task(id: CloseFriendsKey(audience: audience, userId: auth.userId)) {
            guard audience == .closeFriends, auth.userId != nil else { return }
            await loadCloseFriends(clearing: false)
        }
        // 選び終えた・フォロワーに戻したら、「まだ選んでいません」の知らせを残さない
        .onChange(of: closeFriends.count.needsPicking(for: audience)) { _, needs in
            if !needs, message == StoryCloseFriendsCount.needsPickingMessage { message = nil }
        }
        // 人が替わったら、その人の「撮影地の位置を付ける」を読む（nil では替えない・2026-10-18）
        .onChange(of: auth.userId) { _, id in
            loadAttachesLocation(for: id)
            loadKeepInArchive(for: id)
        }
        // 撮影地は候補つきの欄のシートで決める（2026-11-14 判断・`StoryPlaceSheet`）。前は字を打つだけの窓
        // （`alert`）で、地名を最後まで打って「決める」を押していた。今は数文字 → 候補を押す（押したら決めて閉じる）。
        // 座標は地名とセットのときだけ送る（`Place.coordsToSend`）。欄の説明は「撮影地の位置を付ける」の今の値で言い分ける
        .sheet(isPresented: $showPlaceEditor) {
            StoryPlaceSheet(initial: place.location,
                            near: StoryQueue.baseCoords(suggestionCoords),
                            note: StoryLocationText.placeEditorNote(attaches: attachesLocation)) { picked in
                setPlace(picked)
            }
            .presentationDetents([.large])
        }
    }

    // 2026-10-29: 本体の修飾子の鎖が長く、Xcode の型検査が時間切れになった（PR #405）。4つ（Base・Middle・Head・本体）に分けて型を確かめる
    private var composerHead: some View {
        composerMiddle
        .viewTypeBoundary()
        // 画面が消えたら（外から閉じられた）、送る前の索引の待ちも取り消す
        .onDisappear {
            stopWaitingToPost()
            // 閉じた・シェアした（どちらも dismiss）ら止める。**自分の鳴らした回だけ**。
            // カメラを開いたときもここへ来るが、そのときは止めない（覆いの一時停止に任せる・戻ったら続きから）。
            // カメラを開いたまま外から閉じられたときは `songOwner` が消えるときに止める
            if !showCamera { songOwner.stop() }
        }
        // **開いた直後に一度だけ尋ねる。** 黙って書きかけを復元すると、
        // 新しく作りにきた人が前の写真に驚く
        .onAppear {
            // 前の版の「1件だけ」の下書きを新しい形に移し、期限の過ぎた下書きを消してから読む（#400）
            if let userId = auth.userId { draftLibrary.prepare(for: userId) }
            drafts.use(userId: auth.userId)
            // 掃除は上の1回で足りる（自動の枠も同じ置き場を同じ決まりで掃除する）
            autoDrafts.use(userId: auth.userId, sweeping: false)
            refreshDraftCount()
            loadAttachesLocation(for: auth.userId)
            // 下書きを戻すより先に読む（下書きを開いた回は、このあと下書きの値で上書きする）
            loadKeepInArchive(for: auth.userId)
            // 2026-10-29 判断: ほかで鳴っている曲は止める（`StoryComposerSong.Owner.stopOthers`）
            songOwner.stopOthers()
            // 下書きから開いた・カメラから戻ったときも、曲が付いていれば流す
            syncSong()
            // **尋ねるのは開いた回だけ。** カメラ（fullScreenCover）を閉じると onAppear が
            // もう一度走り、開いたときの問いがまた出ていた
            guard !askedOnOpen else { return }
            askedOnOpen = true
            // 開いた回だけ入れる（カメラから戻った onAppear では入れ直さない＝本人が切ったら切ったまま）。
            // ⚠️ 人ごとの覚えを読む所（`loadKeepInArchive`）があれば、この行はその後ろに置く（覚えで上書きさせない）
            // 1.1.84 のまとめ: 写真を紹介する札の早い return より前に置く（どちらの入口でも効くように）
            if keepsInArchive { keepInArchive = true }
            // 写真を紹介する札（札 #541）。**下書き・書きかけの問いは出さない**——紹介しに来た人に前の写真を
            // 尋ねると、置いたはずの札が見えないまま問いに答えることになる（書きかけは次に開いたときに尋ねる）
            if let sharing, shots.isEmpty {
                autoSlotOwned = StorySimpleRules.ownsAutoSlot(hasAutoDraft: autoDrafts.draft != nil, asked: false)
                Task { await accept(sharing.cardData, sharedPhotoId: sharing.photoId) }
                return
            }
            // 画面写真の試験だけ: 見本の写真と曲を入れて開く（`PreviewStorySample`・Debug のみ）
            if shots.isEmpty, let sample = PreviewStorySample.photoData() {
                Task {
                    await accept(sample)
                    applySong(PreviewStorySample.song)
                }
                return
            }
            let hasAuto = autoDrafts.draft != nil
            // ②「1年前」から（2026-11-12 札 #543）: その写真と文字を入れて開く。**書きかけ・下書きは尋ねない**
            // （出しに来た1枚がある）。尋ねていない自動の書きかけには触らない（`ownsAutoSlot` と同じ）
            if let seed, shots.isEmpty, openDraft == nil {
                autoSlotOwned = !hasAuto
                Task {
                    switch seed.photos {
                    case .data(let data):
                        await accept(data)
                    case .library(let ids):
                        // 今日撮った写真の束（板 43f）。一覧で選んだマスと同じ道（上限時間・「n枚を読み込めませんでした」）。
                        // 札は1枚目に置くので、読み終えたら1枚目を見せる
                        await loadLibraryItems(ids.map { StoryLibraryRules.Item(id: $0, isVideo: false, duration: 0, date: nil) },
                                               readPhoto: { id, _ in await DevelopPhotos.imageData(for: id) })
                        if !shots.isEmpty { current = 0 }
                    }
                    if !seed.text.isEmpty, shots.indices.contains(current),
                       shots[current].overlays.count < TextOverlay.maxCount {
                        shots[current].overlays.append(StoryComposerSeed.overlay(seed.text))
                    }
                    if let place = seed.place, !shots.isEmpty, self.place.location.isEmpty { setPlace(place) }
                }
                return
            }
            // 下書きの一覧から開いた（尋ねずに戻す・#400）。自動の書きかけを開いた回はその枠を使ってよい
            if let openDraft {
                if openDraft == DraftLibrary.autoStoryId {
                    autoSlotOwned = true
                    restoreDraft(from: autoDrafts)
                } else {
                    autoSlotOwned = !hasAuto
                    openEntry(openDraft)
                }
                return
            }
            // **送れなかった残りが先。** 片付くまで新しい投稿は受けないので、
            // ここでも出口を出す（ホームの輪が見えない人のため）
            if case .failed = uploads.phase, prepared == nil, !hasAuto, uploads.canTakeBackForEditing {
                // 言葉の判定で断られた残り（2026-11-26）: 尋ねずに、書いた文ごとこの画面へ戻して直してもらう
                autoSlotOwned = true
                takeBackRejected()
                return
            } else if case .failed = uploads.phase {
                showPendingFailure = true
                // 下書きの問いは出ない＝答えていない。消さずに次へ持ち越す
                if prepared == nil { unansweredDraftStamp = drafts.draft?.savedAt }
            } else if Self.asksRestore(draftStamp: autoDrafts.draft?.savedAt, hasShot: prepared != nil,
                                       sendingDraftStamp: nil) {
                // アプリが途中で終了した書きかけを先に尋ねる（本人の下書きは次に開いたとき）
                showRestoreAuto = true
                // 🔴 本人の下書きの問いは出ない＝答えていない。この回の投稿・保存で消さない・置き換えない
                // （送れなかった問いの分岐と同じ・2026-10-16 の読み直し）
                if prepared == nil { unansweredDraftStamp = drafts.draft?.savedAt }
            } else if Self.asksRestore(draftStamp: drafts.draft?.savedAt, hasShot: prepared != nil,
                                       sendingDraftStamp: uploads.pendingDraftStamp) {
                showRestore = true
            }
            // 🔴 尋ねていない自動の書きかけには触らない（黙って上書き・削除しない）
            autoSlotOwned = StorySimpleRules.ownsAutoSlot(hasAutoDraft: hasAuto, asked: showRestoreAuto)
            openCameraFirstIfAsked()
        }
        // 🔴 **裏に回ったら書きかけを黙って残す**（2026-10-16）。以前は「下書きに保存」を押した人の分しか残らず、
        // 裏に回ったまま OS にアプリを終了されると、並べた写真と置いた文字が全部消えた
        .onChange(of: scenePhase) { _, phase in
            // 前面にいない間は曲を止めておく（戻ったら続きから）
            syncSong(foreground: phase == .active)
            isAway = phase == .background
            if isAway { leftWhileBurning = true }
            // 裏の猶予は**裏に回ったこの瞬間に**取る（Task が走るのを待つと、その前に止められうる）
            if phase == .background {
                let window = BackgroundWindow(name: "story-autosave")
                Task {
                    await autoSaveDraft()
                    window.end()
                }
            }
        }
    }

    /// 書き出しの幕と、開いたときの問いの段
    private var composerQuestions: some View {
        composerHead
        .viewTypeBoundary()
        // 動画を書き出している間は編集を止める(触れるのは「やめる」だけ・札 #500)
        .overlay { if isExportingVideo { exportOverlay.viewTypeBoundary() } }
        .alert(L("書きかけの続きがあります", "Pick up where you left off?"), isPresented: $showRestoreAuto) {
            Button(L("続きから", "Continue")) { restoreDraft(from: autoDrafts) }
            Button(L("削除", "Delete"), role: .destructive) { clearAutoDraft() }
        } message: {
            Text(L("前回、ストーリーを作っている途中でアプリが終了しました。続きから編集できます。",
                   "The app closed while you were making a story. You can pick up where you left off."))
        }
        .confirmationDialog(L("送れなかったストーリーがあります", "A story didn't finish sending"),
                            isPresented: $showPendingFailure, titleVisibility: .visible) {
            // 言葉の判定で断られた並びは送り直さない（同じ文では通らない・`StoryUploadCenter.needsEditing`）
            if !uploads.needsEditing {
                Button(Labels.Common.sendAgain) {
                    uploads.retry()
                    dismiss()
                }
            }
            // ホームの輪（`StoriesRow`）と同じ言葉と数え方にする（「やめる」では消えると分からなかった・2026-12-12）
            Button(StoryQueue.discardTitle, role: .destructive) { uploads.discard() }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            if case .failed(let message, let remaining) = uploads.phase {
                Text(message + "\n" + StoryQueue.discardNote(remaining: remaining))
            }
        }
        .alert(L("書きかけの下書きがあります", "You have a saved draft"), isPresented: $showRestore) {
            Button(L("続きから", "Continue")) { restoreDraft() }
            Button(L("下書きを削除", "Delete draft"), role: .destructive) { drafts.clear() }
            // 「キャンセル」は**残す**。この回の投稿が成功しても消さない
            Button(Labels.Common.cancel, role: .cancel) { keptDraftStamp = drafts.draft?.savedAt }
        } message: {
            Text(L("この端末に残しておいたものです。続きから編集できます。",
                   "Kept on this device. You can pick up where you left off."))
        }
    }

    /// カメラと写真選びの段
    private var composerPickers: some View {
        composerQuestions
        .viewTypeBoundary()
        // カメラの許可の無い画面の「写真から選ぶ」は、カメラを閉じてから写真選びへ。まだ1枚も無ければ下の格子がそのまま見える（開かない）
        .fullScreenCover(isPresented: $showCamera, onDismiss: {
            guard libraryAfterCamera else { return }
            libraryAfterCamera = false
            if StoryCameraRules.opensLibraryAfterCamera(shotCount: shots.count) { showLibrary = true }
        }) {
            StoryCaptureView(onPhoto: acceptFromCamera, onVideo: acceptRecordedVideo,
                             onPickFromLibrary: { libraryAfterCamera = true })
        }
        // **まとめて選べる**（モック4-5）。メニューの中に `PhotosPicker` を置くと
        // 開かないことがあるので、旗で開く
        // **元の形のまま受け取る（`.current`）**——埋め込みの写真選び（`pickStage`）と同じ理由。既定だと
        // JPEG などに作り直し終えるまで選択が知らされず、その間は並びに出ない（2026-10-16）
        .photosPicker(isPresented: $showLibrary, selection: $pickerItems,
                      maxSelectionCount: max(1, StoryQueue.maxShots - shots.count),
                      matching: .any(of: [.images, .videos]),
                      preferredItemEncoding: .current)
        .onChange(of: pickerItems) { _, items in
            Task { await load(items) }
        }
    }

    private var composer: some View {
        composerPickers
        .viewTypeBoundary()
        // 🔴 **選んだ写真・置いた文字を黙って消さない。** 以前は ✕ も下へ払うのも
        // 確かめずに閉じ、下書きにも残らなかった。「下書きに保存」は上の
        // 「下書きに保存」と同じ道（`saveDraft`）で、**書けたときだけ閉じる**
        //
        // 🔴 **前の下書きを残すと決めた（「続きから」でキャンセル・まだ答えていない）間は
        // 「下書きに保存」を出さない。** 下書きは1件だけなので、保存すると残すと決めた
        // 下書きを黙って置き換える（投稿の `keepsDraft` と同じ判断）。
        // 「保存せずに閉じる」は**この回の変更だけ**を残さない（戻した前の下書きは残る）。
        // 「続きから」の「下書きを削除」は下書きごと消すので、言葉を分ける。
        // **「捨てる」という言い方は使わない**（owner の好み・2026-10-09）
        //
        // 🔴 **写真の読み込み中は「下書きに保存」を出さない**（`leaveDialog`）。上の段の「下書きに保存」の
        // 下書き保存と同じ条件——片方だけ止めると、読み込み中の写真を落とした下書きが別の口から書けた
        //
        // 2026-10-29（#400）: 下書きから開いた回は「この下書きを更新」（先頭・既定）／「別の下書きとして保存」／
        // 「変更を残さずに閉じる」。新しいストーリーで下書きがいっぱいなら保存を出さず「下書きを整理する」へ
        .unsavedCloseGuard(leave, isPresented: $showLeaveConfirm,
                           title: leaveDialog.title,
                           canSave: leaveDialog.canSave,
                           saveTitle: leaveDialog.saveTitle,
                           secondaryTitle: leaveDialog.secondary?.title,
                           discardTitle: leaveDialog.discardTitle,
                           message: leaveDialog.message,
                           onSave: { saveDraft() },
                           onSecondary: {
                               switch leaveDialog.secondary {
                               case .saveAsNew?: saveDraft(asNew: true)
                               case .tidy?: openDraftList(tidying: true)
                               case nil: break
                               }
                           },
                           onDiscard: {
                               stopWaitingToPost()
                               picks.stop()
                               discardAllVideos()
                               // 保存せずに閉じると決めたので、黙って残した書きかけも消す
                               clearAutoDraft()
                               dismiss()
                           })
        // 上の段の「下書きに保存」を下書きから開いた回に押した
        .confirmationDialog(DraftsText.updateTitle, isPresented: $showSaveChoice, titleVisibility: .visible) {
            Button(DraftsText.update) { saveDraft() }
            if !DraftLibrary.isFull(count: draftCount) {
                Button(DraftsText.saveAsNew) { saveDraft(asNew: true) }
            }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(DraftsText.updateMessage)
        }
        // 下書きの一覧（写真選びの上の「下書き n ›」・いっぱいのときの「下書きを整理する」）
        // 削除を本当に済ませたら件数を読み直す（閉じたときの読み直しが削除より先に走っても残らない）
        .onChange(of: draftLibrary.revision) { _, _ in refreshDraftCount() }
        .sheet(isPresented: $showDrafts, onDismiss: refreshDraftCount) {
            NavigationStack {
                DraftsView(presentation: .sheet, initialFilter: tidyingDrafts ? nil : .story,
                           tidying: tidyingDrafts,
                           onOpen: { entry in openFromList(entry) })
            }
        }
    }

    // MARK: - 下書き（2026-10-29・#400）

    /// 件数を読み直す（入口・閉じる確認・いっぱいか）
    private func refreshDraftCount() {
        guard let userId = auth.userId else {
            draftCount = 0
            return
        }
        draftCount = draftLibrary.count(for: userId)
        draftMegabytes = DraftLibrary.megabytes(draftLibrary.entries(for: userId))
    }

    /// いま開いている下書きが保存されている（下書きから開いた・`drafts.draft` が在る）
    private var openedSavedDraft: Bool { drafts.draft != nil }

    private func openDraftList(tidying: Bool) {
        tidyingDrafts = tidying
        Task {
            // 確認のダイアログが閉じきってから出す
            if tidying { try? await Task.sleep(nanoseconds: 350_000_000) }
            showDrafts = true
        }
    }

    /// 一覧で選んだ下書きを開く。ストーリーはこの画面に戻す。**投稿はこの画面を閉じて投稿の画面へ渡す**
    /// （入口は写真がまだ無いときだけ出すので、閉じても失うものは無い）
    private func openFromList(_ entry: DraftLibrary.Entry) {
        showDrafts = false
        guard entry.kind == .story else {
            TabRouter.shared.openDraft(entry)
            closeWithoutChanges()
            return
        }
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard shots.isEmpty else { return }
            if entry.id == DraftLibrary.autoStoryId {
                autoSlotOwned = true
                restoreDraft(from: autoDrafts)
            } else {
                openEntry(entry.id)
            }
        }
    }

    /// その下書きを今の下書きにして戻す（読めない写真は外して戻す・一覧で「読めた分で続ける」を選んで来た）
    private func openEntry(_ id: String) {
        drafts.select(entry: id)
        guard drafts.draft != nil else {
            message = L("下書きが見つかりませんでした", "Couldn\u{2019}t find that draft")
            return
        }
        restoreDraft()
    }

    /// 写真選びの上の「下書き n ›」（件数バッジは真鍮＋墨＋黒の縁・黒地の上）
    private var draftsEntryRow: some View {
        Button { openDraftList(tidying: false) } label: {
            HStack(spacing: 10) {
                Image(systemName: "square.and.pencil")
                    .font(.body)
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityHidden(true)
                Text(DraftsText.title)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                CountBadge(count: draftCount)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, JPSpace.m)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DraftsText.entryAccessibility(draftCount))
        .accessibilityIdentifier("story.drafts")
    }

    // MARK: - 写真

    /// 写真と、上下と右の暗がり
    private var photoStage: some View {
        ZStack(alignment: .bottomLeading) {
            // 写真の後ろの地は黒（紺はパレットに無い）（デザインシステム「黒塗りの真鍮」）
            WebTheme.background.opacity(preview == nil ? 0 : 1)
            if let preview {
                StoryCanvas(preview: preview, imageSize: previewSize, overlays: overlays, framing: framing,
                            // 打っている札は打つ画面の真ん中に出す（写真の上に二重に出さない）
                            hiddenId: typingShotId == shots[current].id ? typingId : nil,
                            onTap: { overlay in
                                // 付けた曲の札は**押すたびに形が替わる**（2026-10-28・Instagram と同じ）
                                if SongSticker.isSticker(overlay, of: song) {
                                    cycleSongSticker(overlay.id)
                                    return
                                }
                                // **押したらすぐ打つ画面へ**（時刻・日付は書体・色・大きさだけ）。スタンプは何もしない
                                if StoryTextEditing.opensTyping(overlay) { startTyping(overlay.id) }
                            },
                            // 写真を押したら投票の欄を閉じる。何も無い所を押したら、文字を書き始める
                            // （まだ文字の無い写真だけ・`StoryTextEditing.photoTap`）
                            onTapPhoto: { tapPhoto() },
                            // VoiceOver の入口（右の「文字」と同じ）
                            onWriteText: { startNewText() },
                            // ゴミ箱へ運んで離した（VoiceOver の「消す」も）。**表示中の写真の札**
                            onDelete: { id in deleteOverlay(id) },
                            onDraggingChange: { dragging in
                                draggingOverlay = dragging
                                // 動かし始めたら案内は役目を終えた
                                if dragging { showPlaceHint = false }
                            },
                            vote: vote,
                            voteSelected: voteSelected,
                            onTapVote: { voteSelected = true },
                            photoId: shots.indices.contains(current) ? shots[current].id : nil,
                            // 「ひとこと」の欄は**写真と札の間**に敷く（札の上に重ねると、真ん中の札を
                            // 欄が先に取って動かせなかった）
                            underOverlays: AnyView(captionLayer),
                            songArt: songArt,
                            songStickersCovered: songStickersCovered,
                            drawingStrokes: shots[current].drawing.strokes,
                            liveStroke: liveStroke)
            } else {
                // 写真を読めなかった1枚（並びには居る）。黒のまま
                Color.black
            }
        }
        .overlay(alignment: .top) {
            LinearGradient(colors: [Color.black.opacity(0.6), Color.black.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 150)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.6)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 170)
                .allowsHitTesting(false)
        }
        // 右端の薄い暗がり（白い丸3つを明るい写真の上でも読めるように・板 96・黒 32%）。丸と一緒に出し入れする
        .overlay(alignment: .trailing) {
            if railShown {
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(StoryComposeRail.edgeShadeOpacity)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: StoryComposeRail.edgeShadeWidth)
                    .allowsHitTesting(false)
            }
        }
    }

    /// 案内、知らせ、並び、枚数
    private var photoMarks: some View {
        photoStage
        .viewTypeBoundary()
        // 入口の案内「写真を押すと、文字を書けます」と知らせ（読み込めなかった・曲の札を置けない等）。
        // 知らせは前は写真の下の帯に積んでいたが、帯の高さが変わると写真の枠が見る画面とずれる（案6・2026-12-21 判断）
        // ので、写真の下の方に小さく重ねる。**案内と知らせは1つの縦の並びに置く**——別々に重ねると同じ高さに出て
        // 重なった（2026-12-21 のレビュー）。両方出るときは案内が上。知らせは指を素通りさせる（案内は押せる）
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if showTextHint && typingId == nil && !draggingOverlay && !votePanelOpen && !sidePanelOpen && !currentHasText {
                    textHint
                }
                if picks.showsProgress && typingId == nil && !votePanelOpen && !sidePanelOpen {
                    photoLoading
                        .viewTypeBoundary()
                        .opacity(draggingOverlay ? 0 : 1)
                        .allowsHitTesting(!draggingOverlay)
                        .accessibilityHidden(draggingOverlay)
                }
                if typingId == nil && !votePanelOpen && !sidePanelOpen && prepared != nil && !photoNotes.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(photoNotes, id: \.self) { note in
                            Text(note)
                                .font(JPFont.footnote)
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .jpGlass(in: Capsule())
                                .viewTypeBoundary()
                        }
                    }
                    .allowsHitTesting(false)
                    .opacity(draggingOverlay ? 0 : 1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, StoryComposeRail.notesBottom)
        }
        .overlay(alignment: .center) {
            if showPlaceHint && typingId == nil && !draggingOverlay {
                placeHint
            }
        }
        .overlay(alignment: .bottomLeading) {
            if typingId == nil && !votePanelOpen && !sidePanelOpen && preview != nil {
                mediaStrip
                    .viewTypeBoundary()
                    .padding(.leading, 16)
                    .padding(.bottom, 20)
                    // 札を動かしている間は**隠すだけ**（消すと、打っている欄が外れてキーボードが閉じ、
                    // 枠が伸びて札が指から外れた・81cbd07 のレビュー）
                    .opacity(draggingOverlay ? 0 : 1)
                    .allowsHitTesting(!draggingOverlay)
                .accessibilityHidden(draggingOverlay)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if typingId == nil && !votePanelOpen && !sidePanelOpen && preview != nil && (shots.count > 1 || currentClip != nil) {
                // 何枚目か（等幅）。表示秒数は右の「編集」にある。動画の1本は長さの札を上に重ねる（札 #500）
                VStack(alignment: .trailing, spacing: 6) {
                    if let clip = currentClip { videoBadge(clip).viewTypeBoundary() }
                    if shots.count > 1 { shotCounter }
                }
                    .padding(.trailing, 16)
                    .padding(.bottom, 30)
                    // 札を動かしている間は**隠すだけ**（消すと、打っている欄が外れてキーボードが閉じ、
                    // 枠が伸びて札が指から外れた・81cbd07 のレビュー）
                    .opacity(draggingOverlay ? 0 : 1)
                    .allowsHitTesting(!draggingOverlay)
                .accessibilityHidden(draggingOverlay)
            }
        }
    }

    /// 写真を画面いっぱいに（下の角だけ半径24）。上下と右端の暗がり、
    /// 写真の上のひとこと・撮影地（曲は動かせる札）、左下の並び、右下の何枚目か、下の方の知らせ（板 24・案6）
    private var photoArea: some View {
        photoMarks
        .viewTypeBoundary()
        // 描く面（2026-11-09）。写真の上に全面で重ね、指を全部受ける（下の文字・札・写真の操作は効かない）
        .overlay {
            if drawMode && typingId == nil && !votePanelOpen && shots.indices.contains(current) {
                StoryDrawingSurface(pen: pen, imageSize: previewSize, drawing: shots[current].drawing,
                                    others: otherDrawingTotals,
                                    live: liveStroke,
                                    onCommit: { stroke in commitStroke(stroke) },
                                    onLimit: { drawLimitReached() })
            }
        }
        .overlay(alignment: .bottom) {
            if drawMode && typingId == nil && !votePanelOpen && shots.indices.contains(current) {
                StoryDrawPanel(pen: $pen)
            }
        }
        .overlay(alignment: .bottom) {
            if filterPanelOpen && typingId == nil && !votePanelOpen && shots.indices.contains(current) {
                StoryFilterPanel(choice: filterBinding, swatches: filterSwatches)
                    // 見本は、欄を開いたとき・写真が替わったときに作る（開いていない間は作らない）
                    .task(id: shots[current].id) { await loadFilterSwatches() }
                    // 札を運んでいる間は隠す（下のゴミ箱が欄の下に隠れた・投票の欄と同じ）
                    .opacity(draggingOverlay ? 0 : 1)
                    .allowsHitTesting(!draggingOverlay)
                    .accessibilityHidden(draggingOverlay)
            }
        }
        .overlay(alignment: .bottom) {
            if votePanelOpen {
                VotePanel(vote: Binding(
                    get: { vote.wrappedValue ?? .new() },
                    set: { vote.wrappedValue = $0 }
                )) {
                    vote.wrappedValue = nil
                    voteSelected = false
                }
                // 札を運んでいる間は隠す（下のゴミ箱が欄の下に隠れた）
                .opacity(draggingOverlay ? 0 : 1)
                .allowsHitTesting(!draggingOverlay)
                .accessibilityHidden(draggingOverlay)
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { rememberCanvas(geometry.size) }
                    .onChange(of: geometry.size) { _, size in rememberCanvas(size) }
            }
        }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 24, bottomTrailingRadius: 24))
    }

    // MARK: - 写真を選ぶ段

    /// 写真を選んでいる最中か（`UploadView.pickingPhotos` と同じ決まり。替えたり別の画面へ移ったりすると印が消える）
    private var pickingPhotos: Bool {
        var marking = !librarySelection.isEmpty
        if case .grid = libraryFeed.content { marking = librarySelecting }
        return CreateFlowRules.picking(marking: marking, loading: loadingPicks > 0, singleTap: loadingAssetId != nil)
    }

    /// 写真が0枚のとき。**開いてすぐ最近の写真と動画の一覧**。
    ///
    /// 2026-11-15 判断（札 #627・owner「ストーリーを追加押すとカメラ起動しちゃう！」）: 今のインスタと同じ形。
    /// 写真の許可があれば自前の一覧（`LibraryGrid`・先頭のマスはカメラ・押せばそのまま作る段へ）。
    /// 許可が無ければ前の埋め込みの写真選び（許可が要らない）と、許可を増やす1行。決まりは `StoryLibraryRules.content`。
    /// 開いたときの問い（送れなかった・続きから）は前のまま、この上に先に出る
    private var pickStage: some View {
        VStack(spacing: 0) {
            // 2026-11-18 判断（案 B1・owner 採用）: 見出しの行は投稿と同じ部品（`LibraryPickHeader`・左にガラスの丸の
            // 「閉じる」、真ん中に「新しいストーリー」、右に「アルバム」「選択」）。一覧でないとき（許可が無い）は
            // 右にカメラ（前のまま・撮って入れる）
            if case .grid = libraryFeed.content {
                LibraryPickHeader(title: CreateFlowRules.title(.story),
                                  onClose: closeFromPickStage,
                                  selecting: librarySelecting,
                                  onToggleSelect: {
                                      librarySelecting.toggle()
                                      if !librarySelecting { libraryMarked = [] }
                                  },
                                  onAlbums: { showLibrary = true },
                                  busy: loadingPicks > 0,
                                  idPrefix: "story.library",
                                  selectHint: L("何枚かに印を付けて、まとめてストーリーにします", "Mark several to post them together"))
            } else {
                systemPickerHeader.viewTypeBoundary()
            }

            // 写真選びの手前に下書きの入口（2026-10-29・#400）。下書きが無ければ出さない
            // 選んでいる間と読んでいる間は薄くして押せなくする。行ごと消すと、「次へ」を押した瞬間に写真選びがずれる
            if draftCount > 0 {
                let locked = pickingPhotos || loadingPicks > 0
                draftsEntryRow
                    .viewTypeBoundary()
                    .disabled(locked)
                    .opacity(locked ? 0.4 : 1)
                    .padding(.bottom, 4)
            }

            // 選んだ順に並ぶ。🔴 **`.continuousAndOrdered` でなければならない**（2026-10-09）。
            // `.ordered` は「追加」を押した時にだけ選択を渡すが、その「追加」は下で止めている——
            // 写真に印が付いても `librarySelection` は空のまま、「次へ」が「写真を選んでください」で
            // 押せなかった（owner の報告・1.0.72/1.0.73。Mac の run 364 で再現）。
            // **元の形のまま受け取る（`.current`）**。既定（`.automatic`）だと、写真を JPEG などに
            // 作り直し終えるまで選択が知らされず、その間は丸だけが出る。大きな写真・iCloud の写真ほど長い。
            // 読み込みは `Data` で受けて画像にするので、HEIC のままで困らない
            switch libraryFeed.content {
            case .grid(let limited):
                if limited {
                    LibraryAccessRows.limited(idPrefix: "story.library") {
                        Task { await libraryFeed.addAllowedPhotos() }
                    }
                    .viewTypeBoundary()
                }
                LibraryGrid(items: libraryFeed.items, order: libraryFeed.order, loaded: libraryFeed.loaded,
                                 selecting: librarySelecting, marked: libraryMarked,
                                 loadingId: loadingAssetId, loading: loadingPicks > 0,
                                 limit: StoryQueue.maxShots,
                                 onCamera: { showCamera = true },
                                 onOrder: { libraryFeed.sort(by: $0) },
                                 onTap: tapLibraryItem,
                                 onSweep: { librarySelecting = true; libraryMarked = $0 })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                libraryFooter.viewTypeBoundary()
            case .systemPicker(let offer):
                if let offer {
                    LibraryAccessRows.offer(offer, idPrefix: "story.library", enabled: !pickingPhotos,
                                            onAsk: { Task { await libraryFeed.requestAccess() } },
                                            onSettings: {
                                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                                            })
                        .viewTypeBoundary()
                }
                PhotosPicker(selection: $librarySelection,
                             maxSelectionCount: StoryQueue.maxShots,
                             selectionBehavior: .continuousAndOrdered,
                             matching: .any(of: [.images, .videos]),
                             preferredItemEncoding: .current) {
                    Text(L("写真を選ぶ", "Choose photos"))
                }
                .photosPickerStyle(.inline)
                .photosPickerDisabledCapabilities(.selectionActions)
                .photosPickerAccessoryVisibility(.hidden, edges: .all)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .viewTypeBoundary()

                pickFooter.viewTypeBoundary()
            }
        }
        // 許可の段は開くたび・設定から戻ったたびに読み直す（設定で許可を変えて戻ってきた人に、そのまま一覧を出す）
        // 投稿の入口の中なら、一覧を見ている間を知らせる（下の「投稿 | ストーリー」を出す・払って替える・2026-11-18 案 B1）
        .onAppear {
            libraryFeed.refresh()
            createFlow?.noteLibrary(true, from: .story)
        }
        .onDisappear { createFlow?.noteLibrary(false, from: .story) }
        .modifier(CreateFlowPickingNote(picking: pickingPhotos, sender: .story))
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { libraryFeed.refresh() }
        }
        // 埋め込みの写真選びで付けた印は、一覧に替わったら持ち越さない（見えない印の写真が、撮った1枚の前に入る）
        .onChange(of: libraryFeed.content) { _, content in
            if case .grid = content { librarySelection = [] }
        }
    }

    // MARK: - 最近の写真と動画の一覧（札 #627）

    /// 写真を選ぶ段を閉じる（左上の「閉じる」）。書きかけの扱いは前のまま（`StorySimpleRules.close`）
    private func closeFromPickStage() {
        switch StorySimpleRules.close(leave) {
        case .closeClearingAutoDraft: closeWithoutChanges()
        case .confirm: showLeaveConfirm = true
        case .stay: break
        }
    }

    /// 許可が無い（埋め込みの写真選び）ときの見出しの行。左に「閉じる」、真ん中に題、右にカメラ（撮って入れる）
    private var systemPickerHeader: some View {
        ZStack {
            Text(CreateFlowRules.title(.story))
                .font(.headline)
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: closeFromPickStage) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .jpGlass(in: Circle())
                        // 角の物は当たりを角の側へ 60pt 四方まで広げる（見た目はそのまま・`CornerTapArea`・2026-11-14）
                        .cornerTapArea(.topLeading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Labels.Common.close)
                Spacer()
                if CameraPicker.isAvailable {
                    // 撮って入れる（前のカメラの流れ。撮ったら `accept` で並びに入り、仕上げる段へ）
                    Button { showCamera = true } label: {
                        Image(systemName: "camera")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                            .background(WebTheme.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    // 印が上限まで付いていたら押せない（撮った1枚が上限で入らず失われる）
                    .disabled(loadingPicks > 0 || !cameraAllowed)
                    .opacity(loadingPicks > 0 || !cameraAllowed ? 0.4 : 1)
                    .accessibilityLabel(L("カメラ", "Camera"))
                    .accessibilityHint(cameraAllowed ? ""
                        : L("選べるのは\(StoryQueue.maxShots)枚までです。印を外すと撮れます",
                            "Up to \(StoryQueue.maxShots) photos. Unmark one to use the camera"))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    /// マスを押した。ふだんは**そのまま読み込んで作る段へ**（「＋ → 選ぶ」の2回）。「選択」の間は印を付ける・外す
    private func tapLibraryItem(_ item: StoryLibraryRules.Item) {
        switch StoryLibraryRules.tapAction(selecting: librarySelecting,
                                           isMarked: libraryMarked.contains(item.id),
                                           markedCount: libraryMarked.count, loading: loadingPicks > 0) {
        case .open:
            Task { await loadLibraryItems([item]) }
        case .toggle:
            libraryMarked = StoryLibraryRules.toggled(libraryMarked, id: item.id)
        case .ignore:
            break
        }
    }

    /// 一覧のときの下（知らせと、「選択」の間だけ白い「次へ（N枚）」）
    private var libraryFooter: some View {
        let next = StorySimpleRules.nextButton(selected: libraryMarked.count, loading: loadingPicks > 0)
        let shown = message != nil || librarySelecting || picks.showsProgress
        return VStack(spacing: 10) {
            if let message {
                Text(message).font(JPFont.footnote).foregroundStyle(WebTheme.text2)
            }
            if picks.showsProgress { pickLoading.viewTypeBoundary() }
            if librarySelecting {
                nextPill(next) {
                    // 選んだ順に読む。読み終えたら「選択」を下ろす（全部外して戻ったときに前の印を残さない）
                    let picked = libraryFeed.picked(libraryMarked)
                    Task {
                        // 途中でやめた回は印を残す（投稿と同じ。同じ写真を選び直しやすい）
                        guard await loadLibraryItems(picked) else { return }
                        librarySelecting = false
                        libraryMarked = []
                    }
                }
                .accessibilityIdentifier("story.library.next")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, shown ? 10 : 0)
        .padding(.bottom, shown ? 8 : 0)
    }

    /// 写真を選ぶ段のカメラを押せるか（印が上限まで付いていれば押せない）
    private var cameraAllowed: Bool {
        StorySimpleRules.canUseCameraOnPickStage(selected: librarySelection.count)
    }

    /// 写真を選ぶ段の下（知らせと白い「次へ（N枚）」）
    private var pickFooter: some View {
        let next = StorySimpleRules.nextButton(selected: librarySelection.count, loading: loadingPicks > 0)
        return VStack(spacing: 10) {
            if let message {
                Text(message).font(JPFont.footnote).foregroundStyle(WebTheme.text2)
            }
            if picks.showsProgress { pickLoading.viewTypeBoundary() }
            nextPill(next) {
                // 読み込みは前の `load`（読めたものから並びに入り、1枚入ると仕上げる段に移る）
                let items = librarySelection
                Task { await load(items) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// 写真を選ぶ段の、読み込みの進みと「残りの読み込みをやめる」（投稿の一覧の段と同じ部品）
    private var pickLoading: some View {
        VStack(spacing: 10) {
            if showsLoadingRow {
                PhotoLoadingRow(progress: picks.progress, fromCloud: picks.fromCloud)
                    .frame(minHeight: WebTheme.minTapTarget)
            }
            StopLoadingButton(hint: "", identifier: "story.stopLoading") { picks.stop() }
        }
    }

    private var showsLoadingRow: Bool {
        StorySimpleRules.showsLoadingRow(total: picks.progress?.total, tileSpinner: loadingAssetId != nil,
                                         fromCloud: picks.fromCloud)
    }

    /// 仕上げる段の、読み込みの進みと「残りの読み込みをやめる」。写真の下の帯は高さを変えられないので、
    /// ほかの知らせと同じく写真の下の方に重ねる（ガラスの地も同じ）
    private var photoLoading: some View {
        VStack(spacing: 6) {
            PhotoLoadingRow(progress: picks.progress, fromCloud: picks.fromCloud, onPhoto: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .jpGlass(in: Capsule())
            StopLoadingButton(hint: L("読めた写真だけで載せられます", "You can share the photos that have loaded"),
                              identifier: "story.stopLoading") { picks.stop() }
                .background { Color.clear.jpGlass(in: Capsule()) }
                // 字の幅だけ。横いっぱいにすると、写真に置いた文字を押したつもりで読み込みをやめてしまう
                .fixedSize(horizontal: true, vertical: false)
        }
        // 1行のまま画面の幅に収める
        .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
    }

    /// 写真を選ぶ段の白い「次へ（N枚）」（埋め込みの写真選びと一覧の「選択」で同じ1つ・札 #627）
    private func nextPill(_ next: StorySimpleRules.NextButton, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if loadingPicks > 0 {
                    ProgressView().tint(WebTheme.accentText)
                } else {
                    Text(next.title)
                }
            }
            // v2: 写真のある画面の主ボタン（白・50・`JPPillStyle.main(onPhoto: true)`）
            .jpPillButton(.main(onPhoto: true))
            .opacity(next.enabled || loadingPicks > 0 ? 1 : 0.5)
            .accessibilityLabel(next.title)
            .accessibilityValue(loadingPicks > 0 ? L("写真を読み込んでいます", "Loading photos") : "")
            .viewTypeBoundary()
        }
        .buttonStyle(.plain)
        .disabled(!next.enabled)
    }

    // MARK: - 道具（写真の右端の丸3つ・案6）

    /// 丸3つを出すか。打っている間・投票やフィルターや描く欄の間・写真を読めていない間は出さない
    private var railShown: Bool {
        typingId == nil && !votePanelOpen && !sidePanelOpen && preview != nil && !shots.isEmpty
    }

    /// 写真の右端の縦1列: 文字・足す・整える（`StoryComposeRail`）。絵だけの丸（40・ガラス）。
    /// 足す・整えるは押すと名前つきの一覧（系統のメニュー。選ぶか外を押すと閉じる）
    private var rail: some View {
        // 見た目の間が板の 8 になるよう、押せる所の余りを引く
        VStack(spacing: StoryComposeRail.stackSpacing(tapTarget: WebTheme.minTapTarget)) {
            textRailButton
            addMenu
            adjustMenu
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("道具", "Tools"))
    }

    /// 丸1つの見た目（絵だけ・40・ガラス）。押せる所は 44
    private func railCircle(_ item: StoryComposeRail.Item) -> some View {
        Image(systemName: item.symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: StoryComposeRail.circle, height: StoryComposeRail.circle)
            .jpGlass(in: Circle())
            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
            .contentShape(Circle())
    }

    /// 「文字」: 押したらすぐ写真の上で打つ（2026-12-22・前は「文字を書く」「ひとことを書く」を選ばせていた）
    private var textRailButton: some View {
        let item = StoryComposeRail.Item.text
        return Button { startNewText() } label: { railCircle(item) }
            .buttonStyle(.plain)
            .accessibilityLabel(item.accessibilityLabel)
            .accessibilityHint(item.accessibilityHint)
            .accessibilityIdentifier(item.identifier)
    }

    /// 「追加」の一覧（スタンプ・曲・撮影地・描く）。入れてある物は「追加済み」
    private var addRows: [StoryComposeRail.AddRow] {
        StoryComposeRail.addRows(overlays: overlays.wrappedValue, hasVote: vote.wrappedValue != nil,
                                 hasSong: song != nil, location: place.location,
                                 hasInk: shots.indices.contains(current) && shots[current].drawing.hasInk)
    }

    private var addMenu: some View {
        let item = StoryComposeRail.Item.add
        return Menu {
            ForEach(addRows, id: \.item) { row in
                addMenuRow(row)
            }
        } label: {
            railCircle(item)
        }
        .accessibilityLabel(item.accessibilityLabel)
        .accessibilityHint(item.accessibilityHint)
        .accessibilityIdentifier(item.identifier)
    }

    /// 一覧の1行。名前・絵・（入れてあれば）「追加済み」
    @ViewBuilder
    private func addMenuRow(_ row: StoryComposeRail.AddRow) -> some View {
        switch row.item {
        case .song where song != nil:
            // 付けた曲は変える・流し始め・外す（前の「曲」の札のメニューと同じ）
            Menu {
                Button(L("曲を変える", "Change song")) { showSongPicker = true }
                // 流し始め（Web の「好きな部分」と同じ `startSec`）。いまの位置をメニューに出す
                Button(L("流し始め（\(Photo.Song.startLabel(song?.startSec))）",
                         "Start point (\(Photo.Song.startLabel(song?.startSec)))")) { showSongStart = true }
                Button(L("曲を外す", "Remove song"), role: .destructive) { applySong(nil) }
            } label: {
                menuRowLabel(row.item.title, note: row.note, icon: row.item.icon)
            }
            .accessibilityLabel(row.accessibilityLabel)
            .accessibilityIdentifier(row.item.identifier)
        default:
            Button { add(row.item) } label: {
                menuRowLabel(row.item.title, note: row.note, icon: row.item.icon)
            }
            .accessibilityLabel(row.accessibilityLabel)
            .accessibilityHint(row.item.accessibilityHint ?? "")
            .accessibilityIdentifier(row.item.identifier)
        }
    }

    private func add(_ item: StoryComposeRail.AddItem) {
        switch item {
        // 札とスタンプのトレイ。投票もここ（前の「スタンプ」の札と同じ）
        case .sticker:
            captionFocused = false
            showStickerTray = true
        case .song: showSongPicker = true
        case .place: showPlaceEditor = true
        case .draw: openDraw()
        }
    }

    /// 系統のメニューの1行（名前・小さな一言・絵）。一言は名前の下に小さく出る
    @ViewBuilder
    private func menuRowLabel(_ title: String, note: String?, icon: StoryComposeRail.Icon) -> some View {
        Text(title)
        if let note { Text(note) }
        switch icon {
        case .system(let name): Image(systemName: name)
        case .asset(let name): Image(name)
        }
    }

    private func menuRowLabel(_ title: String, note: String?, symbol: String) -> some View {
        menuRowLabel(title, note: note, icon: .system(symbol))
    }

    /// 「編集」の一覧（フィルター・表示秒数／動画を切り取る・写真の合わせ方を戻す）
    private var adjustRows: [StoryComposeRail.AdjustRow] {
        StoryComposeRail.adjustRows(videoLength: currentClip?.durationLabel, durationSec: durationSec,
                                    framingIsIdentity: framing.wrappedValue.isIdentity,
                                    filterActive: shots.indices.contains(current) && !shots[current].filter.isNone)
    }

    private var adjustMenu: some View {
        let item = StoryComposeRail.Item.adjust
        return Menu {
            ForEach(adjustRows, id: \.identifier) { row in
                adjustMenuRow(row)
            }
        } label: {
            railCircle(item)
        }
        .accessibilityLabel(item.accessibilityLabel)
        .accessibilityHint(item.accessibilityHint)
        .accessibilityIdentifier(item.identifier)
    }

    @ViewBuilder
    private func adjustMenuRow(_ row: StoryComposeRail.AdjustRow) -> some View {
        switch row {
        case .duration:
            // 5・10・15 秒（前の「…」の「表示秒数」と同じ選び方）
            Menu {
                durationOptions
            } label: {
                menuRowLabel(row.title, note: row.note, symbol: row.symbol)
            }
            .accessibilityIdentifier(row.identifier)
        case .filter:
            // 2026-11-09: フィルター（写真は段 2a・動画は段 2b。動画は作る画面では表紙の1コマにかけて見せ、
            // 送るときに全コマへかける）
            Button { openFilters() } label: { menuRowLabel(row.title, note: row.note, symbol: row.symbol) }
                .accessibilityIdentifier(row.identifier)
        case .trim:
            // 動画の切り取り（2026-11-09）。長さの札からも開く
            Button { openTrim() } label: { menuRowLabel(row.title, note: row.note, symbol: row.symbol) }
                .accessibilityIdentifier(row.identifier)
        case .resetFraming:
            // 写真を拡大・移動・回転したら、元へ戻す口（2026-10-29 から**ここだけ**。写真の2回押しで戻すのは
            // やめた——1回押しで打ち始めるのが、2回押しを待つ分 0.3 秒遅れた）
            Button { framing.wrappedValue = .identity } label: {
                menuRowLabel(row.title, note: row.note, symbol: row.symbol)
            }
            .accessibilityIdentifier(row.identifier)
        }
    }

    /// 写真の上の「ひとこと」の層（左寄せ・縦は真ん中）。**`StoryCanvas` が写真と札の間に敷く**
    /// ——札が欄より上で指を取る（描く順も同じなので、札は欄の文字の上に重なって見える）
    @ViewBuilder
    private var captionLayer: some View {
        if typingId == nil && !votePanelOpen && !sidePanelOpen && preview != nil {
            captionBlock
                .viewTypeBoundary()
                .padding(.leading, 36)
                .padding(.trailing, 70)
                // 札を動かしている間は**隠すだけ**（消すと、打っている欄が外れてキーボードが閉じ、
                // 枠が伸びて札が指から外れた・81cbd07 のレビュー）
                .opacity(draggingOverlay ? 0 : 1)
                .allowsHitTesting(!draggingOverlay)
                .accessibilityHidden(draggingOverlay)
        }
    }

    /// 前の版の「ひとこと」の欄が見えているか（書いてある・打っている）。`StoryTextEditing.showsCaptionField`
    private var captionShown: Bool {
        // 空になった・書き始めたときに描き直す（ひとことの字は箱にあり、画面は見張っていない・札 #899）
        _ = captionMark
        return StoryTextEditing.showsCaptionField(caption: caption, focused: captionFocused)
    }

    /// 写真の真ん中に何か出ているか（ひとことの欄か、撮影地の札・候補）。曲の札はこれを避ける
    private var captionAreaShown: Bool {
        captionShown || (!place.location.isEmpty && !placeOnPhoto) || place.chip != nil
    }

    /// いま出している1枚に、もう文字があるか（`StoryTextEditing.hasText`）
    private var currentHasText: Bool {
        // 前の版のひとことが空になった・書き始めたときに描き直す（`captionMark`）
        _ = captionMark
        return StoryTextEditing.hasText(caption: caption, overlays: overlays.wrappedValue)
    }

    /// 写真の何も無い所を押した（札・投票は札が先に取る）。`StoryTextEditing.photoTap`
    private func tapPhoto() {
        switch StoryTextEditing.photoTap(hasText: currentHasText, captionFocused: captionFocused, voteOpen: voteSelected) {
        case .closeVote: voteSelected = false
        case .endCaption: captionFocused = false
        case .startText: startNewText()
        case .none: break
        }
    }

    /// 入口の案内「写真を押すと、文字を書けます」（2026-10-29 判断 #404・板 v2 の「指で動かす · 2本指で回す」と
    /// 同じ形: 写真の上なので白い字に黒の地・13pt・真鍮は使わない）。**押すとそのまま打ち始める**。
    /// 置き場は写真の下の方（真ん中は曲の札が来る所）。知らせと同じ縦の並びの上（`photoArea`）
    private var textHint: some View {
        Button { startNewText() } label: {
            Text(StoryTextEditing.textHint)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minHeight: WebTheme.minTapTarget)
                .background(Color.black.opacity(0.6), in: Capsule())
                .contentShape(Capsule())
                .viewTypeBoundary()
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("文字を書きます", "Add text"))
        .accessibilityIdentifier("story.textHint")
        .transition(.opacity)
    }

    /// 入口の案内を出す（写真が入った・文字がまだ無い・端末で1回だけ）。数秒で消す
    private func offerTextHint() {
        guard !shots.isEmpty, typingId == nil,
              StoryTextEditing.shouldShowTextHint(hasText: currentHasText) else { return }
        StoryTextEditing.markTextHintShown()
        withAnimation(.easeOut(duration: 0.2)) { showTextHint = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(StoryTextEditing.textHintSeconds))
            withAnimation(.easeOut(duration: 0.3)) { showTextHint = false }
        }
    }

    /// 打ち始めた・打っている間に欄が伸びたら、置いたままの曲の札で欄に掛かるものを欄の外へ
    /// （`SongSticker.clearedOfCaption`）。写真ごとに大きさが違うので、欄の端は写真ごとに測り直す。
    /// 🔴 **打ち始めた（`captionFocused`）ときだけ動かす**（2026-10-29 のレビュー）。
    /// 下書きを開いた・欄を測っただけで動かすと、開いたときの中身（`restoredContent`）とずれて、
    /// 何もしていないのに閉じるときに確認が出た。
    /// つまんで大きくしただけの札（`songMoved` は立たない）は置き直しの対象（意図どおり: 置いた位置のまま
    /// 大きくした札は、まだ「置いたまま」とみなす）
    private func clearSongStickersOfCaption() {
        guard captionFocused, let song else { return }
        for i in shots.indices {
            let band = SongSticker.captionBand(height: Double(captionHeight), canvas: canvasSize,
                                               image: shots[i].imageSize)
            let next = SongSticker.clearedOfCaption(shots[i].overlays, song: song, image: shots[i].imageSize,
                                                    band: band)
            if next != shots[i].overlays { shots[i].overlays = next }
        }
    }

    /// 写真の上のひとこと（明朝 30・影）と撮影地の札。**ひとことはその場で打つ**。
    /// v2: 見る画面と同じ 30（v1 は 32 で、作った形と見える形がずれていた）
    /// 曲は動かせる札として写真に置く（`SongSticker`）
    private var captionBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 🔴 **案内の字は白・薄い帯の上に**（2026-10-21・全画面の点検 run 609 の 90・91）。既定の灰の案内は
            // 赤い花や滝の白の上で溶けて読めなかった。写真の上は白だけ（CLAUDE.md）なので、字は白 90% に
            // 影を付け、まだ何も書いていない間だけ黒の薄い帯（`captionHintScrim`）を敷く
            // 2026-12-14 軽量化・札 #899: 打った字を見るのはこの欄だけ（箱 `captionDraft` を見張る）。
            // 画面全体は、空になった・書き始めた・開いた下書きと同じになった、のときだけ描き直す（`captionMark`）
            TextDraftReader(draft: captionDraft) { _ in
                TextField(L("文字を書く", "Add text"), text: Binding(
                    get: { caption },
                    // サーバーが 200字で切る（`stories.ts`）。**改行は入れない**（見る画面は1段落）
                    // 数え方はサーバーと同じ UTF-16（`PostLimits.limited`）。字で数えると絵文字の入った文が
                    // 黙って切られた。改行の置き換えは先に（置き換えたあとの長さで止める）
                    set: { caption = PostLimits.limited(old: caption,
                                                        new: $0.replacingOccurrences(of: "\n", with: " "),
                                                        limit: PostLimits.storyCaption) }
                ), prompt: Text(L("文字を書く", "Add text"))
                    .foregroundStyle(Color.white.opacity(Self.captionHintOpacity)),
                   axis: .vertical)
                    .focused($captionFocused)
                    // 隠している間（高さ0で画面に残す）は別の名札にする。XCUI は隠した欄の枠も高さのある物として
                    // 返した（PR #405）ので、見えている欄だけを "story.caption" と呼ぶ（2026-10-29）
                    .accessibilityIdentifier(captionShown ? "story.caption" : "story.caption.hidden")
                    .font(JPFont.display(Self.captionSize, relativeTo: .largeTitle))
                    .foregroundStyle(.white)
                    .lineLimit(1...4)
                    .jpPhotoTextShadow()
                    .background(alignment: .leading) {
                        if caption.isEmpty {
                            RoundedRectangle(cornerRadius: JPRadius.s)
                                .fill(Color.black.opacity(Self.captionHintScrim))
                                .padding(.horizontal, -10)
                                .padding(.vertical, -4)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    // 🔴 2026-10-29 判断（#404）: **空で打っていない欄は描かない**（帯も案内も・高さも取らない）。
                    // 2026-12-22: 前の版の下書きに在るひとことだけが出る。木からは外さず見えなくするだけ（打っている間に
                    // 空にしても、キーボードが急に閉じない）。見えない間は指も読み上げも素通り。撮影地の札は今のまま出す
                    .frame(height: captionShown ? nil : 0)
                    .opacity(captionShown ? 1 : 0)
                    .allowsHitTesting(captionShown)
                    .accessibilityHidden(!captionShown)
                    .padding(.bottom, captionShown ? 0 : -10)
            }
            // 撮影地は**動かせる札で見せる**（札 #499）。固定の札は、どの写真にも札が無いときだけ
            // （札が上限で置けなかった・札を置いた写真を外した・前の動きの下書き）
            if !place.location.isEmpty {
                if !placeOnPhoto { photoChip(symbol: "mappin", text: place.location) }
            } else if let spot = place.chip {
                spotSuggestionChip(spot)
            }
            // 曲は**動かせる札で見せる**。帯は**どの写真にも札が無いときだけ**（札が上限で置けなかった・
            // 札の文字を打ち直した・札を置いた写真を外した・前の動きの下書き）。以前は表示中の写真に
            // 札が無ければ出していて、札のある写真と二重に見え、札をゴミ箱に入れると帯が代わりに出て
            // 「消せない」になった（2026-09-30 の owner）。最後の札を消すと曲も外れる（`deleteOverlay`）
            if let song, let text = SongSticker.text(for: song),
               !shots.contains(where: { SongSticker.isOnPhoto($0.overlays, song: song) }) {
                photoChip(symbol: "music.note", text: text)
            }
        }
        // 欄の実際の高さ（字の大きさ・行数・撮影地の札で伸びる）。曲の札を置く位置に使う（`songStickerBand`）
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in captionHeight = height }
    }

    /// 曲の札を置けない理由の一言。**状態から毎回決める**（覚えておくと、写真を
    /// 切り替えた・札を消したあとも「置けませんでした」が残る）。写真や投稿の
    /// 知らせ（`message`）とは別の欄——投稿の途中失敗の知らせを上書きしない
    /// **どの写真にもいまの曲の札が無いときだけ出す**（札は1枚にしか置かないので、
    /// 別の写真に置いてあれば足りている）
    private var songNote: String? {
        guard let song, let text = SongSticker.text(for: song), !currentHasSongSticker,
              overlays.wrappedValue.count >= TextOverlay.maxCount else { return nil }
        let placed = String(text.prefix(TextOverlay.maxLength))
        guard !shots.contains(where: { $0.overlays.contains { $0.kind == .song && $0.text == placed } })
        else { return nil }
        return L("文字とスタンプがいっぱいなので、曲のスタンプは追加できません",
                 "No room for the song sticker on this photo")
    }

    /// いまの1枚に、付けた曲の札が置いてあるか
    private var currentHasSongSticker: Bool {
        guard let song, let text = SongSticker.text(for: song) else { return false }
        let placed = String(text.prefix(TextOverlay.maxLength))
        return overlays.wrappedValue.contains { $0.kind == .song && $0.text == placed }
    }

    /// 写真の上の札（v2 StoryComposer の `.stk`: 高さ 30・左右 12・黒 45%・13pt の白）
    private func photoChip(symbol: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(JPFont.footnote)
            Text(text).font(JPFont.footnote).lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, JPSpace.s)
        .frame(minHeight: Self.chipHeight)
        .background(Color.black.opacity(Self.chipFill), in: Capsule())
    }

    /// ひとことの大きさ（見る画面の `captionBlock` と同じ 30）・札の高さと地（v2 の板）
    nonisolated static let captionSize: Double = 30
    /// 空にしたひとことの欄の案内の字の白さ（写真の上は白だけ。灰の既定は写真に溶けた・2026-10-21）
    static let captionHintOpacity: Double = 0.9
    /// 何も書いていない間だけ案内の下に敷く黒の薄い帯（写真を隠しすぎない薄さ）
    static let captionHintScrim: Double = 0.35
    nonisolated static let chipHeight: CGFloat = 30
    static let chipFill = 0.45

    /// 撮影地の候補（`StorySpotSuggestion`）。**押したときだけ**撮影地に入る。
    /// 付けた札（`photoChip`）と見分けるため、破線の縁と「＋」（板の「写真を追加」と同じ破線）。
    /// 写真の上なので白だけ（真鍮は置かない）
    private func spotSuggestionChip(_ spot: OfficialSpot) -> some View {
        Button {
            let before = place.location
            place.pick()
            reconcilePlaceSticker(from: before)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus").font(JPFont.footnote.weight(.semibold))
                Image(systemName: "mappin").font(JPFont.footnote)
                Text(StorySpotLink.shortened(spot.name)).font(JPFont.footnote).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, JPSpace.s)
            .frame(minHeight: Self.chipHeight)
            .background(Color.black.opacity(Self.chipFill), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.45),
                                            style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            // **押せる所だけ上下に広げて 44pt に、並びは変えない**（見る画面の撮影地の行と同じ作り）
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .padding(.vertical, -7)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("撮影地の候補 \(spot.name)。追加", "Suggested place \(spot.name). Add"))
        .accessibilityHint(L("観光スポットの名前と位置を見る人に表示します", "Shows the spot's name and location to viewers"))
    }

    /// 撮影地の候補を解き直す鍵（写真の座標の並びと索引の数）
    /// 撮影地の候補を探す写真の位置。「撮影地の位置を付ける」がオフなら使わない（空）
    private var suggestionCoords: [Photo.Coords?] {
        attachesLocation ? shots.map(\.prepared.coords) : []
    }

    /// その人の「撮影地の位置を付ける」を読む。**nil（ログアウト・期限切れ）では替えない**
    private func loadAttachesLocation(for userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        attachesLocation = UploadLocationPreference().attachesLocation(userId: userId)
    }

    /// その人の「24時間後も自分用に残す」を読む（2026-11-11 判断）。**nil（ログアウト・期限切れ）と、
    /// もう読んだ人では替えない**（開いた下書きの値・この回に切り替えた値を残す）
    private func loadKeepInArchive(for userId: String?) {
        guard let userId, !userId.isEmpty, userId != keepInArchiveOwner else { return }
        keepInArchiveOwner = userId
        keepInArchive = StoryArchivePreference().keepsInArchive(userId: userId)
    }

    private func loadCloseFriends(clearing: Bool) async {
        await closeFriends.load(for: auth.userId, clearing: clearing) { try await environment.social.closeFriendIds() }
    }

    private struct CloseFriendsKey: Equatable {
        let audience: StoryAudience
        let userId: String?
    }

    private struct SuggestionKey: Equatable {
        let coords: [Photo.Coords?]
        let spots: Int
    }

    /// 右下の「1 / 2」（等幅・ガラスの札）。並べた写真の何枚目を直しているか
    private var shotCounter: some View {
        Text("\(current + 1) / \(shots.count)")
            .font(JPFont.mono(12))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .jpGlass(in: Capsule(), border: 0)
            .frame(minHeight: 44)
            .accessibilityLabel(L("\(shots.count)枚のうち\(current + 1)枚目", "Photo \(current + 1) of \(shots.count)"))
    }

    /// 5・10・15 秒（`StoryService.durationChoices`・owner「細かい時間いらない」）。受けて読む幅は 3〜15 のまま
    @ViewBuilder
    private var durationOptions: some View {
        ForEach(StoryService.durationChoices, id: \.self) { sec in
            Button {
                durationSec = sec
            } label: {
                if sec == durationSec {
                    Label(L("\(sec)秒", "\(sec)s"), systemImage: "checkmark")
                } else {
                    Text(L("\(sec)秒", "\(sec)s"))
                }
            }
        }
    }

    // MARK: - 上のバー

    /// 上の段を置く形（文字の大きさの上限・左右の余白）。置き場所は `StoryComposeRail.topBarPlacement` の1か所で決める
    private var topBarRow: some View {
        topBar
            .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
            .padding(.horizontal, 8)
            .padding(.top, 2)
    }

    /// 左は ✕（閉じる・確認つき）、真ん中は「フォロワーへ ⌄」、右は「下書きに保存」（案6・2026-12-21。
    /// 前の右上の「…」の下書き保存と同じ処理）。描く・投票・フィルターの欄・ひとことを打っている間は、
    /// 右は「完了」で、真ん中は出さない（前のまま）
    private var topBar: some View {
        // 間は必要な所だけ（並びの spacing を 0 にする。8 だと Spacer の両側にも付き、375 幅で真ん中が省かれた）
        HStack(spacing: 0) {
            if topBarShowsAudience {
                // **左・真ん中・右を1つの並びに**（2026-12-21 のレビュー）。前は真ん中を上に重ねていて、大きな文字では
                // 「下書きに保存」と重なり、重なった所は真ん中が指を取った。読み上げも左から順にならなかった。
                // 左右の幅を揃えて（相手の見えない写しを重ねる）、真ん中を画面の真ん中に保つ。詰まったら真ん中が縮む
                // 写しはボタンではなく同じ字・同じ大きさの見えない物（識別子・読み上げを持たせない）
                ZStack(alignment: .leading) {
                    saveDraftLabel.hidden().accessibilityHidden(true)
                    closeButton
                }
                Spacer(minLength: 0)
                audienceButton
                Spacer(minLength: 0)
                ZStack(alignment: .trailing) {
                    Color.clear.frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .accessibilityHidden(true)
                    saveDraftButton
                }
            } else {
                // 描いている間は ✕ を隠して取り消し・やり直しを置く（描いた線を誤って閉じて失わない・2026-11-09）
                if drawMode { drawHistoryButtons } else { closeButton }
                Spacer(minLength: 8)
                topBarDone
            }
        }
    }

    /// 真ん中の「フォロワーへ ⌄」と右の「下書きに保存」を出すか。描く・投票・フィルターの欄・ひとことを
    /// 打っている間は出さず、右は「完了」（前のまま）
    private var topBarShowsAudience: Bool {
        !drawMode && !votePanelOpen && !filterPanelOpen && !captionFocused
    }

    /// **閉じる。** この段は写真がある間だけ出るので、前の ✕ と同じ確認（下書きに保存しますか）を通す。
    /// 写真を全部外すと、ここを押さなくても写真を選ぶ段へ戻る
    private var closeButton: some View {
        Button {
            switch StorySimpleRules.close(leave) {
            case .closeClearingAutoDraft: closeWithoutChanges()
            case .confirm: showLeaveConfirm = true
            case .stay: break
            }
        } label: {
            // 押すと画面ごと閉じる（確認つき）ので、見た目は ✕・読み上げは「閉じる」
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .jpGlass(in: Circle())
                // 角の物は当たりを角の側へ 60pt 四方まで広げる（見た目はそのまま・`CornerTapArea`・2026-11-14）
                .cornerTapArea(.topLeading)
        }
        .buttonStyle(.plain)
        .disabled(leave == .wait)
        .accessibilityLabel(Labels.Common.close)
    }

    /// 欄を開いている間の右の「完了」（描く・投票・フィルター・ひとこと）
    @ViewBuilder
    private var topBarDone: some View {
        if drawMode {
            // 描画を終える（欄の間は投稿ボタンが隠れるので、閉じる口を見える所に出す・投票の欄と同じ）。
            // 描かずに進む道でもある（読み上げでは描けない）
            Button { drawMode = false } label: {
                Text(L("完了", "Done"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accentText)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(WebTheme.accentBackground, in: Capsule())
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("描画を終える", "Finish drawing"))
            .accessibilityIdentifier("story.draw.done")
        } else if votePanelOpen {
            // 投票の欄を閉じる（欄の間は投稿ボタンが隠れるので、閉じる口を見える所に出す）
            Button { voteSelected = false } label: {
                Text(L("完了", "Done"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accentText)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(WebTheme.accentBackground, in: Capsule())
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("投票の編集を終える", "Finish editing poll"))
        } else if filterPanelOpen {
            // フィルターの欄を閉じる（欄の間は投稿ボタンが隠れるので、閉じる口を見える所に出す・投票の欄と同じ）
            Button { filterPanelOpen = false } label: {
                Text(L("完了", "Done"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accentText)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(WebTheme.accentBackground, in: Capsule())
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("フィルターを終える", "Finish choosing a filter"))
            .accessibilityIdentifier("story.filter.done")
        } else if captionFocused {
            // ひとことのキーボードを閉じる（複数行なので Return では閉じない）
            Button { captionFocused = false } label: {
                Text(L("完了", "Done"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accentText)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(WebTheme.accentBackground, in: Capsule())
                    // 見た目は 36 の札のまま、押せる所は 44（CLAUDE.md の最小）
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 上の真ん中の「フォロワーへ ⌄」。誰に見せる（シート）。**いま選んでいる相手がそのまま題になる**（載せる直前に
    /// 分かる・札 #1108）。親しい友達のときは字と ★ の両方で言う（写真の上なので白）。前は写真の下の線のボタン
    private var audienceButton: some View {
        Button { openAudience() } label: {
            HStack(spacing: 6) {
                if audience == .closeFriends {
                    Image(systemName: "star.fill")
                        .font(.caption)
                }
                // 詰まったら縮め、それでも入らなければ末尾を省く（左右のボタンの当たりを奪わない）
                Text(audience.buttonTitle)
                    .font(JPFont.bodyEmphasis)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(WebTheme.minimumScale(forTextSize: CGFloat(JPTypeScale.body)))
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("見せる相手: \(audience.label)", "Audience: \(audience.label)"))
        .accessibilityIdentifier("story.audience")
        .accessibilityHint(L("見せる相手と、返信を受け取るか、24時間後も残すかを選べます",
                             "Choose who can see it, replies and whether to keep it after 24 hours"))
    }

    /// 「誰に見せる？」を開く。載せる準備の途中なら、先に準備をやめる（`StorySimpleRules.audienceTap`）
    private func openAudience() {
        switch StorySimpleRules.audienceTap(preparing: isWaitingForSpots, locked: isBurning || isExportingVideo) {
        case .open: break
        case .stopAndOpen: stopWaitingToPost()
        case .ignore: return
        }
        showAudience = true
    }

    /// 上の右の「下書きに保存」（文字のボタン）。前の右上の「…」の下書き保存と同じ処理・同じ条件。
    /// **写真が無ければ下書きにできない。** 文字だけ残しても「続きから」で出すものが無い。
    /// 残すと決めた下書きがある間・読み込み中も止める（閉じる確認の「下書きに保存」と同じ条件）
    /// 動画が入っているときは薄くしたまま押せて、押すと理由を知らせる（前は名前に理由を出していた。
    /// **押せない理由が見えない物を置かない**・`StoryComposeRail.saveDraftState`）
    private var saveDraftButton: some View {
        let state = StoryComposeRail.saveDraftState(
            hasPhoto: prepared != nil, hasVideo: hasVideoShot,
            keepsOtherDraft: Self.keepsDraft(stamp: drafts.draft?.savedAt, keptStamp: keptDraftStamp,
                                             unansweredStamp: unansweredDraftStamp),
            loading: loadingPicks > 0)
        return Button {
            switch state {
            case .explains(let reason): message = reason
            case .disabled: break
            // 下書きから開いた回は「この下書きを更新／別の下書きとして保存」を尋ねる（#400）
            case .enabled: if openedSavedDraft { showSaveChoice = true } else { saveDraft() }
            }
        } label: {
            saveDraftLabel
                .contentShape(Rectangle())
                .opacity(state == .enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(state == .disabled)
        .accessibilityHint({ if case .explains(let reason) = state { return reason } else { return "" } }())
        .accessibilityIdentifier("story.saveDraft")
    }

    /// 「下書きに保存」の字の形（ボタンと、左の幅合わせの見えない写しで同じ物を使う）。
    /// 写真の上なので白（真鍮・灰は置かない）。左右の内側は 8（12 だと 375 幅で真ん中が省かれる見込み）
    private var saveDraftLabel: some View {
        Text(L("下書きに保存", "Save draft"))
            .font(JPFont.bodyEmphasis)
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(minHeight: WebTheme.minTapTarget)
    }

    // MARK: - 足元

    /// 写真の下: 白い「シェアする」1つだけ（案6・2026-12-21）。帯の高さは見る画面の足元と同じ
    /// （`StoryComposeRail.footerHeight`）——写真の枠を見る人に届く枠と同じにする。知らせの文はここに積まず、
    /// 写真の下の方に重ねる（`photoNotes`）
    private var footer: some View {
        Button {
            post()
        } label: {
            // 押したら画面を閉じる。**送信中は自分の輪に出る**（板 27）
            // 送る前の索引を待っている間も同じ輪（押しても何も起きないように見せない）
            Group {
                if loadingPicks > 0 || isWaitingForSpots {
                    ProgressView().tint(WebTheme.accentText)
                } else {
                    Text(Self.postLabel)
                }
            }
            // v2: 写真のある画面の主ボタン（白・50）。横いっぱい
            .jpPillButton(.main(onPhoto: true))
            .opacity(prepared == nil ? 0.5 : 1)
            // 輪を出している間も読み上げは空にしない
            .accessibilityLabel(Self.postLabel)
            .accessibilityValue(loadingPicks > 0 ? L("写真を読み込んでいます", "Loading photos")
                                : isWaitingForSpots ? L("送る準備をしています", "Getting ready to share") : "")
        }
        .buttonStyle(.plain)
        .disabled(prepared == nil || loadingPicks > 0)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: StoryComposeRail.footerHeight)
    }

    /// 写真の下の方に重ねる知らせ（前は写真の下の帯に積んでいた `message` と `songNote`）
    private var photoNotes: [String] {
        [message, songNote].compactMap { $0 }
    }

    // MARK: - 文字と札

    /// 置いた直後の案内（板 v2 `StoryComposerText`「指で動かす · 2本指で回す」・12pt 以上）。
    /// 写真の上なので白い字に黒の地。字は `.footnote`（13pt・Dynamic Type に付いてくる）。
    /// **押せば消える**。札を動かし始めたときも隠す
    private var placeHint: some View {
        Button { showPlaceHint = false } label: {
            Text(StoryTextEditing.placeHint)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minHeight: WebTheme.minTapTarget)
                .background(Color.black.opacity(0.6), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("押すと消えます", "Tap to dismiss"))
        .accessibilityIdentifier("story.placeHint")
        .padding(.top, 120)
    }

    /// 新しい文字を足して、**すぐ打つ画面を開く**。上限なら断りを出す
    private func startNewText() {
        guard shots.indices.contains(current) else { return }
        guard let overlay = StoryTextEditing.newText(in: overlays.wrappedValue) else {
            message = StoryTextEditing.fullMessage
            return
        }
        overlays.wrappedValue.append(overlay)
        startTyping(overlay.id, isNew: true)
    }

    /// 打つ画面のゴミ箱。**空にして、打ち終えたときと同じ片付けを通す**（`finishTyping` が空の札を
    /// 取り除き、付けた曲の最後の札なら曲も外す——ゴミ箱へ運んだときと同じ扱い）
    private func deleteTyping() {
        guard let id = typingId else { return }
        typingBinding(id: id).wrappedValue.text = ""
        finishTyping()
    }

    /// 打つ画面の「キャンセル」。**打ち始める前に戻してから、打ち終えたときと同じ片付けを通す**
    /// （新しく足した札は取り除く・直していた札は直す前の札に戻す。`StoryTextEditing.cancel`）
    private func cancelTyping() {
        guard let id = typingId, let shotId = typingShotId,
              let i = shots.firstIndex(where: { $0.id == shotId }) else {
            finishTyping()
            return
        }
        shots[i].overlays = StoryTextEditing.cancel(shots[i].overlays, id: id, original: typingOriginal)
        finishTyping(showsHint: false)
    }

    /// いま表示中の写真の札を打ち始める。**打つ先の写真を覚える**。
    /// `isNew` はこの画面を開くために足したばかりの札（キャンセルで消す）
    private func startTyping(_ id: UUID, isNew: Bool = false) {
        guard shots.indices.contains(current) else { return }
        // 別の札を打っている最中に呼ばれたら（VoiceOver など）、前の札を先に確定する
        if typingId != nil { finishTyping() }
        captionFocused = false
        voteSelected = false
        // キーボードが出る前の枠で文字の大きさを決める（`photoShortSide`）
        typingCanvas = canvasSize
        typingShotId = shots[current].id
        typingSongSticker = overlays.wrappedValue.first { $0.id == id }.map { SongSticker.isSticker($0, of: song) } ?? false
        typingPlaceSticker = overlays.wrappedValue.first { $0.id == id }.map { PlaceSticker.isSticker($0, of: place.location) } ?? false
        typingOriginal = isNew ? nil : overlays.wrappedValue.first { $0.id == id }
        typingForAllShots = false
        showPlaceHint = false
        photoIgnoresKeyboard = true
        typingId = id
    }

    /// `story.probe` に出す、いまの状態（札 #499・UI テストのときだけ使う）。
    /// 形: `typing=0|1 dragging=0|1 capFocus=0|1 capShown=0|1 votePanel=0|1 sheet=0|1 loc="…" chip=0|1 fr=ox,oy,s,r ov=[kind@x,y,s,r:"文字";…]`
    private var storyProbeSnapshot: String {
        func f(_ v: Double) -> String { String(format: "%.3f", v) }
        let list = (shots.indices.contains(current) ? shots[current].overlays : []).map {
            "\($0.kind.rawValue)@\(f($0.x)),\(f($0.y)),\(f($0.size)),\(f($0.rotation)):\"\($0.text)\""
        }.joined(separator: ";")
        let fr = shots.indices.contains(current) ? shots[current].framing : .identity
        return "typing=\(typingId != nil ? 1 : 0) dragging=\(draggingOverlay ? 1 : 0) capFocus=\(captionFocused ? 1 : 0) "
            + "capShown=\(captionShown ? 1 : 0) votePanel=\(votePanelOpen ? 1 : 0) sheet=\(showStickerTray || showPlaceEditor ? 1 : 0) "
            + "loc=\"\(place.location)\" chip=\(place.location.isEmpty ? 0 : 1) "
            + "fr=\(f(fr.offsetX)),\(f(fr.offsetY)),\(f(fr.scale)),\(f(fr.rotation)) ov=[\(list)]"
    }

    /// 打ち終えた。**空なら置かない**（新しく足した札も、打ち直して消した札も）。
    /// 片付ける先は**打ち始めた写真**（表示中の写真ではない）。
    /// 札が残った（置いた）ら、端末で1回だけ「指で動かす · 2本指で回す」を出す（キャンセルでは出さない）
    private func finishTyping(showsHint: Bool = true) {
        // 打ち終えた時刻（UI テストのときだけ・札 #522。キーボードの `kb.*` と並べて見る）
        StoryComposeProbe.shared.note("typing.finish", "typing=\(typingId != nil)")
        if let id = typingId, let shotId = typingShotId,
           let i = shots.firstIndex(where: { $0.id == shotId }) {
            let before = shots[i].overlays.first { $0.id == id }
            shots[i].overlays = StoryTextEditing.finish(shots[i].overlays, id: id)
            let placed = shots[i].overlays.contains { $0.id == id }
            if showsHint, StoryTextEditing.shouldShowPlaceHint(placed: placed) {
                StoryTextEditing.markPlaceHintShown()
                showPlaceHint = true
            }
            if placed, typingForAllShots, offersAllShots { copyToOtherShots(id, from: i) }
            // 曲の札を空にして閉じた＝札を消した（ゴミ箱と同じ扱い）
            let removed = shots[i].overlays.contains { $0.id == id } ? nil : before
            if typingSongSticker, removed != nil,
               SongSticker.shouldDetach(removedSticker: true, remaining: shots.map(\.overlays), song: song) {
                applySong(nil)
            }
            // 撮影地の札を打ち直した＝撮影地の文字も合わせる。空にして閉じた＝札を消した（ゴミ箱と同じ扱い）
            if typingPlaceSticker { settlePlaceSticker(shot: i, id: id, removed: removed != nil) }
        }
        typingId = nil
        typingShotId = nil
        typingSongSticker = false
        typingPlaceSticker = false
        typingOriginal = nil
        typingForAllShots = false
    }

    /// 打つ画面に「すべてに入れる」を出すか
    private var offersAllShots: Bool {
        let typing = shots.first { $0.id == typingShotId }?.overlays.first { $0.id == typingId }
        return StoryTextEditing.offersAllShots(shotCount: shots.count, isNew: typingOriginal == nil, kind: typing?.kind)
    }

    /// 書いた文字をほかの写真にも入れる（写しは1枚ずつ別の札。動かす・消すのも1枚ずつ）
    private func copyToOtherShots(_ id: UUID, from source: Int) {
        guard let overlay = shots[source].overlays.first(where: { $0.id == id }) else { return }
        let from = StoryTextEditing.photoShortSide(canvas: typingCanvas, image: shots[source].imageSize)
        var full = false
        for i in shots.indices where i != source {
            guard shots[i].overlays.count < TextOverlay.maxCount else { full = true; continue }
            let to = StoryTextEditing.photoShortSide(canvas: typingCanvas, image: shots[i].imageSize)
            shots[i].overlays.append(StoryTextEditing.copy(overlay, fromShortSide: from, toShortSide: to))
        }
        if full { message = StoryTextEditing.copyFullMessage }
    }

    /// 打っている札への窓。**打ち始めた写真の中を id で引く**（表示中の写真が移っても同じ札）
    private func typingBinding(id: UUID) -> Binding<TextOverlay> {
        Binding(
            get: {
                shots.first { $0.id == typingShotId }?.overlays.first { $0.id == id } ?? TextOverlay(text: "")
            },
            set: { value in
                guard let s = shots.firstIndex(where: { $0.id == typingShotId }),
                      let o = shots[s].overlays.firstIndex(where: { $0.id == id }) else { return }
                shots[s].overlays[o] = value
            }
        )
    }

    /// 画面上の写真の短い辺（打つ画面の文字の大きさ・焼き込みと同じ基準）。
    /// 枠は**打ち始めた瞬間の枠**（キーボードが出る前・`typingCanvas`）
    private var photoShortSide: Double {
        let shot = shots.first { $0.id == typingShotId }
        return StoryTextEditing.photoShortSide(canvas: typingCanvas, image: shot?.imageSize)
    }

    /// 写真の枠の大きさ（いまの配置のまま）。**高い方を覚える形にはしない**——
    /// 高い方を覚えると、枠が一時的に高くなった値（以前の「文字と札」モードでフッターが消えたとき）に
    /// 張り付いて、打つ画面の文字が置いたあとより2割ほど大きく見えた（4ffb74f のレビュー）。キーボードの分は、打ち始めた瞬間の
    /// 枠を `typingCanvas` に写して避ける（キーボードは打ち始めた後に出る）
    private func rememberCanvas(_ size: CGSize) {
        // ひとことのキーボードで縮んだ枠は覚えない（そのまま「Aa」を押すと、縮んだ枠で大きさを決める）。
        // 投票の欄の間（足元が消えて伸びた枠・欄のキーボードで縮んだ枠）も覚えない——札を押すと
        // 欄が閉じて足元が戻るので、打つ画面の文字が置いたあとより2割大きく見えた（f38d404 のレビュー）
        guard !captionFocused && !votePanelOpen else { return }
        canvasSize = size
    }

    /// 表示中の写真の札を消す（ゴミ箱・VoiceOver の「消す」）。**付けた曲の最後の札なら曲も外す**
    /// （Instagram と同じ。札だけ消えて曲が黙って残ると、画面から曲が付いていると分からない）。
    /// 別の写真にも同じ曲の札があれば、曲はそちらで見えているので外さない
    private func deleteOverlay(_ id: UUID) {
        let removed = overlays.wrappedValue.first { $0.id == id }
        overlays.wrappedValue.removeAll { $0.id == id }
        let wasSticker = removed.map { SongSticker.isSticker($0, of: song) } ?? false
        if SongSticker.shouldDetach(removedSticker: wasSticker, remaining: shots.map(\.overlays), song: song) {
            applySong(nil)
        }
        let wasPlace = removed.map { PlaceSticker.isSticker($0, of: place.location) } ?? false
        if PlaceSticker.shouldDetach(removedSticker: wasPlace, remaining: shots.map(\.overlays), location: place.location) {
            place.location = ""
        }
    }

    // MARK: - 撮影地の札（札 #499）

    /// いま見ている1枚に付けた撮影地の札があるか（固定の札を出さない・`PlaceSticker`）
    ///
    /// **写真ごとに判定する**（見ている1枚）。見る画面は写真ごとに `locationOnPhoto` で固定の札を出し分けるので、
    /// 作る画面も同じ規則にそろえる（札の無い2枚目では、見る画面と同じく固定の撮影地の札が出る）
    private var placeOnPhoto: Bool {
        guard shots.indices.contains(current) else { return false }
        return PlaceSticker.isOnPhoto(shots[current].overlays, location: place.location)
    }

    /// 撮影地を決める・直す・外す。**写真の上の札も合わせる**——決めたらいま見ている1枚に動かせる札を置き、
    /// 直したら札の文字を差し替え（位置と大きさは残す）、外したら消す。`location`・`coords` は今までどおり送る
    private func setPlace(_ new: String) {
        let old = place.location
        place.location = new
        reconcilePlaceSticker(from: old)
    }

    /// `place.location` が `old` から替わったあとの札の置き換え。前の札が無ければ（初めて決めた・自分で消していた）
    /// いまの1枚に置く。札が上限なら置かない（固定の札が出る）
    private func reconcilePlaceSticker(from old: String) {
        let new = place.location
        var found = false
        for i in shots.indices {
            let result = PlaceSticker.retext(shots[i].overlays, from: old, to: new)
            shots[i].overlays = result.overlays
            found = found || result.found
        }
        guard !found, shots.indices.contains(current),
              shots[current].overlays.count < TextOverlay.maxCount,
              let sticker = PlaceSticker.make(for: new, avoiding: shots[current].overlays) else { return }
        shots[current].overlays.append(sticker)
    }

    /// 撮影地の札を打ち終えた。残ったなら文字を整えて撮影地の文字に写し、消えたなら（ほかの写真にも無ければ）撮影地を外す
    private func settlePlaceSticker(shot i: Int, id: UUID, removed: Bool) {
        if removed {
            if PlaceSticker.shouldDetach(removedSticker: true, remaining: shots.map(\.overlays), location: place.location) {
                place.location = ""
            }
            return
        }
        guard let o = shots[i].overlays.firstIndex(where: { $0.id == id }) else { return }
        let text = shots[i].overlays[o].text.trimmingCharacters(in: .whitespacesAndNewlines)
        shots[i].overlays[o].text = text
        place.location = text
    }

    /// 曲の札の形を次へ（A→B→…→F→A）。選んだ形は端末に覚え、次のストーリーで最初に出す
    private func cycleSongSticker(_ id: UUID) {
        guard let song, let i = overlays.wrappedValue.firstIndex(where: { $0.id == id }) else { return }
        let next = SongSticker.cycled(overlays.wrappedValue[i], song: song, image: previewSize, band: songStickerBand)
        overlays.wrappedValue[i] = next
        if let style = next.songStyle { SongStickerStyle.remember(style) }
    }

    /// 写真の上の札がシート・カメラ・写真選びで覆われているか（曲の札の動きを止める・2026-10-28 のレビュー）
    /// 打つ画面・投票の欄・撮影地の入力・下書きや送れなかったときの問い・閉じる前の確認も覆いに数える
    /// （2026-10-28 のレビュー。札の上に出る物は全部）
    private var songStickersCovered: Bool {
        showAudience || showStickerTray || showSongPicker || showSongStart || showCamera || showLibrary
            || typingId != nil || votePanelOpen || showPlaceEditor || showRestoreAuto || showRestore
            || showPendingFailure || showLeaveConfirm || showDrafts || showSaveChoice || trimmingShotId != nil
    }

    /// 付けた曲を流さない覆い（シート・カメラ・写真選び）。曲の札の動きを止める `songStickersCovered` の
    /// うち、**別の画面が上に出るものだけ**（2026-10-29 判断・`StoryComposerSong` の注記）。
    /// 下書きの一覧（`showDrafts`・#400）も別の画面なので数える（2026-10-29 統合の見直し）
    private var songAudioCovered: Bool {
        showAudience || showStickerTray || showSongPicker || showSongStart || showCamera || showLibrary
            || showDrafts || trimmingShotId != nil
    }

    /// 付けた曲の鳴らす中身（鳴らせない曲なら nil）
    private var songCue: StoryComposerSong.Cue? {
        StoryComposerSong.cue(song: song, durationSec: durationSec)
    }

    /// 画面の中で曲を止めておく間（覆い・写真を全部外して写真選びの段に戻った間）。写真が入ったら続きから
    private var songHeldOnScreen: Bool { songAudioCovered || shots.isEmpty }

    /// 付けた曲を、いまの状態に合わせて鳴らす・止める（`StoryComposerSong.action`）
    private func syncSong(foreground: Bool? = nil) {
        let player = MusicPreviewPlayer.shared
        let held = songHeldOnScreen || !(foreground ?? (scenePhase == .active))
        switch StoryComposerSong.action(cue: songCue, played: songOwner.played, owns: songOwner.owns,
                                        paused: player.isPaused, held: held) {
        case .none: break
        case .play(let cue): songOwner.play(cue)
        case .pause: player.pause()
        case .resume: player.resume()
        case .stop: songOwner.stop()
        }
    }

    /// 前の版のひとことの欄の上下の端（写真の割合）。曲の札を欄に重ねずに置く（`SongSticker.placedY`）。
    /// 欄の高さは実際に測った値（`captionHeight`）。測れていなければ既定の帯。
    /// **欄が出ていなければ nil**（避けずに真ん中へ置く・欄が出たら `clearSongStickersOfCaption` で外へ）
    private var songStickerBand: ClosedRange<Double>? {
        guard captionAreaShown else { return nil }
        return SongSticker.captionBand(height: Double(captionHeight), canvas: canvasSize, image: previewSize)
    }

    /// 付けた曲とジャケット（作る画面の札と焼き込みが同じ絵を使う）
    private var songArt: SongStickerPainter.Art? {
        song.map { SongStickerPainter.Art(song: $0, loaded: songArtwork) }
    }

    /// 曲を付ける・変える・外す。**写真の上の曲の札も合わせる**——付けたら
    /// いま見ている1枚に動かせる札を置き、変えたら札の文字を差し替え、外したら消す。
    /// 曲は全部の写真に共通なので、差し替えと削除は全部の写真で行う
    private func applySong(_ new: Photo.Song?) {
        let old = song
        song = new
        var found = false
        for i in shots.indices {
            let result = SongSticker.retext(shots[i].overlays, from: old, to: new)
            shots[i].overlays = result.overlays
            found = found || result.found
        }
        // 前の札が無ければ（初めて付けた・自分で消していた）いまの1枚に置く。
        // 札が上限なら置かない（曲は投稿の項目として送られ、閲覧画面の ♪ に出る）
        guard !found, let new, let sticker = SongSticker.make(for: new, style: SongStickerStyle.remembered(),
                                                                  image: previewSize, band: songStickerBand),
              shots.indices.contains(current) else { return }
        guard shots[current].overlays.count < TextOverlay.maxCount else {
            return
        }
        shots[current].overlays.append(sticker)
    }

    /// トレイで選んだものを置く（`StickerTray`）。**撮影地・タグ・曲は置いたらすぐ打つ画面へ**
    /// （空のまま打つ画面を閉じれば置かない）。時刻、日付、光の札、スタンプはそのまま置く
    private func place(_ pick: StickerTray.Pick) {
        guard shots.indices.contains(current) else { return }
        switch pick {
        case .vote:
            // 写真1枚に1つ。置いてあれば選び直すだけ
            if vote.wrappedValue == nil { vote.wrappedValue = .new() }
            voteSelected = true
        case .stamp(let emoji):
            guard overlays.wrappedValue.count < TextOverlay.maxCount else { return }
            // 文字より大きく、真ん中に（どこに置いたか分かるように）
            overlays.wrappedValue.append(TextOverlay(text: emoji, x: 0.5, y: 0.5, size: TextOverlay.stampSize,
                                                     kind: .stamp))
            voteSelected = false
        case .light(let light):
            guard overlays.wrappedValue.count < TextOverlay.maxCount else { return }
            // 時刻、日付の札と同じ所と形（真ん中より少し下、ゴシックの帯）。文字は直させない（`Kind.isEditable`）
            overlays.wrappedValue.append(TextOverlay(text: light.text, x: 0.5, y: 0.6, kind: .light, face: .gothic))
            voteSelected = false
        case .kind(let kind):
            guard overlays.wrappedValue.count < TextOverlay.maxCount else { return }
            // 曲を付けてあれば、その曲の札（「追加」の「曲」と同じ札・打たなくてよい）
            if kind == .song, let song, let sticker = SongSticker.make(for: song, style: SongStickerStyle.remembered(),
                                                                                      image: previewSize,
                                                                                      band: songStickerBand) {
                // 同じ写真に付けた曲の札が既にあれば置かない（「追加」の「曲」と同じく1枚）
                if !SongSticker.retext(overlays.wrappedValue, from: song, to: song).found {
                    overlays.wrappedValue.append(sticker)
                }
                voteSelected = false
                return
            }
            // 札（撮影地・曲など）は真ん中より少し下・ゴシックの帯（文字の札と重なりにくい）
            let overlay = TextOverlay(text: kind.initialText(), x: 0.5, y: 0.6, kind: kind, face: .gothic)
            overlays.wrappedValue.append(overlay)
            voteSelected = false
            if kind.isEditable { startTyping(overlay.id, isNew: true) }
        }
    }

    // MARK: - 共通

    /// 写真選びで選ばれたぶんを、選んだ順に足す（`StoryPickLoader`）
    private func load(_ items: [PhotosPickerItem]) async {
        let finished = await loadPicks(items, from: .init(
            isVideo: { StoryVideoPipeline.isVideo($0) },
            readPhoto: { item, _ in try await item.loadTransferable(type: Data.self) },
            importVideo: { try await StoryVideoPipeline.importClip(from: $0) }))
        // 1枚も読めないうちにやめたら、埋め込みの写真選びの印も外す（投稿と同じ。選び直せる）
        if !finished, shots.isEmpty { librarySelection = [] }
        // **選び終えたら空にする。** 残すと、次に同じ写真を選んでも
        // `onChange` が動かない（同じ値なので知らせが来ない）
        pickerItems = []
    }

    /// 一覧（`LibraryGrid`）で選んだマスを順に足す（札 #627）。写真選び（`load`）と同じ道。読んでいるマスに丸を出す
    /// `readPhoto` は今日の写真の束だけ替える（画面写真の試験の見本の絵も読める `DevelopPhotos.imageData`）
    /// - Returns: 最後まで読んだか（途中でやめたら false）
    @discardableResult
    private func loadLibraryItems(_ items: [StoryLibraryRules.Item],
                                  readPhoto: @escaping @Sendable (String, @escaping @Sendable () -> Void) async -> Data?
                                      = { await PhotoLibrary.imageData(for: $0, onDownload: $1) }) async -> Bool {
        let finished = await loadPicks(items, from: .init(
            isVideo: { $0.isVideo },
            readPhoto: { await readPhoto($0.id, $1) },
            importVideo: { try await StoryVideoPipeline.importAsset(id: $0.id) },
            willRead: { loadingAssetId = $0.id }))
        loadingAssetId = nil
        return finished
    }

    private func loadPicks<Item: Sendable>(_ items: [Item], from source: StoryPickLoader.Source<Item>) async -> Bool {
        // 前の知らせ（読み込めなかった、やめた）は、選び直したら下ろす
        if !items.isEmpty { message = nil }
        let outcome = await picks.load(items, from: source) { loaded in
            switch loaded {
            case .photo(let prepared): add(prepared)
            case .video(let imported, let poster): add(imported, poster: poster)
            }
        }
        if let text = outcome.message(hasShots: !shots.isEmpty) { message = text }
        return !outcome.stopped
    }

    /// カメラで撮った1枚。**写真を選ぶ段で印を付けていた写真があれば、先にそれを読み込む**
    /// （「次へ」と同じ `load`）。撮った1枚は最後。以前は印を付けた写真が黙って消えた
    ///
    /// **JPEG にするのは画面の処理の外で**（`CameraCapture` の注記）。その間は読み込み中に数える
    /// （「次へ」・投稿を押させない）
    private func acceptFromCamera(_ capture: CameraCapture) {
        let pending = StorySimpleRules.picksToLoadBeforeCamera(librarySelection, hasShots: !shots.isEmpty)
        preparingCaptures += 1
        Task {
            defer { preparingCaptures -= 1 }
            await load(pending)
            // 読み込めなかった断り（`load` の知らせ）は、撮った1枚が入っても消さない
            // （先に読むものが無かった回は、前の知らせを持ち越さない——以前と同じ）
            let note = pending.isEmpty ? nil : message
            guard let data = await Task.detached(priority: .userInitiated, operation: { capture.jpegData() }).value else {
                message = L("写真を読み込めませんでした", "Couldn't load the photo")
                return
            }
            await accept(data, capture: capture)
            if message == nil { message = note }
        }
    }

    /// 1枚受け取る。**足す**（選び直しではない）。
    ///
    /// 文字は写真ごとに持つので、足した写真には何も付いていない状態で
    /// 始まる——前の写真の文字が別の絵に残ると、置いた場所の意味が変わる。
    /// 取り込んだ動画の一時ファイルを消す(持ち主の控えからも外す)
    private func discard(_ clip: StoryVideoClip?) {
        guard let clip else { return }
        videoTemp.forget(clip.url)
        StoryVideoPipeline.discard(clip)
    }

    /// 並びの全部の動画の一時ファイルを消す(閉じる)
    private func discardAllVideos() {
        for shot in shots { discard(shot.video) }
    }

    private func accept(_ data: Data, capture: CameraCapture? = nil, sharedPhotoId: String? = nil) async {
        // **縮小・EXIF の書き直しは画面の処理の外で**（1枚に数百ミリ秒かかり、選んだ枚数ぶん画面が止まっていた）
        switch await picks.prepared(data, isCapture: true) {
        case .success(let prepared):
            // 標準のカメラの1枚には撮影情報が残らないので、撮った時刻を付け直す（投稿と同じ。光の札と撮影地の候補が使う）
            add(capture.map { ImagePreparer.applyingCaptureInfo(prepared, metadata: $0.metadata, capturedAt: $0.capturedAt) }
                    ?? prepared, sharedPhotoId: sharedPhotoId)
        case .failure(let failure): message = failure.message ?? L("写真を読み込めませんでした", "Couldn't load the photo")
        }
    }

    /// 整えた1枚を並びの後ろに足す
    private func add(_ prepared: ImagePreparer.Prepared, sharedPhotoId: String? = nil) {
        guard hasRoom() else { return }
        append(StoryShot(prepared: prepared, image: UIImage(data: prepared.data), sharedPhotoId: sharedPhotoId))
    }

    /// 上限（枚数）を超えるなら、そう知らせて false
    private func hasRoom() -> Bool {
        guard shots.count >= StoryQueue.maxShots else { return true }
        message = L("一度に投稿できるのは\(StoryQueue.maxShots)枚までです",
                    "You can post up to \(StoryQueue.maxShots) at once")
        return false
    }

    private func append(_ shot: StoryShot) {
        shots.append(shot)
        startThumb(for: shot)
        // 足したらそれを編集する（選んだ直後に文字を置ける）。
        // **打っている間も移らない**（打つ先は `typingShotId` で引くが、見えている写真と打っている
        // 写真が違うと、完了した後に別の写真が出て驚く）
        // 投票の欄を打っている間も移らない（移ると欄が閉じてキーボードも消えた）
        // 札とスタンプのトレイ（閉じてから置く `pendingPick` の間も）・曲を選ぶシートを開いている間も
        // 移らない（選んだ札や曲の札が、開いたときの写真でなく届いた写真に置かれた）
        if typingId == nil && !votePanelOpen && !showStickerTray && pendingPick == nil && !showSongPicker
            && trimmingShotId == nil {
            current = shots.count - 1
        }
        message = nil
    }

    /// 動画を1本足す（札 #500）。`poster` は写真と同じ道で整えた表紙の1コマで、動画の本体は `StoryShot.video` に持つ。
    /// 上限（枚数）を超えたら一時ファイルを片づける
    private func add(_ imported: StoryVideoPipeline.Imported, poster: ImagePreparer.Prepared) {
        guard hasRoom() else {
            discard(imported.clip)
            return
        }
        let shot = StoryShot(prepared: poster, image: UIImage(data: poster.data), video: imported.clip)
        videoTemp.add(imported.clip.url)
        append(shot)
        // 60 秒を超える動画は先頭の 60 秒を選んである。**切り取りの画面をすぐ開いて**範囲を選ばせる
        // （2026-11-09・以前は断っていた）。何本か同時に入れたときは先の1本だけ開き、残りは知らせで言う
        if imported.clip.durationSec > StoryVideoRules.maxSeconds + 0.5 {
            if trimmingShotId == nil, typingId == nil, !votePanelOpen, !showStickerTray, pendingPick == nil,
               !showSongPicker, !showCamera {
                trimmingShotId = shot.id
            }
            message = L("60秒を超える動画は、最初の60秒を使います。「編集」の「動画を切り取る」で範囲を選べます",
                        "Videos over 60 seconds use their first 60 seconds. Choose a different part in Edit > Trim video")
        }
    }

    /// カメラで撮った動画（`CameraPicker` が写した一時ファイル。写せなかったら nil）。写真と同じく読み込み中に数える
    private func acceptRecordedVideo(_ url: URL?) {
        // 写真と同じく、写真を選ぶ段で印を付けていた写真を先に読む（`acceptFromCamera`）
        let pending = StorySimpleRules.picksToLoadBeforeCamera(librarySelection, hasShots: !shots.isEmpty)
        preparingCaptures += 1
        Task {
            defer { preparingCaptures -= 1 }
            await load(pending)
            do {
                guard let url else { throw StoryVideoRules.Problem.importFailed }
                let imported = try await StoryVideoPipeline.importRecorded(at: url)
                guard case .success(let poster) = await picks.prepared(imported.posterJPEG, isCapture: true) else {
                    discard(imported.clip)
                    message = StoryVideoRules.Problem.importFailed.message
                    return
                }
                add(imported, poster: poster)
                if message == nil, StoryCaptureView.recordsWithoutSound { message = StoryVideoRules.silentNote }
            } catch {
                message = ((error as? StoryVideoRules.Problem) ?? .importFailed).message
            }
        }
    }

    /// 左下の並び（板 24。44×56・選んでいる1枚は白の輪・他は薄く、最後に「＋」）。
    /// **順番がそのまま出る順**。長押しで前後へ移す・外す
    private var mediaStrip: some View {
        HStack(spacing: 8) {
            ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                Button {
                    current = index
                } label: {
                    thumb(shot, index: index)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    // 並べ替え（出る順を変える）。端では出さない（押しても動かない項目を置かない）
                    if index > 0 {
                        Button { move(from: index, to: index - 1) } label: {
                            Label(L("前へ移す", "Move earlier"), systemImage: "arrow.left")
                        }
                    }
                    if index < shots.count - 1 {
                        Button { move(from: index, to: index + 1) } label: {
                            Label(L("後ろへ移す", "Move later"), systemImage: "arrow.right")
                        }
                    }
                    Button(role: .destructive) { remove(at: index) } label: {
                        Label(L("この写真を外す", "Remove this photo"), systemImage: "trash")
                    }
                    // 読み込み中は外さない（全部外れて写真を選ぶ段へ戻り、届いた写真でまた仕上げる段へ、と行き来する）
                    .disabled(!StorySimpleRules.canRemoveShot(loading: loadingPicks > 0))
                }
                // 読み上げからも移す・外す（長押しのメニューは見つけにくい）
                .accessibilityAction(named: L("前へ移す", "Move earlier")) { move(from: index, to: index - 1) }
                .accessibilityAction(named: L("後ろへ移す", "Move later")) { move(from: index, to: index + 1) }
                .accessibilityAction(named: L("この写真を外す", "Remove this photo")) { remove(at: index) }
            }
            if shots.count < StoryQueue.maxShots {
                // 投稿の「追加」（`UploadView.addTile`）と同じ言葉と並び（2026-12-12）
                Menu {
                    if CameraPicker.isAvailable {
                        Button { showCamera = true } label: {
                            Label(L("写真を撮る", "Take a photo"), systemImage: "camera")
                        }
                    }
                    Button { showLibrary = true } label: {
                        Label(L("ライブラリから選ぶ", "Choose from library"), systemImage: "photo.on.rectangle")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.callout)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 56)
                        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
                .accessibilityLabel(L("写真を追加", "Add a photo"))
                // 読み込み中は足さない（投稿・下書き保存と同じ条件）。2本の読み込みが混ざって並び、
                // 10枚を超えた分が落ちた
                .disabled(loadingPicks > 0)
                .accessibilityValue(loadingPicks > 0 ? L("写真を読み込んでいます", "Loading photos") : "")
                .opacity(loadingPicks > 0 ? 0.4 : 1)
            }
        }
    }

    /// 下の並びの小さな絵を画面の処理の外で作って入れる（投稿の帯と同じ `StripThumb`）。
    /// 並べ替え・消したあとでも id で引くので、別の写真に入らない
    private func startThumb(for shot: StoryShot) {
        let id = shot.id
        let prepared = shot.prepared
        Task {
            guard let image = await StripThumb.image(for: prepared),
                  let i = shots.firstIndex(where: { $0.id == id }) else { return }
            shots[i].thumb = Image(uiImage: image)
        }
    }

    private func thumb(_ shot: StoryShot, index: Int) -> some View {
        let isCurrent = index == current
        return Group {
            if let thumb = shot.thumb {
                Color.clear.overlay { thumb.resizable().aspectRatio(contentMode: .fill) }
            } else {
                Color.gray.opacity(0.3)
            }
        }
        .frame(width: 44, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.white, lineWidth: isCurrent ? 2 : 0))
        .opacity(isCurrent ? 1 : 0.7)
        // 動画の1本は再生の印（札 #500）
        .overlay(alignment: .bottomLeading) {
            if shot.video != nil {
                Image(systemName: "play.fill")
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .padding(4)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(shot.video != nil ? L("\(index + 1)枚目（動画）", "Item \(index + 1) (video)")
                                              : L("\(index + 1)枚目", "Photo \(index + 1)"))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// 1枚を前後へ移す。**編集している写真を追いかける**（`StoryQueue.currentAfterMoving`）。
    /// 範囲の外へは移さない（読み上げの操作は端でも呼べる）
    private func move(from: Int, to: Int) {
        guard shots.indices.contains(from), shots.indices.contains(to), from != to else { return }
        let shot = shots.remove(at: from)
        shots.insert(shot, at: to)
        current = StoryQueue.currentAfterMoving(from: from, to: to, current: current)
    }

    /// 1枚外す。**編集中の位置がずれないように直す**
    /// ——直さないと、外した瞬間に別の写真の文字を触ることになる
    private func remove(at index: Int) {
        guard shots.indices.contains(index),
              StorySimpleRules.canRemoveShot(loading: loadingPicks > 0) else { return }
        discard(shots[index].video)
        shots.remove(at: index)
        current = StoryQueue.currentAfterRemoving(index, current: current, count: shots.count)
    }

    /// 閉じる確認の中身（`unsavedCloseGuard`）
    private var leaveDialog: LeaveDialog {
        Self.leaveDialog(canSaveDraft: canSaveDraft, loading: loadingPicks > 0,
                         restored: restoredContent != nil, openedDraft: openedSavedDraft,
                         full: DraftLibrary.isFull(count: draftCount), megabytes: draftMegabytes,
                         draftCount: draftCount, hasVideo: hasVideoShot)
    }

    /// 閉じる確認の題・「下書きに保存」を出すか・説明
    struct LeaveDialog: Equatable {
        let title: String
        let canSave: Bool
        let message: String
        /// 保存の手の名前（新しいストーリーは「下書きに保存」、下書きから開いた回は「この下書きを更新」）
        var saveTitle: String = L("下書きに保存", "Save draft")
        /// 2つ目の手（「別の下書きとして保存」・「下書きを整理する」）
        var secondary: Secondary? = nil
        /// 残さずに閉じる手の名前
        var discardTitle: String = L("保存せずに閉じる", "Close without saving")

        enum Secondary: Equatable {
            case saveAsNew, tidy

            var title: String {
                switch self {
                case .saveAsNew: return DraftsText.saveAsNew
                case .tidy: return DraftsText.tidy
                }
            }
        }
    }

    /// 閉じる確認の中身を決める。
    ///
    /// 🔴 **2026-10-07 判断: 写真の読み込み中は「下書きに保存」を出さない。** 上の段（前は右上の「…」）の
    /// 下書き保存は読み込み中は押せないのに、閉じる確認からは通り、読み込み中の写真を
    /// 落とした下書きを書いて閉じていた。待てば読み込みは終わる（上限は
    /// `StorySimpleRules.pickLoadTimeout`）ので、「キャンセル」して待ってもらう
    ///
    /// 2026-10-29（#400「下書きを複数持つ」）: **下書きから開いた回**（`openedDraft`）は「この下書きを更新」（先頭・既定）
    /// ／「別の下書きとして保存」（いっぱいなら出さない）／「変更を残さずに閉じる」。**新しいストーリーで
    /// いっぱい**（`full`）なら保存を出さず「下書きを整理する」へ——黙って古いものを消して保存しない
    nonisolated static func leaveDialog(canSaveDraft: Bool, loading: Bool, restored: Bool,
                                        openedDraft: Bool = false, full: Bool = false, megabytes: Int = 0,
                                        draftCount: Int? = nil, hasVideo: Bool = false) -> LeaveDialog {
        // 動画が入っていると下書きに残せない(札 #500)。「前の下書きはそのまま残ります」とは言わない
        // (その言い分は、残せる下書きが別にあるときのもの)
        if hasVideo {
            return LeaveDialog(
                title: L("閉じますか？", "Close?"), canSave: false,
                message: L("動画が入っていると下書きに残せません。閉じると、選んだ写真、動画と書いた文字は消えます。",
                           "A draft can't include a video. If you close now, the photos, videos and text you added will be lost."))
        }
        guard canSaveDraft else {
            return LeaveDialog(
                title: L("閉じますか？", "Close?"), canSave: false,
                message: L("選んだ写真と書いた文字は消えます。前の下書きはそのまま残ります。",
                           "The photos and text you added will be lost. Your earlier draft stays."))
        }
        guard !loading else {
            return LeaveDialog(
                title: L("閉じますか？", "Close?"), canSave: false,
                message: L("写真を読み込んでいる間は、下書きに保存できません。閉じると、選んだ写真と書いた文字は消えます。",
                           "You can't save a draft while photos are loading. If you close now, the photos and text you added will be lost."))
        }
        if openedDraft {
            return LeaveDialog(title: DraftsText.updateTitle, canSave: true, message: DraftsText.updateMessage,
                               saveTitle: DraftsText.update, secondary: full ? nil : .saveAsNew,
                               discardTitle: DraftsText.closeWithoutChanges)
        }
        if full {
            return LeaveDialog(title: DraftsText.fullTitle, canSave: false,
                               message: DraftsText.fullMessage(megabytes: megabytes), secondary: .tidy)
        }
        let days = Int(DraftLibrary.storyLifetime / 86_400)
        let lifetime = L("ストーリーの下書きは\(days)日で消えます。", " Story drafts last \(days) days.")
        return LeaveDialog(
            title: L("下書きに保存しますか？", "Save as a draft?"), canSave: true,
            message: restored
                ? L("閉じると、下書きを開いてからの変更は消えます（前の下書きは残ります）。",
                    "If you close now, your changes since opening the draft will be lost. The draft itself stays.")
                : L("閉じると、選んだ写真と書いた文字は消えます。下書きはこの端末にだけ残ります",
                    "If you close now, the photos and text you added will be lost. Drafts stay on this device only")
                    + (draftCount.map(DraftsText.countNote) ?? "") + L("。", ".") + lifetime)
    }

    /// 下書きに保存できないときの一言（`saveDraft`）。保存できるなら nil。
    /// **動画が入っていたら書かない**（札 #500・下書きは写真の中身だけを書くので、残すと動画が表紙の写真に化ける）。
    /// 上の段のボタンも動画なら呼ばないが、呼び元の分岐1か所だけに任せない（2026-12-21 のレビュー）
    nonisolated static func draftSaveBlockedNote(loading: Bool, hasVideo: Bool) -> String? {
        if hasVideo { return StoryComposeRail.videoDraftNote }
        return loading ? L("写真の読み込み中は下書きに保存できません。読み込み終わってからお試しください",
                           "You can't save a draft while photos are loading. Try again when they finish.")
                       : nil
    }

    /// 下書きにする。**焼き込む前の文字のまま残す**
    /// ——焼いてしまうと位置も色も直せなくなる（投稿と同じ片道になる）。
    /// **並べた写真を全部残す。** 以前は表示中の1枚だけを渡していて、
    /// 3枚並べて保存しても開き直すと1枚になっていた
    private func saveDraft(asNew: Bool = false) {
        guard !shots.isEmpty else { return }
        // 動画が入っている・読み込み中は書かない。**いっぱいの確かめより先に見る**（動画の回に「いっぱいです」と
        // 別の理由を出さない）。読み込み中は書かない（閉じる確認・上の段の「下書きに保存」の両方で止めているが、確認を出した後に
        // 読み込みが始まった回の念のため）。書かずに閉じもしないが、**黙って戻らない**——
        // 押した人には何も起きないように見える。理由を知らせに出す
        if let blocked = Self.draftSaveBlockedNote(loading: loadingPicks > 0, hasVideo: hasVideoShot) {
            message = blocked
            return
        }
        // 🔴 **新しい下書きは、いっぱいなら書かない**（黙って古いものを消して保存しない・#400）。
        // 閉じる確認は「下書きを整理する」を出す。上の段の「下書きに保存」からはここで理由を言う
        let creates = asNew || !openedSavedDraft
        if creates && DraftLibrary.isFull(count: draftCount) {
            message = DraftsText.fullMessage(megabytes: draftMegabytes)
            return
        }
        // 「別の下書きとして保存」は新しい1件に書く（開いていた下書きはそのまま残す）
        let previousEntry = drafts.entryId
        let updating = openedSavedDraft && !asNew
        if asNew { drafts.select(entry: UUID().uuidString) }
        let ok = write(to: drafts)
        if !ok, asNew, let previousEntry { drafts.select(entry: previousEntry) }
        // **書けなかったことを黙らない。** 「保存しました」とだけ出して
        // 実際は消えている、が いちばん困る
        message = ok
            ? (updating ? DraftsText.updatedToast : asNew ? DraftsText.savedAsNewToast
                : L("下書きに保存しました（この端末にだけ残ります）", "Saved as a draft on this device"))
            : L("下書きを保存できませんでした（端末の空き容量を確かめてください）",
                "Couldn't save the draft — check your device's free space")
        if ok {
            draftLibrary.noteChanged()
            // 画面は閉じるので、保存できたことは下の知らせで言う
            if let message { toasts.show(message) }
            // 下書きにしたので、待っている投稿は出さない（同じものが下書きと投稿の両方に残る）
            stopWaitingToPost()
            // 本人の下書きに移したので、黙って残した書きかけは要らない
            clearAutoDraft()
            dismiss()
        }
    }

    /// いま見ている1本が動画ならその動画（札 #500）
    private var currentClip: StoryVideoClip? {
        shots.indices.contains(current) ? shots[current].video : nil
    }

    /// 動画の長さの札（写真の上なので白・黒 45% の丸い札。撮影地の札 `photoChip` と同じ寸法）。
    /// **押すと切り取りの画面が開く**（2026-11-09）。長さは切ったあとの長さ。見た目は 30 のまま、当たりは 44
    private func videoBadge(_ clip: StoryVideoClip) -> some View {
        Button { openTrim() } label: {
            HStack(spacing: 6) {
                Image(systemName: "scissors").font(JPFont.footnote)
                Text(clip.durationLabel).font(JPFont.footnote)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, JPSpace.s)
            .frame(minHeight: Self.chipHeight)
            .background(Color.black.opacity(Self.chipFill), in: Capsule())
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("動画 \(clip.durationLabel)", "Video \(clip.durationLabel)"))
        .accessibilityHint(L("押すと動画を切り取ります", "Opens trim"))
        .accessibilityIdentifier("story.videoBadge")
    }

    // MARK: - 動画の切り取り（2026-11-09）

    private var trimSheetShown: Binding<Bool> {
        Binding(get: { trimmingShotId != nil },
                set: { shown in if !shown { trimmingShotId = nil } })
    }

    /// 見ている動画の切り取りを開く
    private func openTrim() {
        guard shots.indices.contains(current), shots[current].video != nil, !isExportingVideo else { return }
        trimmingShotId = shots[current].id
    }

    @ViewBuilder
    private var trimSheet: some View {
        if let id = trimmingShotId, let clip = shots.first(where: { $0.id == id })?.video {
            // 2026-11-12（設計の案 02）: 何枚目か（「1 / 2」）と、開けなかったときの「別の動画を選ぶ」
            // （閉じたら開けなかった1本を外し、写真選びを開く）
            let index = shots.firstIndex(where: { $0.id == id }) ?? 0
            NavigationStack {
                StoryVideoTrimSheet(clip: clip,
                                    positionLabel: StoryVideoTrimSheet.positionLabel(index: index, count: shots.count),
                                    onPickAnother: {
                                        unopenableShotId = id
                                        libraryAfterTrim = true
                                    }) { trim in
                    applyTrim(trim, to: id)
                }
            }
        }
    }

    /// 選んだ範囲を動画に入れる。**書き出しは送るときに、この範囲だけを切る**（`StoryVideoPipeline.export`）。
    /// 作る画面の絵（表紙の1コマ）は新しい始点から取り直す
    private func applyTrim(_ trim: StoryVideoTrim, to id: UUID) {
        guard let index = shots.firstIndex(where: { $0.id == id }), var clip = shots[index].video,
              clip.trim != trim else { return }
        clip.trim = trim
        shots[index].video = clip
        let updated = clip
        Task { await refreshPoster(for: id, clip: updated) }
    }

    private func refreshPoster(for id: UUID, clip: StoryVideoClip) async {
        // 先頭の黒い1コマを避ける（取り込みと同じ 0.2 秒・短ければ半分）
        let at = clip.trim.start + min(0.2, clip.trim.length / 2)
        guard let jpeg = await StoryVideoPipeline.poster(of: clip, at: at) else { return }
        guard let prepared = try? await Task.detached(priority: .userInitiated, operation: {
            try ImagePreparer.prepare(data: jpeg, fileName: "story")
        }).value else { return }
        // 取り直している間に外した・もう一度切ったなら入れない
        guard let index = shots.firstIndex(where: { $0.id == id }), shots[index].video?.trim == clip.trim else { return }
        shots[index].prepared = prepared
        shots[index].preview = UIImage(data: prepared.data).map { Image(uiImage: $0) }
        startThumb(for: shots[index])
        // 表紙が替わったので、フィルターをかけた絵と帯の見本も作り直す（段 2b）
        if filterSwatchesShotId == id { filterSwatchesShotId = nil }
        if !shots[index].filter.isNone { renderFilteredPreview(shot: id) }
    }

    // MARK: - 描画（2026-11-09）

    /// 描いている間の上の左: 取り消し・やり直し（ガラスの丸・44）。描いた線が無い・取り消した線が無いときは押せない
    private var drawHistoryButtons: some View {
        let drawing = shots.indices.contains(current) ? shots[current].drawing : StoryDrawing.empty
        return HStack(spacing: 8) {
            Button { undoDrawing() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .jpGlass(in: Circle())
                    .opacity(drawing.canUndo ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!drawing.canUndo)
            .accessibilityLabel(L("取り消す", "Undo"))
            .accessibilityIdentifier("story.draw.undo")
            Button { redoDrawing() } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .jpGlass(in: Circle())
                    .opacity(drawing.canRedo ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!drawing.canRedo)
            .accessibilityLabel(L("やり直す", "Redo"))
            .accessibilityIdentifier("story.draw.redo")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: drawHistoryTick)
    }

    private func openDraw() {
        guard shots.indices.contains(current), typingId == nil, !isExportingVideo else { return }
        captionFocused = false
        voteSelected = false
        filterPanelOpen = false
        drawMode = true
    }

    /// 描き終えた1本を、見ている写真の描画に足す（上限なら足さず知らせる）
    private func commitStroke(_ stroke: StoryStroke) {
        guard shots.indices.contains(current) else { return }
        let others = otherDrawingTotals
        // 並び全体の上限（下書きの大きさ・`StoryDrawing.maxSequencePoints`）も守る
        guard shots[current].drawing.canStartStroke(others: others),
              shots[current].drawing.remainingPoints(forStrokeWith: stroke.points.count, others: others) >= 0,
              others.points + shots[current].drawing.totalPoints + stroke.points.count <= StoryDrawing.maxSequencePoints
        else { drawLimitReached(); return }
        if !shots[current].drawing.add(stroke) { drawLimitReached() }
    }

    /// 見ている写真以外の本数・点の数（並び全体の上限に数える）
    private var otherDrawingTotals: (strokes: Int, points: Int) {
        var strokes = 0, points = 0
        for (index, shot) in shots.enumerated() where index != current {
            strokes += shot.drawing.strokes.count
            points += shot.drawing.totalPoints
        }
        return (strokes, points)
    }

    private func drawLimitReached() {
        message = L("これ以上は描けません。取り消すか、消しゴムで消してください",
                    "No more room to draw. Undo, or erase part of the drawing")
    }

    private func undoDrawing() {
        guard shots.indices.contains(current), shots[current].drawing.canUndo else { return }
        shots[current].drawing.undo()
        drawHistoryTick += 1
    }

    private func redoDrawing() {
        guard shots.indices.contains(current), shots[current].drawing.canRedo else { return }
        shots[current].drawing.redo()
        drawHistoryTick += 1
    }

    // MARK: - フィルター（2026-11-09・段 2a は写真）

    /// 作る画面の絵を描く大きさ（長い辺・画素）。画面の幅 × 3 に足りる
    private static let filterPreviewPixels = 1440

    /// 見ている写真の「フィルター」の選び（写真ごと）。**書き換えたら絵を描き直す**
    private var filterBinding: Binding<StoryFilterChoice> {
        Binding(get: { shots.indices.contains(current) ? shots[current].filter : .off },
                set: { applyFilter($0) })
    }

    private func openFilters() {
        guard shots.indices.contains(current), typingId == nil, !isExportingVideo else { return }
        captionFocused = false
        voteSelected = false
        filterPanelOpen = true
    }

    private func applyFilter(_ choice: StoryFilterChoice) {
        guard shots.indices.contains(current) else { return }
        let clean = choice.sanitized
        guard shots[current].filter != clean else { return }
        shots[current].filter = clean
        renderFilteredPreview(shot: shots[current].id)
    }

    /// 写真の絵にフィルターをかけて、作る画面の絵にする（主スレッドの外で描く）。
    /// 選び直したら前の仕事は取り消し、描き終えたとき選びが変わっていたら入れない
    private func renderFilteredPreview(shot id: UUID) {
        guard let index = shots.firstIndex(where: { $0.id == id }) else { return }
        filterRenders[id]?.cancel()
        let choice = shots[index].filter
        let recipe = choice.recipe
        guard !recipe.isIdentity else {
            shots[index].filteredPreview = nil
            filterRenders[id] = nil
            return
        }
        let data = shots[index].prepared.data
        let pixels = Self.filterPreviewPixels
        filterRenders[id] = Task {
            let image = await Task.detached(priority: .userInitiated) {
                StoryFilterRenderer.image(data: data, recipe: recipe, maxPixelSize: pixels)
            }.value
            guard !Task.isCancelled, let image,
                  let position = shots.firstIndex(where: { $0.id == id }), shots[position].filter == choice else { return }
            shots[position].filteredPreview = Image(uiImage: image)
        }
    }

    /// 帯の見本を、いまの写真から作る（欄を開いたとき・写真が替わったとき）。同じ写真ならもう一度作らない
    private func loadFilterSwatches() async {
        guard shots.indices.contains(current) else { return }
        let id = shots[current].id
        if filterSwatchesShotId == id, !filterSwatches.isEmpty { return }
        let data = shots[current].prepared.data
        let made = await Task.detached(priority: .userInitiated) {
            StoryFilterRenderer.swatches(data: data, maxPixelSize: 200)
        }.value
        guard !Task.isCancelled else { return }
        var images: [String: Image] = [:]
        for (key, value) in made { images[key] = Image(uiImage: value) }
        filterSwatches = images
        filterSwatchesShotId = id
    }

    /// カメラを先頭に出す（`startsWithCamera`）。**下書き・送れなかった残りの問いが出ているときは出さない**。
    /// 開いた直後に重ねて出すと iOS が取りこぼすことがあるので、**固定の時間ではなく条件を待つ**
    /// (この画面を出す動きが終わった・ほかのカバーやシートが無い・問いが出ていない)。最長およそ3秒で諦める
    /// (その場合は写真選びのまま——黙って重ねない)
    private func openCameraFirstIfAsked() {
        guard startsWithCamera, openDraft == nil, shots.isEmpty, CameraPicker.isAvailable,
              !showPendingFailure, !showRestoreAuto, !showRestore else { return }
        Task {
            for _ in 0..<30 {
                guard !Task.isCancelled, shots.isEmpty, !showPendingFailure, !showRestoreAuto, !showRestore,
                      !showLibrary, !showCamera, !showSongPicker, !showStickerTray else { return }
                if Self.cameraMayOpen(transitioning: ModalProbe.isTransitioning()) {
                    showCamera = true
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    /// カメラを重ねてよいか。画面を出す・下ろす動きの最中は重ねない
    nonisolated static func cameraMayOpen(transitioning: Bool) -> Bool { !transitioning }

    /// 書き出し中の面。下の編集を受けず、「やめる」で書き出しを取り消せる
    private var exportOverlay: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().tint(.white)
                Text(L("動画を準備しています", "Preparing the video"))
                    .font(JPFont.footnote)
                    .foregroundStyle(.white)
                // フィルターをかけた動画は、全コマへかけるぶん時間が延びる（段 2b）
                if shots.contains(where: { $0.video != nil && !$0.filter.isNone }) {
                    Text(L("フィルターをかけています。少し時間がかかります", "Applying the filter. This takes a little longer"))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                Button(L("やめる", "Cancel")) { stopWaitingToPost() }
                    .jpPillButton(.outline)
                    .accessibilityIdentifier("story.export.cancel")
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    /// 動画の1本が並びにあるか（札 #500。下書きに残せない）
    private var hasVideoShot: Bool { shots.contains { $0.video != nil } }

    /// 並べた写真（下書きに書く形）。**焼き込む前の文字のまま**
    private var shotInputs: [StoryDraftStore.ShotInput] {
        shots.map { shot in
            var input = StoryDraftStore.ShotInput(imageData: shot.prepared.data,
                                      fileName: shot.prepared.fileName,
                                      contentType: shot.prepared.contentType,
                                      coords: shot.prepared.coords,
                                      overlays: shot.overlays,
                                      framing: shot.framing.isIdentity ? nil : shot.framing,
                                      vote: shot.vote,
                                      filter: shot.filter,
                                      drawing: shot.drawing)
            // 紹介した写真の id（札 #541）も下書きに残す（続きから出しても「写真を見る」が付く）
            input.sharedPhotoId = shot.sharedPhotoId
            return input
        }
    }

    /// 並べた写真と欄を本人の下書きに書く（「下書きに保存」）
    private func write(to store: StoryDraftStore) -> Bool {
        store.save(
            audience: audience,
            shots: shotInputs,
            caption: caption,
            location: place.location,
            song: song,
            durationSec: durationSec,
            archive: keepInArchive,
            allowReplies: allowReplies,
            savedAt: DraftLibrary.storyStamp(Date())
        )
    }

    /// 裏に回ったときの自動の書きかけ（`StorySimpleRules.autoSave`）。写真が無ければ前の分を消す
    /// （外した写真が次に蘇らない）。読み込み中は書かない（読みかけの写真が落ちた書きかけを作らない）。
    /// 画像は主スレッドの外で書き、書き終えるまで裏の猶予をもらう（`BackgroundWindow`）
    private func autoSaveDraft() async {
        guard autoSlotOwned else { return }
        switch StorySimpleRules.autoSave(hasShots: !shots.isEmpty, loading: loadingPicks > 0) {
        case .write where hasVideoShot:
            // 動画を含む回は書きかけを書かない（書くと動画が表紙の写真として戻る）。前の分は消す
            clearAutoDraft()
        case .write:
            _ = await autoDrafts.saveInBackground(
                audience: audience, shots: shotInputs, caption: caption, location: place.location, song: song,
                durationSec: durationSec, archive: keepInArchive, allowReplies: allowReplies,
                basedOn: openedDraftStamp, savedAt: DraftLibrary.storyStamp(Date()))
        case .clear: clearAutoDraft()
        case .skip: break
        }
    }

    /// ✕ で変更なしに閉じる（`StorySimpleRules.close` の注記）。外した写真が次に「書きかけ」で戻らないよう、
    /// 自動の書きかけも消す
    private func closeWithoutChanges() {
        stopWaitingToPost()
        picks.stop()
        clearAutoDraft()
        dismiss()
    }

    /// 自動の書きかけを消す。**この画面が触ってよいときだけ**（`autoSlotOwned`）
    private func clearAutoDraft() {
        guard autoSlotOwned else { return }
        autoDrafts.clear()
    }

    /// 送り終えたときに下書きを**残す**か。「キャンセル（残す）」を選んだか、
    /// **問いに答えていない**下書き（送れなかった問いが先に出た回）なら残す。
    /// 同じ回に保存し直した下書き（印が変わった）は、この回の投稿のもの
    nonisolated static func keepsDraft(stamp: String?, keptStamp: String?, unansweredStamp: String?) -> Bool {
        guard let stamp else { return false }   // 守る下書きがもう無い
        return stamp == keptStamp || stamp == unansweredStamp
    }

    /// 開いたときに「続きから」を尋ねるか。**裏で送っている最中の下書きには尋ねない**
    /// ——送り終えるまで下書きは残るので、尋ねると同じ投稿をもう1本出しやすい
    nonisolated static func asksRestore(draftStamp: String?, hasShot: Bool, sendingDraftStamp: String?) -> Bool {
        guard let draftStamp, !hasShot else { return false }
        return draftStamp != sendingDraftStamp
    }

    /// この画面から下書きに保存してよいか。**残すと決めた（まだ答えていない）下書きがある
    /// 間は保存しない**——下書きは1件だけなので、保存すると黙って置き換える。
    /// 閉じる確認と上の「下書きに保存」の両方がこれを見る（片方だけ守ると別の口から素通りした）
    private var canSaveDraft: Bool {
        // 動画は下書きに残せない（札 #500・下書きは写真の中身だけを書く。残すと動画が表紙の写真に化ける）
        !hasVideoShot && !Self.keepsDraft(stamp: drafts.draft?.savedAt, keptStamp: keptDraftStamp,
                         unansweredStamp: unansweredDraftStamp)
    }

    /// ✕・下へ払ったときの扱い。**写真が1枚でもあれば確かめる**
    /// ——文字・ひとこと・撮影地・曲は写真の上にしか置けない（写真が無い間は
    /// 出ていない）うえ、下書きも写真が無ければ作れないので、写真の有無が境目。
    /// ただし「続きから」で戻したまま何も変えていなければそのまま閉じる
    /// （同じものが下書きに残っている）。
    ///
    /// 送るのは裏の係で、この画面に「送っている最中」は無い（投稿で即座に閉じる）
    /// ——`.wait` はここからは出ない。
    nonisolated static func leave(_ content: StoryComposerContent, restored: StoryComposerContent?) -> UnsavedLeave {
        UnsavedLeave.decide(hasChanges: !content.shotIds.isEmpty && content != restored,
                            isSaving: false)
    }

    /// 「続きから」。**画像が読めなければ何も戻さない**。
    /// 自動の書きかけ（`autoDrafts`）から戻した回は「本人の下書きを開いた」ことにしない——閉じる確認で
    /// 「下書きに保存」を出す（何も変えずに閉じると、戻した書きかけが残らずに消える）
    private func restoreDraft(from store: StoryDraftStore? = nil) {
        let drafts = store ?? self.drafts
        let saved = drafts.shotImages()
        guard let draft = drafts.draft, !saved.isEmpty else {
            // 一覧から開いた下書きは消さない（一覧が「読めない写真」を知らせて選ばせる・#400）
            if drafts.entryId == nil { drafts.clear() }
            message = L("下書きの写真を読み込めませんでした", "Couldn't load the draft photo")
            return
        }
        // **並びごと戻す**（下書きは端末に1件。その中に並べた写真が全部入っている）
        shots = saved.map { item in
            let restored = ImagePreparer.Prepared(data: item.data, fileName: item.shot.fileName,
                                                  contentType: item.shot.contentType,
                                                  // EXIF は下書きに残していない（ストーリーは送らない）
                                                  exif: nil, coords: item.shot.coords, takenOn: nil)
            var shot = StoryShot(prepared: restored, image: UIImage(data: item.data),
                             overlays: item.shot.overlays, framing: item.shot.framing ?? .identity,
                             vote: item.shot.vote, filter: (item.shot.filter ?? StoryFilterChoice.off).sanitized,
                             drawing: item.shot.drawing ?? StoryDrawing.empty)
            shot.sharedPhotoId = item.shot.sharedPhotoId
            return shot
        }
        shots.forEach { startThumb(for: $0) }
        // フィルターをかけてあった写真は、作る画面の絵も描き直す（下書きは元の画素のまま持つ）
        for shot in shots where !shot.filter.isNone { renderFilteredPreview(shot: shot.id) }
        current = 0
        // 古い下書き（字で数えていた頃）は 200 単位を超えていることがある。欄は超えたぶんを
        // 減らす変更しか受けないので、読み込むときに一度だけ収める
        caption = PostLimits.clamp(draft.caption, limit: PostLimits.storyCaption)
        place.location = draft.location
        // 流し始めは表示秒数に収めてから戻す（`restoredContent` もその値で撮る）。
        // 収まっていない下書きをそのまま戻すと、表示秒数が変わらない回は上限を越えたまま
        // 送られ、変わる回は何も触らずに閉じても「変更あり」になった（c15a415 のレビュー）
        // 前に選べた秒数（3・7 など）の下書きは、いま選べる近い秒数へ寄せる（メニューで
        // どれにも印が付かず、選び直すと戻せない形を作らない・686566d のレビュー）
        let window = StoryService.nearestDurationChoice(draft.durationSec)
        song = draft.song?.fitting(window: window)
        durationSec = window
        keepInArchive = draft.archive == true
        allowReplies = draft.allowReplies != false
        audience = .restored(draft.audience)
        message = nil
        restoredContent = store == nil ? content : nil
        // 開いた下書きが替わったので、閉じる確認の変わり目を今の中身で取り直す（札 #899）
        noteCaption()
        if store == nil {
            openedDraftStamp = draft.savedAt
        } else {
            // 自動の書きかけが本人の下書きを開いて書いていたもの（`basedOn`）なら、同じ下書きの続き——
            // 投稿・保存で元の下書きも片づける（残すと次に開いて同じ写真をもう一度出す・2026-10-16）
            openedDraftStamp = draft.basedOn
            // 下書きが何件もあるので、どの下書きの続きかを印（保存した時刻）で探し、今の下書きにする（#400）
            if let basedOn = draft.basedOn, let userId = auth.userId,
               let id = draftLibrary.storyEntryId(stamp: basedOn, for: userId) {
                self.drafts.select(entry: id)
            }
            if StorySimpleRules.autoRestoreContinuesSaved(basedOn: draft.basedOn, savedStamp: self.drafts.draft?.savedAt) {
                unansweredDraftStamp = nil
                keptDraftStamp = nil
            }
        }
    }


    /// 言葉の判定で断られた残りを、この画面へ戻す（2026-11-26 判断）。**書いた文・投票・文字の札は送る前の形のまま**
    /// （焼き込む前の1枚・`StoryUploadCenter.Job.editShot`）。自動の書きかけの枠を通して戻す（下書きと同じ戻し方・写しを作らない）
    private func takeBackRejected() {
        guard let back = uploads.takeBackForEditing() else { return }
        Task {
            let saved = await autoDrafts.saveInBackground(
                audience: back.audience, shots: back.shots, caption: back.caption, location: back.location, song: back.song,
                durationSec: back.durationSec, archive: back.archive, allowReplies: back.allowReplies,
                basedOn: back.draftStamp, savedAt: DraftLibrary.storyStamp(Date()))
            guard saved else {
                message = L("送れなかったストーリーを戻せませんでした", "Couldn't bring back the story that wasn't sent")
                return
            }
            restoreDraft(from: autoDrafts)
            // 戻した理由を欄の上に出す（`restoreDraft` は知らせを消すので、そのあとに置く）
            message = APIError.contentRejectedText()
        }
    }

    /// 送る前の索引の待ちをやめる（閉じる・下書きに保存する・画面が消える）。**待ちが明けても出さない**
    private func stopWaitingToPost() {
        spotWait?.cancel()
        spotWait = nil
        isWaitingForSpots = false
        isBurning = false
        if isExportingVideo {
            isExportingVideo = false
            message = nil
        }
    }

    /// 書き出した動画(写真と同じ並びの id で引く)と、書き出したときの重ね(送る直前の食い違いの検出用)
    private struct ExportedVideos {
        var urls: [UUID: URL]
        var overlays: [UUID: [TextOverlay]]
        /// 書き出したときの切り取り範囲（切り直しの検出用・2026-11-09）
        var trims: [UUID: StoryVideoTrim] = [:]
        /// 書き出したときのフィルター（かけ直しの検出用・段 2b）
        var filters: [UUID: StoryFilterChoice] = [:]
        /// 書き出したときの描画（描き足し・消しの検出用）
        var drawings: [UUID: StoryDrawing] = [:]
    }

    /// 係が片付いていないときの言い分(送っている最中か、失敗した残りを持っているか)
    private var uploadsBusyNote: String {
        if case .failed = uploads.phase {
            return L("送れなかったストーリーが残っています。ホームの自分の輪から、送り直すかやめるかを選んでください",
                     "A story that failed to send is waiting. Retry or discard it from your ring on Home.")
        }
        return L("前のストーリーをまだ送っています。ホームの自分の輪で進み具合を確かめてください",
                 "Your previous story is still sending. Check your ring on Home.")
    }

    /// 出す。**送るのは裏の係（`StoryUploadCenter`）**——画面はすぐ閉じ、
    /// ホームの自分の輪が進み具合と「送信中…」を出す（板 27「投稿した直後」）。
    ///
    /// 以前はここで送り終えるまで待ち、その間は画面を閉じられなかった。
    /// 途中で失敗したときの決まり（止める・出たぶんは残す・残りを持つ）は
    /// 係の側へそのまま移した。
    ///
    /// - Parameter waitedSpots: 撮影スポットの索引を待ったあとの呼び直しで渡す（下の (c) の判断）
    private func post(waitedSpots: [OfficialSpot]? = nil, exported: ExportedVideos? = nil) {
        // 🔴 **二度押しで二重に出さない**（2026-09-25 owner「2重投稿」）。
        // 支度を待っている間（索引・動画の書き出し・焼き込み）の押し直しは `isWaitingForSpots` で受けない。
        // 係に渡したら画面を閉じ、2回目は係が「片付いていない並びがある」で受けない
        guard !shots.isEmpty else { return }
        // 🔴 **ログインしていないなら黙って抜けない**（2026-10-16）。ふつうは開いた時点でログイン画面に
        // なっている（`stage`）が、作っている途中でログインが切れた回もここで言う
        guard let ownerId = auth.userId else {
            message = Self.signInReason
            return
        }
        guard waitedSpots != nil || !isWaitingForSpots else { return }
        // **欠けた投票は送らない**（サーバーが黙って落とす＝置いたのに出ない）。どの写真かを言う
        if let index = shots.firstIndex(where: { $0.vote.map { !$0.isComplete } ?? false }) {
            current = index
            message = L("\(index + 1)枚目の投票に、質問と2つの選択肢を入力してください",
                        "Fill in the question and both options of the poll on photo \(index + 1)")
            return
        }
        // 親しい友達が0人のまま載せると、誰にも見えない。選んでもらう（シートに「選ぶ」がある）。
        // 人数が読めていない回は止めない（送っても範囲は広がらない）
        if closeFriends.count.needsPicking(for: audience) {
            message = StoryCloseFriendsCount.needsPickingMessage
            showAudience = true
            Self.removeFiles(exported?.urls)
            return
        }
        // 撮影地が写真の近くのスポットを指すか（`PlaceCoordsRule` の (c)）は索引が無いと決められない。
        // まだ読めていなければ少しだけ待って（控えがあればすぐ返る）から出し直す（2026-10-07）
        let shotCoords = shots.map(\.prepared.coords)
        if waitedSpots == nil, place.needsSpotIndex(shotCoords, spots: spotIndex,
                                                     attachesPhotoLocation: attachesLocation) {
            isWaitingForSpots = true
            let current = spotIndex
            spotWait?.cancel()
            spotWait = Task {
                // **索引の行だけ**を待つ（区分の詳細まで待つと、遅い通信で2秒を過ぎて座標を落とす）
                let spots = await PlaceCoordsRule.index(current: current, needed: true,
                                                        fetch: { [spots = environment.spots] in await spots.fetchIndexRows() })
                // 閉じた・下書きに保存した（`stopWaitingToPost`）なら出さない
                guard !Task.isCancelled else { return }
                isWaitingForSpots = false
                spotWait = nil
                if spotIndex.isEmpty { spotIndex = spots }
                // 時間切れでも、待っている間にこの画面の `.task` が索引を読めていればそれで決める
                post(waitedSpots: spots.isEmpty ? spotIndex : spots, exported: exported)
            }
            return
        }
        // 動画の1本があれば、**先に書き出す**（札 #500。重ねの焼き込み・50MB に収める・位置情報を消す）。
        // 索引の待ちと同じ旗と仕事で待つ（押し直しを受けない・閉じたら取り消す）。書き出せたら同じ入口へ戻る。
        // **書き出している間は編集を止める**(`exportOverlay`)
        if hasVideoShot {
            let videoShots = shots.filter { $0.video != nil }
            let matches = exported.map { done in
                videoShots.allSatisfy {
                    done.overlays[$0.id] == $0.overlays && done.trims[$0.id] == $0.video?.trim
                        && done.filters[$0.id] == $0.filter && done.drawings[$0.id] == $0.drawing
                }
            } ?? false
            let check = StoryVideoRules.exportCheck(videoShots: videoShots.map(\.id),
                                                    exported: Set(exported?.urls.keys.map { $0 } ?? []),
                                                    overlaysMatch: matches)
            if check == .reexport {
                // 🔴 **動画なのに書き出し済みの動画が無い・書き出したあとに重ねが変わった**回は、
                // 静止画として黙って出さない。1回だけ書き出し直し、それでも食い違うなら中止して言う
                if let exported {
                    Self.removeFiles(exported.urls)
                    message = StoryVideoRules.Problem.exportFailed.message
                    return
                }
                // ほかのストーリーを送っている間は書き出さない(書き出したあとで受けられず、無駄に待たせる)
                guard !uploads.isBusy else {
                    message = uploadsBusyNote
                    return
                }
                isWaitingForSpots = true
                isExportingVideo = true
                message = L("動画を準備しています", "Preparing the video")
                let targets = videoShots.map { ($0.id, $0.video!, $0.overlays, $0.filter, $0.drawing) }
                // 切り取りの範囲は clip の中（`clip.trim`）。書き出したときの範囲を控えて、送る直前に食い違いを見る
                let art = songArt
                spotWait?.cancel()
                spotWait = Task {
                    var done = ExportedVideos(urls: [:], overlays: [:])
                    do {
                        for (id, clip, overlays, filter, drawing) in targets {
                            done.urls[id] = try await StoryVideoPipeline.export(clip, overlays: overlays, song: art,
                                                                                filter: filter, drawing: drawing)
                            done.overlays[id] = overlays
                            done.trims[id] = clip.trim
                            done.filters[id] = filter
                            done.drawings[id] = drawing
                        }
                    } catch {
                        for url in done.urls.values { try? FileManager.default.removeItem(at: url) }
                        // やめた・閉じた(`stopWaitingToPost`)なら、旗も知らせも向こうが戻している
                        guard !Task.isCancelled, !(error is CancellationError) else { return }
                        isWaitingForSpots = false
                        isExportingVideo = false
                        spotWait = nil
                        message = ((error as? StoryVideoRules.Problem) ?? .exportFailed).message
                        return
                    }
                    guard !Task.isCancelled else {
                        for url in done.urls.values { try? FileManager.default.removeItem(at: url) }
                        return
                    }
                    isWaitingForSpots = false
                    isExportingVideo = false
                    spotWait = nil
                    post(waitedSpots: waitedSpots, exported: done)
                }
                return
            }
        }
        // ほかのストーリーを送っている間は焼き込まない（受けられないのに待たせるだけ・動画の書き出しと同じ）
        guard !uploads.isBusy else {
            message = uploadsBusyNote
            Self.removeFiles(exported?.urls)
            return
        }
        message = nil
        // 撮影地は全部で1つなので、基準の写真から遠い写真の座標は送らない（`StoryQueue.coordsToSend`）。
        // 手で書いた撮影地が写真の近くのスポットを指さなければ、座標を送らない（`Place.coordsToSend`・2026-10-07）
        // 「撮影地の位置を付ける」がオフなら写真の座標は送らない（スポットを指すときだけスポットの座標・2026-10-18）
        let coords = place.coordsToSend(shotCoords, spots: waitedSpots ?? spotIndex,
                                        attachesPhotoLocation: attachesLocation)
        let posting = Posting(ownerId: ownerId, audience: audience, shots: shots, inputs: shotInputs, coords: coords,
                              caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
                              location: place.location.trimmingCharacters(in: .whitespacesAndNewlines),
                              song: song, durationSec: durationSec, archive: keepInArchive,
                              allowReplies: allowReplies, videos: exported?.urls ?? [:])
        // **焼き込んでから渡す。** 曲の札は作る画面と同じ形・同じジャケットで焼く（読めていなければ ♪ の四角・画面と同じ）
        let burns = shots.map { shot in
            StoryShotBurn(data: shot.prepared.data, isVideoCover: shot.video != nil,
                          overlays: shot.overlays, framing: shot.framing,
                          song: songArt, filter: shot.filter, drawing: shot.drawing)
        }
        // 2026-12-25 判断: 焼き込みは主スレッドの外で（前はここで枚数ぶん続けて描き、押したあと画面が固まった）。
        // 待つ間の見せ方は索引の待ちと同じ旗と仕事（押し直しを受けない・輪が回る・閉じたら取り消す）。
        // **載るのは押した時点の中身**（`posting`）なので、待つ間は編集を受けない（`isBurning`）
        isWaitingForSpots = true
        isBurning = true
        captionFocused = false
        spotWait?.cancel()
        spotWait = Task {
            var images: [Data]?
            repeat {
                // 裏では GPU を使えず、フィルターの色が付かないまま焼ける。色を付ける写真があれば、戻ってから焼き直す
                while isAway, StoryShotBurn.needsForeground(burns), !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
                leftWhileBurning = false
                images = await StoryShotBurn.renderAll(burns)
            } while leftWhileBurning && StoryShotBurn.needsForeground(burns) && images != nil && !Task.isCancelled
            // 閉じた・下書きに保存した（`stopWaitingToPost`）なら出さない。旗は向こうが戻している
            guard let images, !Task.isCancelled else {
                Self.removeFiles(posting.videos)
                return
            }
            isWaitingForSpots = false
            isBurning = false
            spotWait = nil
            // 焼いている間にログインが切れた・人が替わった
            guard auth.userId == posting.ownerId else {
                message = Self.signInReason
                Self.removeFiles(posting.videos)
                return
            }
            upload(posting, images: images)
        }
    }

    /// 書き出した動画を片づける（使わなかった）
    private static func removeFiles(_ urls: [UUID: URL]?) {
        for url in (urls ?? [:]).values { try? FileManager.default.removeItem(at: url) }
    }

    /// 押した時点の中身。焼き込みを待つ間に画面の値が動いても、載るのはこれ
    private struct Posting {
        let ownerId: String
        let audience: StoryAudience
        let shots: [StoryShot]
        let inputs: [StoryDraftStore.ShotInput]
        let coords: [Photo.Coords?]
        let caption: String
        let location: String
        let song: Photo.Song?
        let durationSec: Int
        let archive: Bool
        let allowReplies: Bool
        /// 書き出した動画（写真の id → 置き場）
        let videos: [UUID: URL]
    }

    /// 焼き込んだ画像（`images`・写真と同じ並び）を付けて、裏の係に渡す。
    /// 見せる相手だけは、押した時点と今の画面の狭い方（待つ間に親しい友達へ替わっていたら、フォロワーに出さない）
    private func upload(_ posting: Posting, images: [Data]) {
        let shots = posting.shots
        let caption = posting.caption
        let placeText = posting.location
        let song = posting.song
        let audience = StoryAudience.narrowest([posting.audience, self.audience])
        var jobs = zip(zip(shots, posting.coords), images).map { item, image -> StoryUploadCenter.Job in
            let (shot, shotCoords) = item
            return StoryUploadCenter.Job(
                audience: audience, imageData: image,
                caption: caption, location: placeText, coords: shotCoords,
                // 写真を紹介した1枚は棚に残さない（札 #541・サーバーも書かない）
                song: song, durationSec: posting.durationSec, archive: posting.archive && shot.sharedPhotoId == nil,
                allowReplies: posting.allowReplies,
                texts: StoryPostText.list(vote: shot.vote, caption: caption),
                // 曲の札を焼き込んだ印（送る形は変えない。見る画面は 2026-10-28 から印に関わらず ♪ の行を出す）
                songOnPhoto: SongSticker.isOnPhoto(shot.overlays, song: song),
                // 撮影地の札を焼き込んだ印（見る画面は固定の撮影地の札を出さない・札 #499）
                locationOnPhoto: PlaceSticker.isOnPhoto(shot.overlays, location: placeText),
                video: shot.video == nil ? nil : posting.videos[shot.id]
                    .map { StoryUploadCenter.Video(fileURL: $0, fileType: StoryVideoRules.exportFileType) },
                // 紹介した写真の id（札 #541）。紹介の札の1枚だけ
                sharedPhotoId: shot.sharedPhotoId,
                // 写真に焼き込んだ文字の文（残したときの題と読み上げ・2026-12-22）
                photoText: StoryTextEditing.photoText(shot.overlays))
        }
        // 言葉の判定で断られたときに、この画面へ戻せる形を持たせる（動画の1本は戻せないので持たせない・2026-11-26）
        let inputs = posting.inputs
        for i in jobs.indices where i < shots.count && i < inputs.count && shots[i].video == nil {
            jobs[i].editShot = inputs[i]
        }
        // 🔴 動画のストーリーが静止画の投稿になっていないか、最後にもう一度確かめる(上の確かめをすり抜けた回の保険)
        guard zip(shots, jobs).allSatisfy({ ($0.video != nil) == ($1.video != nil) }) else {
            Self.removeFiles(posting.videos)
            message = StoryVideoRules.Problem.exportFailed.message
            return
        }
        let stories = environment.stories
        let drafts = drafts
        let keepExistingDraft = Self.keepsDraft(stamp: drafts.draft?.savedAt,
                                                keptStamp: keptDraftStamp,
                                                unansweredStamp: unansweredDraftStamp)
        // 🔴 **押した時点の下書きの印。** 送り終えたときに下書きが入れ替わって
        // いたら（送信中にもう一度開いて保存した）、それは消さない
        let draftStamp = drafts.draft?.savedAt
        let auth = auth
        let ownerId = posting.ownerId
        let started = uploads.start(jobs, ownerId: ownerId,
                                    currentUserId: { auth.userId },
                                    // 起動し直して送り終えたときの片づけ（下の onAllSent と同じ条件）
                                    draftToClear: keepExistingDraft ? nil : draftStamp,
                                    send: { job, record in
            // 送り直しで二重に出さない手順は `StoryService.post` にある
            try await stories.post(job, ownerId: ownerId, record: record)
        }, onAllSent: {
            // 出し終えたら下書きは要らない（残すと次に開いたときにまた尋ねる）。
            // 🔴 **ただし復元を保留した古い下書きは消さない**——この回の投稿とは別物
            if !keepExistingDraft, drafts.draft?.savedAt == draftStamp { drafts.clear() }
        })
        // 送っている・載せた・送れなかったの知らせは係が出す（どの画面の上でも・`StoryUploadNotice`・2026-12-22）
        guard started else {
            // 係が片付いていない。**送っている最中か、失敗した残りを持っているか**で言い分けを変える
            message = uploadsBusyNote
            // 書き出した動画は使わなかった（次に押したときまた書き出す）
            Self.removeFiles(posting.videos)
            return
        }
        // 出した（裏の係が送り終えるまで持つ）。書き出した動画は係が置き場へ移した。
        // 取り込んだ元の動画は要らない（一時フォルダに残さない）
        discardAllVideos()
        // 黙って残した書きかけは要らない
        clearAutoDraft()
        onStarted?()
        dismiss()
    }

    /// 型の境目で切った段と部品の、具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る。値も `body` も作らない）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = StoryComposerView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("composerStage", D.type { (v: V) in v.composerStage }),
            ("composerBase", D.type { (v: V) in v.composerBase }),
            ("composerCaptionEvents", D.type { (v: V) in v.composerCaptionEvents }),
            ("composerSongSheets", D.type { (v: V) in v.composerSongSheets }),
            ("composerMiddle", D.type { (v: V) in v.composerMiddle }),
            ("composerHead", D.type { (v: V) in v.composerHead }),
            ("composerQuestions", D.type { (v: V) in v.composerQuestions }),
            ("composerPickers", D.type { (v: V) in v.composerPickers }),
            ("composer", D.type { (v: V) in v.composer }),
            ("photoStage", D.type { (v: V) in v.photoStage }),
            ("photoMarks", D.type { (v: V) in v.photoMarks }),
            ("photoArea", D.type { (v: V) in v.photoArea }),
            ("pickStage", D.type { (v: V) in v.pickStage }),
            ("systemPickerHeader", D.type { (v: V) in v.systemPickerHeader }),
            ("libraryFooter", D.type { (v: V) in v.libraryFooter }),
            ("pickFooter", D.type { (v: V) in v.pickFooter }),
            ("draftsEntryRow", D.type { (v: V) in v.draftsEntryRow }),
            ("pickLoading", D.type { (v: V) in v.pickLoading }),
            ("photoLoading", D.type { (v: V) in v.photoLoading }),
            ("rail", D.type { (v: V) in v.rail }),
            ("textRailButton", D.type { (v: V) in v.textRailButton }),
            ("addMenu", D.type { (v: V) in v.addMenu }),
            ("adjustMenu", D.type { (v: V) in v.adjustMenu }),
            ("captionLayer", D.type { (v: V) in v.captionLayer }),
            ("captionBlock", D.type { (v: V) in v.captionBlock }),
            ("topBarRow", D.type { (v: V) in v.topBarRow }),
            ("footer", D.type { (v: V) in v.footer }),
            ("placeHint", D.type { (v: V) in v.placeHint }),
            ("mediaStrip", D.type { (v: V) in v.mediaStrip }),
            ("trimSheet", D.type { (v: V) in v.trimSheet }),
            ("exportOverlay", D.type { (v: V) in v.exportOverlay }),
            ("thumb", D.type { (v: V, s: StoryShot) in v.thumb(s, index: 0) }),
            ("videoBadge", D.type { (v: V, c: StoryVideoClip) in v.videoBadge(c) }),
        ]
    }
}

/// 作る画面を、最初から写真を並べて開くときの中身。②「1年前」（2026-11-12 札 #543）、ホームで手に取った写真、
/// 今日撮った写真の束（2026-12-21 板 43f）
struct StoryComposerSeed: Identifiable {
    /// 最初に並べる写真
    enum Photos {
        /// 写真の本体1枚（作る画面が整える・`accept`）
        case data(Data)
        /// 端末の写真（`PHAsset.localIdentifier`・日時順）。写真の一覧で選んだマスと同じ道で読む（`loadLibraryItems`）。
        /// ホームの「今日撮った写真」の札の「ストーリーにする」（`TodayStory`・板 43f）
        case library([String])
    }

    let id = UUID()
    let photos: Photos
    /// 最初から置く文字（「1年前の今日、竹富町」）。空なら置かない（ホームで手に取った写真の「ストーリーで紹介」）
    let text: String
    /// 最初から決めておく撮影地。1枚目に撮影地の札を置く（場所ツールで決めたのと同じ・`setPlace`）。nil なら付けない
    let place: String?

    init(photo: Data, text: String) {
        photos = .data(photo)
        self.text = text
        place = nil
    }

    init(libraryIds: [String], place: String?) {
        photos = .library(libraryIds)
        text = ""
        self.place = place
    }

    /// 置く札。明朝・下の方（ひとことの欄より上）。**ふつうの文字の札**なので動かせる・消せる
    static func overlay(_ text: String) -> TextOverlay {
        TextOverlay(text: text, x: 0.5, y: 0.78, kind: .text, face: .mincho)
    }
}

/// 送る前に写真1枚へ焼き込むもの（文字・札・合わせ方・フィルター・描画）。
///
/// **主スレッドの外で描く**（2026-12-25）。描き手（`TextOverlayRenderer`・`StoryFilterRenderer`）が使うのは
/// `UIGraphicsImageRenderer`・`UIImage`・文字の描画・`UIBezierPath` と Core Image だけで、どれもほかの糸で使ってよい
/// （`UIView` は使わない。動画の書き出しも同じ `TextOverlayRenderer.draw` を外で呼んでいる）
struct StoryShotBurn: Sendable {
    let data: Data
    /// 動画の1本は表紙の1コマをそのまま持つ（重ねは書き出した動画に焼いてある）。色だけ動画にそろえる
    var isVideoCover = false
    var overlays: [TextOverlay] = []
    var framing: PhotoFraming = .identity
    var song: SongStickerPainter.Art?
    var filter: StoryFilterChoice = .off
    var drawing: StoryDrawing = .empty

    /// 送る画像。焼くものが無ければ元のデータのまま（読み書きの往復で画質を落とさない）
    func render() -> Data {
        isVideoCover
            ? StoryFilterRenderer.coverData(data, filter: filter)
            : TextOverlayRenderer.burn(overlays, framing: framing, into: data, song: song, filter: filter,
                                       drawing: drawing)
    }

    /// 前面で焼くものがあるか（フィルターは Core Image が GPU で描く。裏では描けず、色の無い絵になる）
    static func needsForeground(_ burns: [StoryShotBurn]) -> Bool { burns.contains { !$0.filter.isNone } }

    /// 並びの順に全部描く（主スレッドの外で1枚ずつ）。**取り消されたら残りを描かずに nil**——呼ぶ側は出さない
    static func renderAll(_ burns: [StoryShotBurn],
                          render: @escaping @Sendable (StoryShotBurn) -> Data = { $0.render() }) async -> [Data]? {
        await OffMain.run { () -> [Data]? in
            var images: [Data] = []
            for burn in burns {
                guard !Task.isCancelled else { return nil }
                images.append(render(burn))
            }
            return Task.isCancelled ? nil : images
        }
    }
}

/// 出す写真1枚ぶん（モック4-5 のストリップの1コマ）。
///
/// **文字を写真ごとに持つ。** 焼き込みは写真ごとに起きるので、
/// まとめて1つ持つと、切り替えた瞬間に別の絵へ前の文字が乗る。
struct StoryShot: Identifiable {
    let id = UUID()
    var prepared: ImagePreparer.Prepared
    var preview: Image?
    /// 下の並びの小さな絵（長い辺 360px・`StripThumb`）。2026-10-21 判断: 並びは 44×56pt なので、
    /// 1920px の `preview` を並べると枚数ぶん原寸の画素を持っていた。届くまでは地の色
    var thumb: Image?
    /// 写真の大きさ。**焼き込みと同じ `UIImage(data:)` から採る**ので、
    /// 編集画面の文字は投稿される画像と同じ基準で置かれる
    var imageSize: CGSize?
    var overlays: [TextOverlay] = []
    /// 写真の合わせ方（拡大・位置・回し）。**写真ごと**（文字と同じ理由）
    var framing: PhotoFraming = .identity
    /// 投票（写真1枚＝1本に1つ）。**焼き込まずにデータで送る**
    var vote: StoryVoteDraft?
    /// 動画の1本（札 #500）。**`prepared` は表紙の1コマ**——作る画面はこの絵の上に文字・札・曲を置き、
    /// 送るときに動画の全コマの上へ焼き込む（`StoryVideoPipeline.export`）。写真なら nil
    var video: StoryVideoClip?
    /// フィルター（2026-11-09・写真ごと・既定は「なし」）。**書き出しで写真の画素にだけ当てる**（`TextOverlayRenderer.burn`）
    var filter: StoryFilterChoice = .off
    /// フィルターをかけた作る画面の絵（長い辺 1440）。かけていなければ nil（`preview` のまま）。
    /// 描き終えるまでは前の絵を残す（ちらつかせない）
    var filteredPreview: Image?
    /// 描画（ペン・蛍光ペン・消しゴムの線・2026-11-09）。写真ごと。**書き出しで写真の上・文字と札の下に焼く**
    var drawing: StoryDrawing = .empty
    /// **紹介した写真の id**（札 #541 の ①）。写真の詳細の「ストーリーに載せる」で作った札の1枚だけが持つ。
    /// 送るときに `sharedPhotoId` として添える（見る人の「写真を見る」・持ち主への知らせ）
    var sharedPhotoId: String?

    /// 作る画面に出す絵（フィルターをかけていればその絵）
    var shownPreview: Image? { filteredPreview ?? preview }

    init(prepared: ImagePreparer.Prepared, image: UIImage?, overlays: [TextOverlay] = [],
         framing: PhotoFraming = .identity, vote: StoryVoteDraft? = nil, video: StoryVideoClip? = nil,
         filter: StoryFilterChoice = .off, drawing: StoryDrawing = .empty, sharedPhotoId: String? = nil) {
        self.sharedPhotoId = sharedPhotoId
        self.video = video
        self.filter = filter
        self.drawing = drawing
        self.prepared = prepared
        self.preview = image.map { Image(uiImage: $0) }
        self.imageSize = image?.size
        self.overlays = overlays
        self.framing = framing
        self.vote = vote
    }
}

/// 投稿画面を閉じると失うものの比べ物（`StoryComposerView.leave`）。
/// 写真は並びの id で見る（画像そのものは比べない——戻した写真は id ごと
/// 作り直すので、外して足し直せば別物になる）。
///
/// **`@MainActor` の型の中に置かない**（テストから呼べなくなる）。
struct StoryComposerContent: Equatable {
    var shotIds: [UUID]
    var overlays: [[TextOverlay]]
    /// 写真ごとの合わせ方。前の呼び手・テストは持たない（どれも合わせていない）
    var framings: [PhotoFraming] = []
    /// 写真ごとの投票（置いていなければ nil）
    var votes: [StoryVoteDraft?] = []
    var caption: String
    var location: String
    var song: Photo.Song?
    var durationSec: Int
    var archive: Bool
    /// 前の版の呼び手・テストは持たない（既定の「許可」）
    var allowReplies: Bool = true
    /// 写真ごとのフィルター（2026-11-09）。前の呼び手・テストは持たない（どれも「なし」）
    var filters: [StoryFilterChoice] = []
    /// 見せる相手（札 #1108）。変えただけでも、閉じるときに確かめる
    var audience: StoryAudience = .followers
    /// 写真ごとの描画（2026-11-09）。線だけを比べる（やり直しの控えは数えない）。前の呼び手・テストは持たない
    var drawings: [StoryDrawing] = []
}
