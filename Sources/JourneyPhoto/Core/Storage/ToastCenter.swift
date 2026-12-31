import Foundation
import SwiftUI
import Combine
import UIKit

/// 短い知らせ（トースト）。**Web の `useToast` と同じ役目。**
///
/// それまでは、うまくいった操作は**何も言わなかった**
/// （失敗だけ赤い字で出していた）。いいね・コメント・ブロックのように
/// 画面がほとんど変わらない操作は、**押せたのかどうかが分からない**。
///
/// **積まない。** Web は複数を縦に並べるが、iPhone の幅では読み切る前に
/// 次が来る。最後の1つだけを出して、上書きする。
@MainActor
final class ToastCenter: ObservableObject {

    struct Message: Equatable, Identifiable {
        let id: UUID
        let text: String
        let kind: Kind
        /// 2行目の小さな字（札 #710 の案1・7: 「行きたい場所に行けました」の下の場所の名前など）。無ければ1行だけ
        var detail: String? = nil
        /// 押せる一手（1.1.83「カードにする」）。無ければ知らせだけ
        var actionTitle: String? = nil
        var action: (() -> Void)? = nil
        /// 一手が下の札を替える物か（「行きたい場所に入れました」の「見る」）。ストーリーの上のシートでは出さない（`offersAction`）
        var actionMovesTab = false
        /// 2つ目の一手（札 #630: ログインしていない人の知らせの「ログイン」。1つ目は「新規登録」）。1つ目が無ければ出さない
        var secondaryTitle: String? = nil
        var secondaryAction: (() -> Void)? = nil
        /// 知らせの印（文が替わっても同じ知らせだと分かる・`dismiss(tagged:)`）。無ければ nil
        var tag: Tag? = nil
        /// 投稿の知らせに足すその県の写真の列（`PostedShelf`・頁32 下の案8）。あとから足す（`attach`）
        var shelf: PostedShelf? = nil

        static func == (lhs: Message, rhs: Message) -> Bool {
            lhs.id == rhs.id && lhs.text == rhs.text && lhs.kind == rhs.kind && lhs.actionTitle == rhs.actionTitle
                && lhs.secondaryTitle == rhs.secondaryTitle && lhs.detail == rhs.detail && lhs.tag == rhs.tag
                && lhs.shelf == rhs.shelf && lhs.actionMovesTab == rhs.actionMovesTab
        }

        /// 押せる一手を出すか。`tabMoves` が偽の所（ストーリーの上に出るシート）では、下の札を替える一手を出さない
        /// （札はストーリーの裏で替わり、押しても何も起きないように見える）。文と「元に戻す」はどこでも出す
        func offersAction(tabMoves: Bool) -> Bool {
            actionTitle != nil && action != nil && (tabMoves || !actionMovesTab)
        }

        /// `info`: 成功でも失敗でもない案内（届く時期など・2026-10-09）
        enum Kind { case success, failure, info }
    }

    /// 知らせの印。2026-11-23 判断（札 #710 の確かめ役の指摘）: 「投稿しました」の1行目は場所で
    /// 「行きたい場所に行けました」などに替わるので、文で下ろすと下りない（札 #628 の決まりが崩れる）。印で合わせる
    enum Tag: Equatable {
        /// 写真の投稿が上がった知らせ（「投稿しました」と、場所で言い替えた知らせ）
        case posted
        /// ストーリーを送っている知らせ（2行目の「2本中1本目」を替える・`StoryUploadNotice`・2026-12-22）
        case storySending
    }

    /// 出している時間。Web と同じ 3 秒
    static let duration: TimeInterval = 3
    /// 押せる知らせ（一手や「元に戻す」）を、VoiceOver が動いている間だけ出しておく長さ（2026-12-28 判断）。
    /// 読み上げを聞いてから指を送ってボタンまで行くので、目で見る人の6秒では間に合わない
    nonisolated static let voiceOverPressableSeconds: TimeInterval = 15

    /// 実際に出しておく長さ。押せない知らせと、VoiceOver が止まっているときは決めた長さのまま
    nonisolated static func shownSeconds(_ base: TimeInterval, pressable: Bool, voiceOver: Bool) -> TimeInterval {
        pressable && voiceOver ? max(base, voiceOverPressableSeconds) : base
    }

