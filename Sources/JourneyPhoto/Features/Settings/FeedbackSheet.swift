import PhotosUI
import SwiftUI
import UIKit

/// 意見を送る（札 #546・2026-11-11 owner 承認「フォームまかせる」「形式は自由記述」）。
///
/// **書いて送るだけ**: 開く → 書く → 送る（押す回数 3）。自由に書く欄1つが主で、👍／👎・種類の選択は置かない。
/// 「写真を添える」「返事が欲しい」は任意で、欄の下に小さな文字のボタンとして控えめに置く（押さなくても送れる）。
///
/// 形は通報のシート（板 v2 Report・`ReportSheet`）にそろえた: 左寄せの明朝の題と右の ×、
/// 欄は `JPField`、下に固定した主ボタン（写真の無い画面＝真鍮の塗りに墨・`JPPillStyle.main(onPhoto: false)`）。
///
/// 送ったら閉じて「届きました」。**圏外なら下書きに残して閉じ、つながったら送る**（`FeedbackOutbox`）——
/// 書いたものを失わせない・送れるまで待たせない。送り直しても届かない理由で断られたときは、シートに理由を出して閉じない。
///
/// 2026-11-14 判断（1.1.91）: **断られても本文を失わせない。** 下書きは理由を付けて残し（`FeedbackOutbox.Outcome.held`）、
/// 欄の中身もそのまま、理由の下の主ボタンが「もう一度送る」になる（押す回数 1）。閉じても、次に開いたら欄に戻る。
/// 自動の送り直しには乗せない（同じ理由で断られ続ける）。要らなければ欄を空にして閉じれば消える。
struct FeedbackSheet: View {
    /// 書く欄の名前。Web の意見の欄（`app/feedback/page.tsx`）と同じ「ご意見」（2026-12-21。前は「内容」で Web と割れていた）
    nonisolated static var fieldTitle: String { L("ご意見", "Your feedback") }


    /// どの画面から開いたか（英数字の短い名前。サーバーの `screen`）
    let screen: String

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var wantsReply = false
    /// 前回アプリが前に居るまま終わったときの記録（`ExitTrail`・札 #596・2026-11-14）。あるときだけ「添える」を出す
    @State private var exitTrail: String?
    /// 記録を添えるか（**既定は添える**。中身は下に小さく見せ、押せば外せる）
    @State private var attachesTrail = true
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var preview: UIImage?
    @State private var isPreparingPhoto = false
    @State private var isSending = false
    @State private var errorMessage: String?
    /// 断られて残っている下書きの id（あれば、送るときに同じ id で送り直す＝サーバーでは1件のまま）
    @State private var heldId: String?
    /// 添える記録の中身（言葉を合わせる）
    @State private var trailContents: ExitTrail.Contents?
    /// 書いた文があるまま閉じるときの確かめ（`unsavedCloseGuard`）
    @State private var confirmClose = false
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSend: Bool { !trimmed.isEmpty && !isSending && !isPreparingPhoto }

    /// 閉じるときの扱い（`UnsavedLeave`）。2026-12-21 判断（細かい直し 5）: 書いた文があるまま「閉じる」や下へ払うと、
    /// 確かめなしに消えていた。**断られて残っている下書き（`heldId`）は閉じても残る**（`keepOrForgetHeld`）ので確かめない
    nonisolated static func leave(text: String, heldId: String?, isSending: Bool) -> UnsavedLeave {
        let typed = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return UnsavedLeave.decide(hasChanges: typed && heldId == nil, isSaving: isSending)
    }

