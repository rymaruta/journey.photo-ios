import Foundation

/// **ストーリーを作る画面の、写真の右端の丸3つ**（案6・2026-12-21 owner 承認）。
///
/// owner「下の方にボタンあるせいで写真の全体像見るときに邪魔かも」「この辺のボタンたくさんあって嫌だ」
/// 「でもボタン多すぎるな」（2026-12-21）。前は写真の下に名前つきの札が4つ（`StoryTool`）と
/// 「フォロワー ⌄」「シェアする」の2段、右上に「フィルター」「描く」「…」が並んでいた。
/// いまは右の丸3つ（文字・足す・整える）にまとめ、足す・整えるは押した時だけ名前つきの一覧で開く。
/// 下は「シェアする」1つ、見せる相手と下書き保存は上の段（`StoryComposerView.topBar`）。
///
/// **何を出すかの決め方はここだけ**（SwiftUI に触らない）。画面はこの値を描くだけにして、
/// Linux の単体テスト（`StoryComposeRailTests`）で出し分けを見張る。
enum StoryComposeRail {

    // MARK: 寸法（板 P41StoryComposeFew）

    /// 丸の大きさ（板 40）。押せる所は 44 まで広げる（`WebTheme.minTapTarget`）
    static let circle: CGFloat = 40
    /// 丸の見た目の間（板 8）
    static let spacing: CGFloat = 8

    /// 並べるときの間。丸は押せる所（`tapTarget`・44）の真ん中に描くので、見た目の間が板の 8 になるよう、
    /// 押せる所の余り（上下 2 ずつ）を引く（引かないと見た目が 12 空いた・2026-12-21 のレビュー）
    static func stackSpacing(tapTarget: CGFloat) -> CGFloat {
        max(0, spacing - max(0, tapTarget - circle))
    }
    /// 列の上端（安全域の上端から）。上の段（高さ 44＋上 2）の下に 14 空ける（板は上の段 52〜96・列 116）
    static let railTop: CGFloat = 60
    /// 写真の右端の暗がりの幅と濃さ（板 96・黒 32%）。白い丸を明るい写真の上でも読めるように
    static let edgeShadeWidth: CGFloat = 96
    static let edgeShadeOpacity = 0.32

    /// 写真の下に残す帯の高さ。**見る画面の足元と同じ**（`StoryViewerMetrics.footerHeight`）——
    /// 作る画面の写真の枠を、見る人に届く枠と同じにする（2026-12-21 判断）。
    /// 知らせの文（読み込めなかった等）はこの帯に足さず、写真の下の方に重ねて出す（帯の高さを変えない）
    static let footerHeight: CGFloat = StoryViewerMetrics.footerHeight
    /// 写真の下の方に重ねる案内と知らせの並びの下端（写真の下端から）。左下の写真の並び（下 20＋高さ 56）の上
    static let notesBottom: CGFloat = 92

    // MARK: 上の段の置き場所

    /// 上の段（✕・「フォロワーへ ⌄」・「下書きに保存」）をどこに置くか。
    /// 2026-12-21 判断: **写真の上の暗がりに重ねる**（見る画面も同じ所に見出しを重ねる＝写真の枠が揃う）。
    /// owner に確かめている途中なので、黒い帯に分けて写真の上に置く形にも、この1か所を替えれば移れる
    enum TopBarPlacement: Equatable {
        /// 写真の上端から敷き、上の暗がりの上に重ねる（見る画面と同じ枠）
        case overPhoto
        /// 黒い帯に置き、写真はその下から（写真の枠は見る画面より縦が短くなる）
        case aboveFrame
    }

    static let topBarPlacement: TopBarPlacement = .overPhoto

    // MARK: 丸3つ

    enum Item: CaseIterable, Equatable {
        case text, add, adjust

        /// SF Symbols の名前
        var symbol: String {
            switch self {
            case .text: return "textformat"
            case .add: return "plus"
            case .adjust: return "slider.horizontal.3"
            }
        }

        /// 読み上げの名前（絵だけなので必ず付ける）
        var accessibilityLabel: String {
            switch self {
            case .text: return L("文字", "Text")
            case .add: return L("追加", "Add")
            case .adjust: return L("編集", "Edit")
            }
        }

        /// 読み上げの補い（開くと何が出るか）
        var accessibilityHint: String {
            switch self {
            case .text: return L("写真の上に文字を書くか、写真の下にひとことを書くかを選びます",
                                 "Choose to add text on the photo or write a caption below it")
            case .add: return L("スタンプ、曲、撮影地、描く", "Stickers, song, place, draw")
            case .adjust: return L("フィルター、表示時間など", "Filters, duration and more")
            }
        }