    /// 出ている知らせが自分で消えるのを、次の知らせが待つ上限。VoiceOver の間は押せる知らせが長く出るので、その分だけ延ばす
    /// （足す8秒は、写真の列が後から付いて長さが掛け直る分）
    nonisolated static func longestWait(voiceOver: Bool) -> TimeInterval {
        voiceOver ? voiceOverPressableSeconds + 8 : 8
    }
    /// 「元に戻す」を添えた知らせの時間（下書きの「元に戻す」と同じ約6秒・`DraftLibrary.undoSeconds`）
    static let undoDuration: TimeInterval = 6

    /// 知らせに添える「元に戻す」（2026-11-12 判断・トランクの案: 押せばすぐ決まり、取り消しで戻す）。
    /// `run` は戻せたかを返す。戻せなければ `failure` の一言を失敗の知らせで出す（黙って消さない）
    struct Undo {
        let title: String
        var failure: String = L("元に戻せませんでした。電波の届く所でもう一度お試しください",
                                "Couldn\u{2019}t undo. Try again where you have a signal.")
        /// 戻せる時間に終わりがあるとき（管理の削除は8秒後に送る）。VoiceOver の間もこれより長くは出さない
        /// （出したままだと、押しても戻せない「元に戻す」が残る）
        var limit: TimeInterval?
        let run: @MainActor () async -> Bool
    }
    /// 押せる一手の付いた知らせの時間（読んで押すまでの間を取る・1.1.83）
    static let actionDuration: TimeInterval = 6

    @Published private(set) var current: Message?
    /// いまの知らせに添えた「元に戻す」（無ければ nil）。知らせが替わる・消えると一緒に消える
    @Published private(set) var undo: Undo?

    private var hideTask: Task<Void, Never>?
    /// 読み上げの口と、VoiceOver が動いているか（試験では差し替える）
    private let voice: ToastVoice
    /// 出したばかりの知らせの読み上げを待っているもの（試験はこれを待ってから数える）
    private(set) var announcing: Task<Void, Never>?

    init(voice: ToastVoice = .system) {
        self.voice = voice
    }

    /// 知らせで覆ってはいけない所の上端（画面全体の座標・`ToastPlacement`）。地図の札のように、画面の下に押せる物を並べた
    /// 画面が出している間だけ置く。nil ならいつもの所（タブの上）
    ///
    /// 2026-11-20（run 1604・1608 の `testMapSpotCardWishAndTapMapToClose`）: 地図の札の「行きたい」（y 779〜823）の上に、
    /// 押したあとの知らせ（下から 116 の所・2行で約 780〜840）が重なり、もう一度押すと知らせを閉じるだけで「行きたい」が戻らなかった
    @Published var keepClearAbove: CGFloat?

    /// いまの知らせを出しておく長さ（試験が見る）
    private(set) var shownSeconds: TimeInterval = 0

    /// 押せる一手（`actionTitle`・`action`）を付けて出す（1.1.83「カードにする」）。どちらも無ければ知らせだけ。
    /// 1.1.84 のまとめ: 「元に戻す」（`undo`・トランク）と同じ部品に両方を残す。こちらで出すと前の「元に戻す」は消える
    func show(_ text: String, kind: Message.Kind = .success, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        show(text, kind: kind, actionTitle: actionTitle, action: action, secondaryTitle: nil, secondaryAction: nil)
    }

    /// 「行きたい」に入れた知らせ。「見る」で行きたい場所の一覧（マイページの「保存」）へ移る。
    /// `tabMoves` が偽の画面（ストーリーの上のシート）では「見る」が出ないので、付けずに出す（無いボタンを読み上げない）
    func showWished(_ text: String, kind: Message.Kind, tabMoves: Bool = true) {
        guard tabMoves else { return show(text, detail: nil, kind: kind, seconds: Self.actionDuration) }
        show(text, kind: kind, actionTitle: L("見る", "View")) { TabRouter.shared.openMyPage(.saved(.places)) }
        current?.actionMovesTab = true
    }

