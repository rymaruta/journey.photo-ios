import SwiftUI

extension VisitedMapStyle {
    /// 段の色（0xRRGGBB）→ `Color`。作り方は既存の `ProMarkColors.color` と同じ。Pro の部品ではない
    /// （名前が Pro と紛れるので、行った県の層はこの名前で呼ぶ）
    static func color(_ hex: UInt32) -> Color { ProMarkColors.color(hex) }
}

extension PrefectureMapGeometry {
    /// 同梱の `japan-prefectures.json` から1度だけ作る（入口の札と画面で共有）
    static let bundled: PrefectureMapGeometry? =
        PrefectureMapGeometry.build(shapes: ShareCardMap.loadShapes(resource: "japan-prefectures"))
}

/// 旅の記録の画面（`TravelRecordScreen`）の札「行った県 31/47」（札 #503・提案書 第2版）。押すと専用の画面（`VisitedMapScreen`）。
/// 2026-12-02（札 #794・マイページ案 A）: マイページの見出しの下から、旅の記録の画面へ移した。マイページでは
/// 旅の記録の一行（`TravelSummaryCard`）を押すとこの札のある画面が開く（2026-12-28）
/// 右の薄い絵は**色の段の縮図**（見るだけ。県を押せる地図は画面の中）。
///
/// - 数は端末の記録（`VisitedPrefectureStore`）と、写真で分かった県（`VisitedPhotoPrefectures`・行った県の画面と同じ置き場）を
///   合わせたもの。画面で写真を読み直したら、戻ったときにこの数も新しくなる
///   読み上げは「行った県、31 / 47、スタンプ 12、ボタン」
/// - 形は既存の札と同じ（角 14・行 64・板の `.card`）。数は SF の等幅数字
/// - 記録が 0 でも出す（空の状態と「47県ぜんぶ行った」はこの先の画面にある）
/// - **この数は硬貨・バッジ・家具・Pro にも他人にも関係しない**（本人の記録）
///
/// 2026-11-29 判断（札 #763）: 数の右に「スタンプ 12」（マイページの「スタンプ帳」の荷札をなくし、入口をここへまとめた）。
/// 帳面はこの起動でまだ作っていないときだけ読む（前の荷札と同じ・マイページを開くたびには読まない）
///
/// 2026-12-28 判断: 写真の県はスタンプ帳を待たず、渡された自分の写真から出す（マイページの一行と同じ `readsPhotoPrefectures`）。
/// 読み終えるまでは数の所を骨組み、写真が読めなければ「—」（端末の記録だけの少ない数を先に出さない・マイページの一行と同じ決まり）
struct VisitedMapEntryCard: View {

    /// 読み終えた自分の写真。まだ・読めなかったは nil
    let photos: [Photo]?
    /// 自分の写真が読めなかった
    let failed: Bool

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @ObservedObject private var stamps = StampBookModel.shared
    @ObservedObject private var photoPrefectures = VisitedPhotoPrefectures.shared
    @State private var stored = VisitedPrefectures()
    /// 開いている行った県の画面の箱（`PageBox`）
    @State private var opened: PageBox<TravelPage>?

    /// 札に出す記録（端末の記録に写真の県を重ねる）
    private var record: VisitedPrefectures {
        Self.shown(stored: stored, photoPrefectures: photoPrefectures.prefectures(for: auth.userId))
    }

    /// 端末の記録に写真で分かった県を重ねた、画面に出す記録。マイページの旅の記録の一行（`TravelSummaryCard`）と
    /// この札で同じ数を出す（2026-12-02・写しを作らない）
    nonisolated static func shown(stored: VisitedPrefectures, photoPrefectures: [String]) -> VisitedPrefectures {
        var record = stored
        record.setPhotoPrefectures(photoPrefectures)
        return record
    }

    /// 数の所に出すもの（マイページの一行と同じ決まり）
    private func figure(_ record: VisitedPrefectures) -> TravelSummaryCardModel.Prefectures {
        TravelSummaryCardModel.prefectureFigure(isMine: true, count: record.visitedCount,
                                                read: photoPrefectures.hasRead(for: auth.userId), failed: failed)
    }

    /// 数の字。読み終える前は nil（骨組み）
    nonisolated static func ratio(_ figure: TravelSummaryCardModel.Prefectures) -> String? {
        switch figure {
        case .count(let count): return VisitedMapText.ratio(count)
        case .unknown: return "— / \(VisitedPrefectures.total)"
        case .pending, .hidden: return nil
        }
    }