        /// UI テストの名前
        var identifier: String {
            switch self {
            case .text: return "story.rail.text"
            case .add: return "story.rail.add"
            case .adjust: return "story.rail.adjust"
            }
        }
    }

    // MARK: 「文字」を押したときの選択肢

    enum TextChoice: CaseIterable, Equatable {
        /// 写真の上に動かせる文字を置く（前の「文字」の札と同じ）
        case placeOnPhoto
        /// 写真の下のひとこと（前の「…」の「ひとことを書く／直す」と同じ）
        case caption

        /// 選択肢の言葉。ひとことが入っていれば「ひとことを直す」（前の「…」と同じ言い方）
        func title(captionEmpty: Bool) -> String {
            switch self {
            case .placeOnPhoto: return L("文字を書く", "Add text")
            case .caption: return captionEmpty ? L("ひとことを書く", "Write a caption")
                                               : L("ひとことを直す", "Edit caption")
            }
        }

        var identifier: String {
            switch self {
            case .placeOnPhoto: return "story.text.onPhoto"
            case .caption: return "story.text.caption"
            }
        }
    }

    static let textChoiceTitle = L("文字", "Text")

    /// 選んでから開くまで待つ時間。**選択肢が閉じ切ってから開く**——閉じる動きの最中に打つ画面を開くと、
    /// キーボードが出ないことがある（トレイの `pendingPick`・前の「…」の「ひとことを書く」と同じ理由・同じ 350ms）。
    /// 文字を書くときも、ひとことを書くときも同じ
    static func openDelay(after choice: TextChoice) -> Duration {
        switch choice {
        case .placeOnPhoto, .caption: return .milliseconds(350)
        }
    }

    /// 待ち明けに写真の上の文字を開いてよいか。待つ間に別の物を打ち始めていない・押したときと同じ1枚のときだけ
    static func opensAfterWait(typing: Bool, pressedShot: UUID?, currentShot: UUID?) -> Bool {
        !typing && pressedShot != nil && pressedShot == currentShot
    }

    // MARK: 上の段の「下書きに保存」

    enum SaveDraftState: Equatable {
        /// 押せる
        case enabled
        /// 押せない（薄く・押しても何も起きない）。読み込み中・写真が無い・残すと決めた下書きがある間（前と同じ）
        case disabled
        /// 押せない理由がある（薄く出し、押すと理由を知らせる）。**押せない理由が見えない物を置かない**
        /// ——前は名前に「（動画が入っていると保存できません）」と出していた（2026-12-21 のレビュー）
        case explains(String)
    }

    static let videoDraftNote = L("動画が入っていると、下書きに保存できません",
                                  "You can't save a draft while a video is included")

    /// 前の「…」の「下書きに保存」と同じ条件（`prepared == nil || !canSaveDraft || loadingPicks > 0` で押せない）。
    /// そのうち動画だけは、押すと理由を出す
    static func saveDraftState(hasPhoto: Bool, hasVideo: Bool, keepsOtherDraft: Bool, loading: Bool) -> SaveDraftState {
        if !hasPhoto || loading { return .disabled }
        if hasVideo { return .explains(videoDraftNote) }
        if keepsOtherDraft { return .disabled }
        return .enabled
    }

    // MARK: 「追加」の一覧

    /// 一覧の絵。**意味の合う SF Symbols が無いもの（スタンプ）だけ、アプリの絵を使う**（2026-12-22 owner
    /// 「スタンプ、曲、撮影地などのアイコンはもっと適したアイコンあるとおもう」）
    enum Icon: Equatable {
        /// SF Symbols の名前
        case system(String)
        /// `Assets.xcassets` の絵の名前（型抜き・地の色に染まる）
        case asset(String)
    }

    enum AddItem: CaseIterable, Equatable {
        case sticker, song, place, draw

        var title: String {
            switch self {
            case .sticker: return StoryTool.sticker.label
            case .song: return StoryTool.song.label
            case .place: return StoryTool.place.label
            case .draw: return L("描く", "Draw")
            }
        }

        var icon: Icon {
            switch self {
            case .sticker: return StoryTool.sticker.icon
            case .song: return StoryTool.song.icon
            case .place: return StoryTool.place.icon
            // 鉛筆と線（前の「丸の中のペン先」は、何をする物か読み取れなかった）
            case .draw: return .system("pencil.and.scribble")
            }
        }