    /// 2行で出す（札 #710 の案1・7）。1行目は太い字、2行目（`detail`）は小さな字。空の2行目は出さない。
    /// `seconds` を渡すと出しておく長さを替える（ストーリーの「送っています」・`StoryUploadNotice.sendingSeconds`）
    func show(_ text: String, detail: String?, kind: Message.Kind = .success, tag: Tag? = nil,
              seconds: TimeInterval? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        show(text, kind: kind, actionTitle: actionTitle, action: action, secondaryTitle: nil, secondaryAction: nil)
        guard let message = current, message.text == text.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        if let seconds { scheduleHide(max(1, seconds)) }
        let line = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var next = message
        if !line.isEmpty { next.detail = line }
        next.tag = tag
        if next != message { current = next }
    }

    /// 2つの一手を付けて出す（札 #630: 「新規登録」と「ログイン」）。2つ目は1つ目と一緒のときだけ出す。
    /// 別の口にしてあるのは、上の口を後ろの閉じ括弧（trailing closure）で呼ぶ所が2つ目の一手に結び付かないため
    func show(_ text: String, kind: Message.Kind, actionTitle: String?, action: (() -> Void)?,
              secondaryTitle: String?, secondaryAction: (() -> Void)?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 空の知らせは出さない（何も伝えない帯が画面を覆う）
        guard !trimmed.isEmpty else { return }
        let hasFirst = actionTitle != nil && action != nil
        let hasSecond = hasFirst && secondaryTitle != nil && secondaryAction != nil
        current = Message(id: UUID(), text: trimmed, kind: kind,
                          actionTitle: hasFirst ? actionTitle : nil, action: hasFirst ? action : nil,
                          secondaryTitle: hasSecond ? secondaryTitle : nil, secondaryAction: hasSecond ? secondaryAction : nil)
        undo = nil
        scheduleHide(current?.action == nil ? Self.duration : Self.actionDuration)
        announce()
    }

    /// 「元に戻す」を添えて出す（約6秒）。押すと `run` を1回だけ流して知らせを消す
    func show(_ text: String, kind: Message.Kind = .success, undo: Undo?) {
        show(text, kind: kind, seconds: undo == nil ? Self.duration : Self.undoDuration, undo: undo)
    }

    /// 出す時間を決めて「元に戻す」を添える（部品箱の「付けました　元に戻す」は 3 秒・札 #711。続けて押す画面なので短く）
    func show(_ text: String, kind: Message.Kind = .success, seconds: TimeInterval, undo: Undo?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 空の知らせは出さない（何も伝えない帯が画面を覆う）
        guard !trimmed.isEmpty else { return }
        current = Message(id: UUID(), text: trimmed, kind: kind)
        self.undo = undo
        scheduleHide(max(1, seconds))
        announce()
    }

    /// 出した知らせを VoiceOver で1回読み上げる（2026-12-28）。
    ///
    /// 🔴 **送るのはここだけ。** 知らせの部品（`ToastOverlay`）はシートにも重なっていて、部品の側で送ると同じ知らせを
    /// 二度読む。`show` を呼ぶ画面も、同じ文を自分で送らない。
    ///
    /// 少し待ってから、そのとき出ている中身で組み立てる。押したボタンの読み上げに消されないためと、1行で出してから
    /// 2行目を足す作り（`show(_:detail:)`・`updateDetail`）でも1回にするため。待っている間に別の知らせに替わったら、
    /// 新しい方だけを読む。下ろされたら読まない
    private func announce() {
        announcing?.cancel()
        announcing = nil
        guard voice.isRunning() else { return }
        announcing = Task { [weak self, wait = voice.wait] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled, let self, let message = self.current else { return }
            self.voice.speak(Self.spoken(message, undoTitle: self.undo?.title))
        }
    }