    private var leave: UnsavedLeave { Self.leave(text: text, heldId: heldId, isSending: isSending) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    // 2026-12-10 判断（設定の案 A）: 欄の名前は「内容」（12行まで広がり長く書けるのに「ひとこと」は短い文を思わせた）
                    JPField(Self.fieldTitle, multiline: true) {
                        JPTextField(L("困ったこと、欲しい機能など、自由にどうぞ",
                                    "Anything you got stuck on or would like to see"),
                                  text: $text, axis: .vertical)
                            .lineLimit(5...12)
                            .focused($focused)
                            // サーバーと同じ上限で止める（黙って切らない・数え方は UTF-16）
                            .onChange(of: text) { old, new in
                                let kept = PostLimits.limited(old: old, new: new, limit: FeedbackService.textMax)
                                if kept != new { text = kept }
                            }
                            .accessibilityIdentifier("feedback.text")
                    }
                    // 上限の手前で残りを出す（黙って打てなくならない・2026-12-21 細かい直し 10）
                    RemainingCount(text: text, limit: FeedbackService.textMax)
                    extras
                }
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.xs)
                .padding(.bottom, JPSpace.gutter)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        // 書いた文があれば、下へ払っても「閉じる」と同じ確かめを出す（送っている間は今までどおり閉じさせない）
        .unsavedCloseGuard(leave, isPresented: $confirmClose,
                           title: L("書いた内容を消して閉じますか？", "Close without sending?"),
                           canSave: false,
                           saveTitle: "",
                           discardTitle: L("送らずに閉じる", "Close without sending"),
                           message: L("閉じると、書いた内容は残りません。", "If you close, what you wrote will be lost."),
                           onSave: {},
                           onDiscard: { dismiss() })
        .safeAreaInset(edge: .bottom) { footer }
        .background(WebTheme.sheet)
        .presentationBackground(WebTheme.sheet)
        .preferredColorScheme(.dark)
        // 開いたらすぐ書ける（押す回数を増やさない）
        .onAppear {
            focused = true
            loadTrail()
            restoreHeld()
        }
        .onDisappear(perform: keepOrForgetHeld)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
    }

    private var header: some View {
        // 閉じるは左上のシートの「閉じる」（2026-11-13 owner 承認・#187。前は右上のガラスの ×）
        HStack(spacing: JPSpace.s) {
            SheetCloseButton(onContent: true, action: {
                if leave == .confirm { confirmClose = true } else { dismiss() }
            })
            .disabled(isSending)
            Text(L("意見を送る", "Send feedback"))
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .padding(.leading, JPSpace.s)
        .padding(.trailing, JPSpace.l)
        .padding(.top, JPSpace.s)
    }

    /// 任意の2つ（写真を添える・返事が欲しい）。**控えめな文字のボタン**（13・text-2・当たり 44。2026-12-10 に 12 から 13 へ）。
    /// 返事が欲しいは**ログインしている人だけ**（宛先の無い人に返事を約束しない）
    private var extras: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let preview {
                HStack(spacing: JPSpace.s) {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                        .accessibilityLabel(L("添えた写真", "Attached photo"))
                    Button {
                        photo = nil
                        self.preview = nil
                        photoItem = nil
                    } label: {
                        Text(L("写真を外す", "Remove photo"))
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                            .frame(minHeight: WebTheme.minTapTarget)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSending)
                    .accessibilityIdentifier("feedback.removePhoto")
                }
            } else {
                // 見出しの閉包はメインアクタの外で作られる（Xcode 27）ので、画面の値は先に写す（2026-11-25 Swift 6）
                let preparing = isPreparingPhoto
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(preparing ? L("写真を準備しています…", "Preparing photo…") : L("写真を添える（任意）", "Attach a photo (optional)"),
                          systemImage: "photo")
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .frame(minHeight: WebTheme.minTapTarget)
                }
                .disabled(isSending || isPreparingPhoto)
                .accessibilityIdentifier("feedback.attachPhoto")
            }
            if auth.userId != nil {
                Button { wantsReply.toggle() } label: {
                    Label(L("返事が欲しい（任意）", "I'd like a reply (optional)"),
                          // 選んだら真鍮の印（黒地の上の合図・形でも伝える）
                          systemImage: wantsReply ? "checkmark.circle.fill" : "circle")
                        .font(JPFont.footnote)
                        .foregroundStyle(wantsReply ? WebTheme.accent : WebTheme.text2)
                        .frame(minHeight: WebTheme.minTapTarget)
                }
                .buttonStyle(.plain)
                .disabled(isSending)
                .accessibilityAddTraits(wantsReply ? .isSelected : [])
                .accessibilityIdentifier("feedback.wantsReply")
            }
            // 前回アプリが途中で終わったときの記録（札 #596）。**何を送るかを字で見せる**（写真・端末の識別子は入っていない）
            if let exitTrail {
                Button { attachesTrail.toggle() } label: {
                    Label(Self.trailLabel(trailContents),
                          systemImage: attachesTrail ? "checkmark.circle.fill" : "circle")
                        .font(JPFont.footnote)
                        .foregroundStyle(attachesTrail ? WebTheme.accent : WebTheme.text2)
                        .frame(minHeight: WebTheme.minTapTarget)
                }
                .buttonStyle(.plain)
                .disabled(isSending)
                .accessibilityAddTraits(attachesTrail ? .isSelected : [])
                .accessibilityIdentifier("feedback.exitTrail")
                if attachesTrail {
                    Text(exitTrail)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("feedback.exitTrail.text")
                }
            }
        }
    }

    /// 添える記録の長さの上限（意見の本文の上限 1000 のうち）。本文が長いときは本文の残りに収める（`FeedbackSheet.body(text:trail:)`）
    nonisolated static let trailLimit = 400

    /// 送る本文（書いたもの＋添える記録）。**サーバーの上限（`FeedbackService.textMax`）を超えない**——記録の方を切る
    nonisolated static func body(text: String, trail: String?) -> String {
        guard let trail, !trail.isEmpty else { return text }
        let room = FeedbackService.textMax - text.utf16.count - 2
        guard let fitted = fit(trail, room: room) else { return text }
        return text + "\n\n" + fitted
    }

    /// 断られて下書きに残した回。記録は消さずに次に添えられるよう残す
    private static func isHeld(_ outcome: FeedbackOutbox.Outcome) -> Bool {
        if case .held = outcome { return true }
        return false
    }

    /// 「添える」の言葉（中身に合わせる。何を送るかは下に字で見せる）
    nonisolated static func trailLabel(_ contents: ExitTrail.Contents?) -> String {
        switch contents {
        case .feedback:
            return L("前回送れなかったときの記録を添える", "Attach a note about the last time sending failed")
        case .signOut:
            // ログアウトした時と道（札 #617・`ExitTrail.keepSignOut`）
            return L("ログアウトしたときの記録を添える", "Attach a note about when you were signed out")
        case .both:
            return L("前回の不具合の記録を添える", "Attach notes about the last problems")
        case .exit, .none:
            return L("前回アプリが途中で終わった記録を添える", "Attach a note about the last time the app quit unexpectedly")
        }
    }

    /// 送る下書きを組む。**断られて残っている下書きがあれば同じ id で**（`feedback.ts` の冪等の鍵。
    /// 断られたと見えて実は届いていた回でも、二重にならない）
    nonisolated static func draft(typed: String, trail: String?, screen: String, wantsReply: Bool,
                                  userId: String?, heldId: String?) -> FeedbackDraft {
        let body = body(text: typed, trail: trail)
        if let heldId, FeedbackOutbox.isValidId(heldId) {
            return FeedbackDraft(id: heldId, text: body, screen: screen, wantsReply: wantsReply,
                                 userId: userId, typed: typed)
        }
        return FeedbackDraft(text: body, screen: screen, wantsReply: wantsReply, userId: userId, typed: typed)
    }

    nonisolated static func fit(_ text: String, room: Int) -> String? {
        guard room > 0 else { return nil }
        if text.utf16.count <= room { return text }
        var cut = ""
        for character in text {
            if (cut + String(character)).utf16.count > room { break }
            cut.append(character)
        }
        return cut.isEmpty ? nil : cut
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let errorMessage {
                // 失敗の知らせ（危険の色・13pt・丸に！の印・起きた所のすぐ上。板 DesignSystem 06）
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                    Image(systemName: "exclamationmark.circle")
                        .accessibilityHidden(true)
                    Text(errorMessage)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("feedback.error")
            }
            Button {
                Task { await submit() }
            } label: {
                Group {
                    if isSending {
                        HStack(spacing: 8) {
                            ProgressView().tint(WebTheme.accentText)
                            Text(L("送っています…", "Sending…"))
                        }
                    } else if heldId != nil {
                        // 断られて残っている（理由はすぐ上の赤字）。押せば同じ下書きをもう一度送る
                        Text(Labels.Common.sendAgain)
                    } else {
                        Text(L("送る", "Send"))
                    }
                }
                .jpPillButton(JPPillStyle.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityIdentifier("feedback.send")
        }
        .jpBottomBar()
    }

    /// 写真は `ImagePreparer` を通した JPEG だけを送る（位置・撮影情報を落とし、長辺 1920 に縮めたもの）
    private func loadPhoto(_ item: PhotosPickerItem) async {
        isPreparingPhoto = true
        defer { isPreparingPhoto = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                errorMessage = L("写真を読み込めませんでした", "Couldn't load the photo")
                return
            }
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ImagePreparer.prepare(data: data, fileName: "feedback")
            }.value
            guard prepared.data.count <= FeedbackService.photoMaxBytes else {
                errorMessage = L("写真が大きすぎます", "The photo is too large")
                return
            }
            errorMessage = nil
            photo = prepared.data
            preview = UIImage(data: prepared.data)
        } catch {
            errorMessage = L("写真を読み込めませんでした", "Couldn't load the photo")
        }
    }

    private func submit() async {
        guard canSend else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let sendsTrail = attachesTrail && exitTrail != nil
        let draft = Self.draft(typed: trimmed, trail: sendsTrail ? exitTrail : nil, screen: screen,
                               wantsReply: wantsReply, userId: auth.userId, heldId: heldId)
        let outbox = FeedbackOutbox()
        // 断られて残っていた分は、いまの欄の中身で置き換える（外した写真を残さない）
        if let heldId { outbox.remove(heldId) }
        // **先に下書きとして残してから送る**（送っている間に閉じても書いたものが消えない）
        try? outbox.save(draft, photo: photo)
        let service = environment.feedback
        let outcome = await outbox.deliver(draft, currentUserId: auth.userId) { draft, photo, signedIn in
            try await service.send(draft, photo: photo, signedIn: signedIn)
        }
        // 記録は下書きの本文に入った（届いた・あとで送る）。同じ記録を次の意見に2度添えない
        if sendsTrail, !Self.isHeld(outcome) { ExitTrail.clear() }
        // 断られた回だけ、下書きは残ったまま（シートも開いたまま）。ほかは届いた・自動で送る側に渡した
        heldId = Self.isHeld(outcome) ? draft.id : nil
        switch outcome {
        case .sent:
            toasts.show(L("届きました。ありがとうございます", "Received — thank you!"))
            dismiss()
        case .sentWithoutReply:
            // ログインが切れていて、ログインしていない人の口で送った（宛先が無いので返事は約束できない）
            toasts.show(L("届きました。ログインが切れていたため、返事はお約束できません",
                          "Received. You were signed out, so we can't promise a reply."))
            dismiss()
        case .sentWithoutPhoto:
            // 本文は届いている。閉じる（残すと、押し直したときに本文が二重に届く）
            toasts.show(L("内容は届きました。写真は送れませんでした",
                          "Your note arrived, but the photo couldn't be sent."))
            dismiss()
        case .unreachable where connectivity.isOffline:
            toasts.show(L("つながったら送ります", "We'll send it when you're back online"))
            dismiss()
        case .unreachable, .serverBusy:
            // 電波はあるのに届かなかった（サーバーが遠い・混んでいる）。「つながったら」とは言わない
            toasts.show(L("いまは送れませんでした。あとで自動でもう一度送ります",
                          "Couldn't send right now. We'll try again automatically."))
            dismiss()
        case .tomorrow:
            // その日の上限。消さずに残し、次の日に自動で送る
            toasts.show(L("今日はこれ以上送れません。明日、自動で送ります",
                          "You've reached today's limit. We'll send it tomorrow."))
            dismiss()
        case .held(let message):
            errorMessage = message
            // 断られた回の記録（種類・状態・時刻）が増えた。添えるかどうかを見せる
            loadTrail()
        }
    }

    private func loadTrail() {
        exitTrail = ExitTrail.attachment(limit: Self.trailLimit)
        trailContents = ExitTrail.contents()
    }

    /// 前に断られて残っている下書きを欄に戻す（**書いた人が同じときだけ**）
    private func restoreHeld() {
        let outbox = FeedbackOutbox()
        guard heldId == nil, text.isEmpty, let held = outbox.held(for: auth.userId) else { return }
        heldId = held.id
        text = held.typed ?? held.text
        wantsReply = held.wantsReply && auth.userId != nil
        errorMessage = held.rejectedReason
        if let data = outbox.photo(for: held.id) {
            photo = data
            preview = UIImage(data: data)
        }
    }

    /// 閉じたとき: 断られて残っている下書きは、欄を空にしていれば消し、書いてあれば欄の中身に合わせて残す
    private func keepOrForgetHeld() {
        guard let heldId else { return }
        let outbox = FeedbackOutbox()
        if trimmed.isEmpty {
            outbox.remove(heldId)
        } else {
            outbox.updateHeld(heldId, typed: trimmed, wantsReply: wantsReply, photo: photo)
        }
    }
}