    nonisolated static func accessibilityLabel(_ figure: TravelSummaryCardModel.Prefectures, stamps: Int?) -> String {
        switch figure {
        case .count(let count): return VisitedMapText.entryAccessibility(count, stamps: stamps)
        case .unknown: return L("行った県、不明", "Prefectures visited, unknown")
        case .pending, .hidden: return L("行った県、読み込み中", "Prefectures visited, loading")
        }
    }

    private var stampCount: Int? {
        guard let book = stamps.book, !book.isEmpty else { return nil }
        return book.stamps.count
    }

    /// 札の縮図の幅と高さ
    nonisolated static let thumbnailSize = CGSize(width: 44, height: 50)

    var body: some View {
        let record = record
        let figure = figure(record)
        Button { opened = .visitedMap(over: opened) } label: {
            HStack(spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(VisitedMapText.title)
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.foreground)
                    // 「47 / 47」と「スタンプ 12」は区切りの記号を使わず、余白で分ける
                    HStack(spacing: JPSpace.s) {
                        if let ratio = Self.ratio(figure) {
                            Text(ratio)
                        } else {
                            JPTextBone(font: JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote), width: 52)
                        }
                        if let stampCount { Text(VisitedMapText.stampCount(stampCount)) }
                    }
                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.text2)
                }
                Spacer(minLength: 0)
                VisitedMapThumbnail(counts: record.counts)
                    .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
                    .accessibilityHidden(true)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, JPSpace.m)
            .frame(maxWidth: .infinity, minHeight: JPHeight.tallRow, alignment: .leading)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, ProfileV2.gutter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(figure, stamps: stampCount))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { opened = .visitedMap(over: opened) }
        .accessibilityIdentifier("profile.visitedMap")
        .boxedDestination(item: $opened, input: TravelPageInput())
        .task(id: auth.userId) {
            stored = Self.load(for: auth.userId)
            await stamps.loadIfNeeded(userId: auth.userId, environment: environment)
        }
        .readsPhotoPrefectures(from: photos, for: auth.userId)
        .onAppear { stored = Self.load(for: auth.userId) }
    }

    /// 札に出す記録。ふだんは端末の記録（`VisitedPrefectureStore`）。
    ///
    /// 2026-11-13 判断: UI テストの見本（`-JPPreviewVisitedMap YES`・Debug のみ・`PreviewSession.visitedMapSeed`）では、
    /// 行った県の画面と同じ見本の 31 県を出す。run 1203 の絵で、画面は見本で 31/47 なのに、札は端末の記録（空）を読んで
    /// 0/47 だった。見本は端末に書かない（画面の `seedForPreview` と同じ）。Release では見本は必ず nil なので製品の動きは変わらない
    nonisolated static func load(for userId: String?, store: VisitedPrefectureStore = VisitedPrefectureStore()) -> VisitedPrefectures {
        if let seed = PreviewSession.visitedMapSeed {
            var record = seed
            record.settleOnOpen()
            return record
        }
        return store.load(for: userId)
    }
}

/// 色の段の縮図（見るだけ）。段ごとの塗りだけで、模様と字は付けない
struct VisitedMapThumbnail: View {

    let counts: [Int]

    var body: some View {
        Canvas { ctx, size in
            guard let geometry = PrefectureMapGeometry.bundled else { return }
            let scale = min(size.width / geometry.size.width, size.height / geometry.size.height)
            let offsetX = (size.width - geometry.size.width * scale) / 2
            let offsetY = (size.height - geometry.size.height * scale) / 2
            for (index, name) in RegionList.prefectures.enumerated() {
                guard index < counts.count, let piece = geometry.piece(name), !piece.inInset else { continue }
                var path = Path()
                for polygon in piece.polygons {
                    guard let first = polygon.first else { continue }
                    path.move(to: CGPoint(x: offsetX + first.x * scale, y: offsetY + first.y * scale))
                    for p in polygon.dropFirst() {
                        path.addLine(to: CGPoint(x: offsetX + p.x * scale, y: offsetY + p.y * scale))
                    }
                    path.closeSubpath()
                }
                let level = VisitedPrefectures.level(forCount: counts[index])
                ctx.fill(path, with: .color(level == 0 ? Color.white.opacity(0.1)
                                                        : VisitedMapStyle.color(VisitedMapStyle.fill(forLevel: level))))
            }
        }
    }
}