    /// 読み上げる文。1行目、2行目、押せるボタンの名前の順
    nonisolated static func spoken(_ message: Message, undoTitle: String?) -> String {
        var parts = [message.text]
        if let detail = message.detail { parts.append(detail) }
        // 1つの知らせに出るのは「元に戻す」か一手のどちらか（`ToastOverlay` と同じ選び方）
        let buttons = undoTitle.map { [$0] } ?? [message.actionTitle, message.secondaryTitle].compactMap { $0 }
        if !buttons.isEmpty {
            let names = buttons.map { L("「\($0)」", $0) }.joined(separator: L("と", " and "))
            parts.append(L("\(names)のボタンがあります", buttons.count > 1 ? "\(names) buttons available" : "\(names) button available"))
        }
        // 文の終わりの印が付いている文には重ねない
        return parts.dropFirst().reduce(parts[0]) { said, next in
            let ended = said.last.map { "。.!?！？".contains($0) } ?? true
            return said + (ended ? L("", " ") : L("。", ". ")) + next
        }
    }

    private func scheduleHide(_ base: TimeInterval) {
        let seconds = min(undo?.limit ?? .infinity, Self.shownSeconds(base, pressable: undo != nil || current?.action != nil,
                                                            voiceOver: voice.isRunning()))
        shownSeconds = seconds
        // **前の消し時計を止める。** 止めないと、2つ目を出した直後に
        // 1つ目の時計が来て**すぐ消える**
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.current = nil
            self?.undo = nil
        }
    }

    /// 出ている投稿の知らせに、その県の写真の列を足す（頁32 下の案8）。知らせはすぐ出し、列は読めたら足す
    /// （列を待って「投稿しました」を遅らせない）。もう消えていた・別の知らせに替わっていたら何もしない。
    /// 列が出たら、見終わるまで少し長く出しておく（`shelfDuration`）
    func attach(_ shelf: PostedShelf, toTagged tag: Tag) {
        guard var message = current, message.tag == tag, message.shelf == nil, undo == nil else { return }
        message.shelf = shelf
        current = message
        scheduleHide(Self.shelfDuration)
    }

    /// 出ている知らせがこの印のときだけ、2行目を替える（ストーリーの「2本中1本目」→「2本中2本目」）。
    /// 同じ知らせのまま替える（出し直すと消えて出る動きが見える）。消し時計は替えない。
    /// 押して下ろした・別の知らせに替わった後は何もしない（下ろした知らせを出し直さない）
    func updateDetail(_ detail: String?, tagged tag: Tag) {
        guard var message = current, message.tag == tag else { return }
        let line = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        message.detail = line.isEmpty ? nil : line
        if message != current { current = message }
    }

    /// 列を足した知らせを出しておく長さ（列が滑り込み、数が上がるのを見終わるまで）
    static let shelfDuration: TimeInterval = 5

    func dismiss() {
        hideTask?.cancel()
        announcing?.cancel()
        current = nil
        undo = nil
    }

    /// 出ている知らせがこの字のときだけ下ろす（札 #628: 「投稿しました」の1枚を出したとき、同じ投稿の知らせだけを下ろす。
    /// 別の投稿の「送れませんでした　もう一度」などは残す）
    func dismiss(ifShowing text: String) {
        guard current?.text == text else { return }
        dismiss()
    }

    /// 出ている知らせがこの印のときだけ下ろす（文が場所で替わっても下ろせる・`Tag`）
    func dismiss(tagged tag: Tag) {
        guard current?.tag == tag else { return }
        dismiss()
    }

    /// 「元に戻す」を押した。知らせを消してから戻す（続けて押しても1回だけ）。
    /// 戻せなかったら失敗の知らせで一言（2026-11-12 判断・確かめ役の指摘: 失敗が伝わらなかった）
    func performUndo() async {
        guard let undo else { return }
        dismiss()
        if !(await undo.run()) { show(undo.failure, kind: .failure) }
    }
}

/// 知らせの読み上げの口（`ToastCenter`）。試験では送った文を控える物に差し替える
struct ToastVoice: Sendable {
    /// VoiceOver が動いているか
    var isRunning: @MainActor @Sendable () -> Bool
    /// 送るまでの待ち（秒）。押したボタンの読み上げや、シートが閉じて焦点が移るときの読み上げと重なると、消えることがある
    var wait: TimeInterval = 0.7
    /// 読み上げに送る
    var speak: @MainActor @Sendable (String) -> Void

    static let system = ToastVoice(isRunning: { UIAccessibility.isVoiceOverRunning },
                                   speak: { UIAccessibility.post(notification: .announcement, argument: $0) })
}