        /// 読み上げの補い。描くは指でなぞるので、読み上げでは描けないことと、描かずに進めることを言う
        /// （前の上の「描画」の丸と同じ説明）
        var accessibilityHint: String? {
            switch self {
            case .draw: return L("指でなぞって写真に描きます。読み上げの操作では描けませんが、描かなくても投稿できます",
                                 "Draw on the photo with your finger. This can't be done with VoiceOver, but you can post without drawing")
            case .sticker, .song, .place: return nil
            }
        }

        /// UI テストの名前。描くは前の上の丸と同じ名前を引き継ぐ
        var identifier: String {
            switch self {
            case .sticker: return "story.addMenu.sticker"
            case .song: return "story.addMenu.song"
            case .place: return "story.addMenu.place"
            case .draw: return "story.drawButton"
            }
        }
    }

    struct AddRow: Equatable {
        let item: AddItem
        /// 入れてあるか（前の名前つきの札の「追加済み」と同じ判定・`StoryTool.isUsed`。描くは線があるか）
        let added: Bool

        /// 名前の右（下）に小さく出す一言
        var note: String? { added ? Self.addedNote : nil }

        /// 読み上げ（「曲、追加済み」）。前の名前つきの札と同じ言い方
        var accessibilityLabel: String {
            added ? L("\(item.title)、追加済み", "\(item.title), added") : item.title
        }

        static let addedNote = L("追加済み", "Added")
    }

    /// 「追加」の一覧。並びはいつも スタンプ・曲・撮影地・描く
    static func addRows(overlays: [TextOverlay], hasVote: Bool, hasSong: Bool, location: String,
                        hasInk: Bool) -> [AddRow] {
        AddItem.allCases.map { item in
            let added: Bool
            switch item {
            case .sticker: added = StoryTool.isUsed(.sticker, overlays: overlays, hasVote: hasVote,
                                                    hasSong: hasSong, location: location)
            case .song: added = StoryTool.isUsed(.song, overlays: overlays, hasVote: hasVote,
                                                 hasSong: hasSong, location: location)
            case .place: added = StoryTool.isUsed(.place, overlays: overlays, hasVote: hasVote,
                                                  hasSong: hasSong, location: location)
            case .draw: added = hasInk
            }
            return AddRow(item: item, added: added)
        }
    }

    // MARK: 「編集」の一覧

    enum AdjustRow: Equatable {
        /// フィルター（`active` はかけているか）
        case filter(active: Bool)
        /// 表示秒数（写真のとき）。右に今の秒数
        case duration(seconds: Int)
        /// 動画を切り取る（動画のとき・表示秒数の代わり）。右に今の長さ
        case trim(length: String)
        /// 写真の合わせ方を戻す（写真を拡大・移動・回転したときだけ）
        case resetFraming

        var title: String {
            switch self {
            case .filter: return L("フィルター", "Filters")
            case .duration: return L("表示時間", "Duration")
            case .trim: return L("動画を切り取る", "Trim video")
            case .resetFraming: return L("写真を元に戻す", "Reset photo")
            }
        }

        var symbol: String {
            switch self {
            case .filter: return "camera.filters"
            case .duration: return "timer"
            case .trim: return "scissors"
            case .resetFraming: return "arrow.counterclockwise"
            }
        }

        /// 名前の右（下）に出す今の値
        var note: String? {
            switch self {
            case .filter(let active): return active ? L("使用中", "On") : nil
            case .duration(let seconds): return L("\(seconds)秒", "\(seconds)s")
            case .trim(let length): return length
            case .resetFraming: return nil
            }
        }

        var identifier: String {
            switch self {
            case .filter: return "story.filterButton"
            case .duration: return "story.adjust.duration"
            case .trim: return "story.adjust.trim"
            case .resetFraming: return "story.adjust.resetFraming"
            }
        }
    }

    /// 「編集」の一覧。前の右上の「フィルター」と「…」の中身（表示秒数／切り取り・合わせ方を戻す）と同じ出し分け:
    ///  - 写真なら表示秒数、動画なら切り取り（動画の長さは動画で決まる・札 #500）
    ///  - 合わせ方を戻すのは、写真で、合わせ方を変えたときだけ
    /// - Parameter videoLength: 動画の1本ならその長さの言葉（`StoryVideoClip.durationLabel`）。写真なら nil
    static func adjustRows(videoLength: String?, durationSec: Int, framingIsIdentity: Bool,
                           filterActive: Bool) -> [AdjustRow] {
        var rows: [AdjustRow] = [.filter(active: filterActive)]
        if let videoLength {
            rows.append(.trim(length: videoLength))
        } else {
            rows.append(.duration(seconds: durationSec))
            if !framingIsIdentity { rows.append(.resetFraming) }
        }
        return rows
    }
}