/// 知らせを出す高さ（下からの余白）。いつもはタブの上（116）。覆ってはいけない所があれば、その上端より 8 上に出す
enum ToastPlacement {
    static let base: CGFloat = 116
    static let gap: CGFloat = 8
    /// 会話を開くシートの中（`sheetToasts`）。タブが無い分だけ低く、会話の欄（44 と上下の余白）には重ねない
    static let aboveSheetBar: CGFloat = 84

    static func bottomPadding(containerMaxY: CGFloat, keepClearAbove: CGFloat?) -> CGFloat {
        guard let top = keepClearAbove, top.isFinite, top > 0, top < containerMaxY else { return base }
        return max(base, containerMaxY - top + gap)
    }
}

// MARK: - 知らせを出すだけの画面（見張らない）

/// 知らせを**出すだけ**の画面が使う口（2026-12-13 判断・軽量化）。
///
/// `@EnvironmentObject` で受けると、知らせが出るときと消えるときに、その画面がまるごと描き直される。
/// 知らせの中身（`current`・`undo`・`keepClearAbove`）を画面で読むのは `ToastOverlay` と `KeepsToastsAbove` だけで、
/// ほかの約60画面は `show` を呼ぶだけだった。開いている重い画面（マイページ、写真の詳細、ホームのいいね）が、
/// 知らせのたびに全部組み直されていた。
///
/// 同じ1つの `ToastCenter` を環境の値（参照）で渡す。参照は変わらないので、知らせが替わっても描き直さない。
/// 使い方は今までと同じ（`toasts.show(...)`）。中身を画面で読む所は `@EnvironmentObject` のまま
@propertyWrapper
struct ToastSender: DynamicProperty {
    @Environment(\.toastCenter) private var center

    init() {}

    var wrappedValue: ToastCenter {
        // `@EnvironmentObject` と同じく、配り忘れは起動で止める（黙って知らせを捨てない）
        guard let center else { fatalError("ToastCenter が環境に配られていません（.environment(\\.toastCenter, …)）") }
        return center
    }
}

private struct ToastCenterKey: EnvironmentKey {
    static let defaultValue: ToastCenter? = nil
}

extension EnvironmentValues {
    /// 知らせの置き場（`ToastSender` が読む）。`.environmentObject(toasts)` と一緒に配る
    var toastCenter: ToastCenter? {
        get { self[ToastCenterKey.self] }
        set { self[ToastCenterKey.self] = newValue }
    }
}

// MARK: - 知らせに覆わせない帯

/// 画面の下に押せる帯を置いた画面が、知らせ（`ToastOverlay`）をその帯の上に出すための口（2026-12-16 判断・頁28 案4）。
/// 帯の上端（画面全体の座標）を測り、出ている間だけ `ToastCenter.keepClearAbove` に置く。消えたら、自分が置いた値の
/// ときだけ外す（地図の札など、ほかの画面が置いた値は残す）。ほかの画面が離れるときに外した値は、出ている間は置き直す。
/// 探すの下の欄（`SearchBottomField`）と、道の駅のスタンプ帳の「スタンプを撮る」の帯が使う
struct KeepsToastsAbove: ViewModifier {
    @EnvironmentObject private var toasts: ToastCenter
    /// この帯が知らせの「覆わない所」に置いた上端
    @State private var keptTop: CGFloat?
    @State private var measured: CGFloat?
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
                measured = top
                keep(top)
            }
            .onAppear {
                visible = true
                if let measured { keep(measured) }
            }
            .onDisappear {
                visible = false
                if let keptTop, toasts.keepClearAbove == keptTop { toasts.keepClearAbove = nil }
                keptTop = nil
            }
            .onChange(of: toasts.keepClearAbove) { _, now in
                if visible, now == nil, let keptTop { toasts.keepClearAbove = keptTop }
            }
    }

    private func keep(_ top: CGFloat) {
        guard visible, top.isFinite, top > 0 else { return }
        keptTop = top
        if toasts.keepClearAbove != top { toasts.keepClearAbove = top }
    }
}

extension View {
    /// 知らせをこの帯の上に出す（`KeepsToastsAbove`）
    func keepsToastsAbove() -> some View { modifier(KeepsToastsAbove()) }
}
