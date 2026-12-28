import SwiftUI

/// 県の札（行った県マップ・札 #503）。地図・一覧で県を押すと開く。
///
/// 2026-11-29 判断（札 #763）・案1（承認済みの頁: https://claude.ai/artifact/PUaGFFjg5bxSC8XU5XqMAr の「県を押した」）:
/// - 頭に「行った 2 回」「写真 5 枚」。そのすぐ下に「− 1 回」と「＋ 1 回」（2026-12-23 判断・札 #1055 の行13。
///   前はスタンプの下で、開いただけでは見えにくかった。いちばん使う「＋ 1 回」を真鍮の主ボタンにする）
/// - その下に**その県のスタンプ**（「スタンプ 3 / 68」・押した所と「つぎのひとつ」）。
///   スタンプ帳への入口はここ（マイページの「スタンプ帳」の荷札はなくした）。スタンプの節を押すと県のページ（`StampBookPageView`）
/// - **「−」は 1 回減らし、0 回で記録を外す。写真の県は 1 回より減らせない**（写真で塗っているため）。
///   「＋」は上限（99）で止まる。同じ日でも確かめずに足す（2026-11-10 owner「押した数だけ足す」）
/// - 最近の日付を 3 つ。日付はあとから直せる
/// - 近くの県を 3 つ（押し間違えた隣へそのまま移れる）
/// - 押せるものは、画面の上で 44pt 以上。下の高さ（`.medium`）のシートは浮いた形で中身を縮めて描く
///   （Mac run 1911 で 0.9636 倍・44pt で組んだ当たりが 42.4pt）。だから札の中の当たりは `tapTarget`（46pt・`JPSheetTap`）で組み、
///   「− 1 回」「＋ 1 回」は確かめの大きさ（`JPOutlineSize.confirm`・50pt）にする（札 #763 確かめ役 1）
struct VisitedPrefectureCard: View {

    @ObservedObject var model: VisitedMapModel
    let prefecture: String
    let nearby: [String]
    let onClose: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @ObservedObject private var stamps = StampBookModel.shared
    /// 日付を直している記録（行を押すと、その下に暦を開く）
    @State private var editingDay: Int?
    /// 開いているスタンプの県のページの箱（押した時だけ立つ・`PageBox`）
    @State private var openedStamps: PageBox<StampBookPage>?

    private var count: Int { model.record.count(prefecture) }
    private var photoCount: Int { model.photosByPrefecture[prefecture]?.count ?? 0 }

    var body: some View {
        // スタンプの県のページをこの札の中で積む（閉じずに戻れる）
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: JPSpace.xl) {
                    // 見出しと回数は1つのまとまり（間は 16。節の間 24 より近い）
                    VStack(alignment: .leading, spacing: JPSpace.m) {
                        header
                        counter
                    }
                    stampsBlock
                    photosBlock
                    // 写真だけで塗った県（記録の日が無い）には日付の節を出さない（「行った 1 回」と「まだ記録がありません」が並ばないように）
                    if !(model.record.isFromPhotos(prefecture) && model.record.days(prefecture).isEmpty) { dates }
                    if !nearby.isEmpty { nearbyBlock }
                }
                .padding(.horizontal, JPSpace.l)
                .padding(.top, JPSpace.m)
                .padding(.bottom, JPSpace.xl)
            }
            .background(WebTheme.sheet)
            // UI テストのときだけ（見本 `-JPPreviewVisitedMap`）: 100pt 四方の見えない物差し。
            // 浮いたシートは縮んで描かれる（run 1902・1907・1911）。試験はこの高さ ÷ 100 を倍率として記録する（measured）
            .background(alignment: .topLeading) {
                if PreviewSession.visitedMapSeed != nil {
                    Color.clear
                        .frame(width: Self.probeSide, height: Self.probeSide)
                        .accessibilityElement()
                        .accessibilityLabel("probe")
                        .accessibilityIdentifier("visitedMap.card.probe")
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .boxedDestination(item: $openedStamps, input: stamps.pageInput)
        }
        // 確かめと「取り消す」は札の中にも出す（親の画面の帯は札の下に隠れる）
        .overlay(alignment: .bottom) { VisitedBottomBar(model: model) }
        // この起動でまだ作っていなければ帳面を作る（マイページの入口の行と同じ1つを見る）
        .task(id: auth.userId) { await stamps.loadIfNeeded(userId: auth.userId, environment: environment) }
        .accessibilityIdentifier("visitedMap.card")
    }

    /// UI テストの物差しの一辺（組んだ大きさ）
    static let probeSide: CGFloat = 100
    /// 札の中の行の当たり（縮んでも 44pt を割らない: 46 × 0.9636 = 44.3）。下の高さのシートの共通の値（札 #768）
    nonisolated static let tapTarget = JPSheetTap.target

    // MARK: - 見出し

    private var header: some View {
        // 閉じるは左上のシートの「閉じる」（2026-11-13 owner 承認・#187。前は右の真鍮の字だけ）
        HStack(alignment: .top, spacing: JPSpace.s) {
            SheetCloseButton(onContent: true, action: onClose)
                .accessibilityIdentifier("visitedMap.card.close")
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                if let area = PrefectureAreas.area(of: prefecture) {
                    Text(eyebrow: area.title)
                        .jpEyebrow()
                        .foregroundStyle(WebTheme.accent)
                }
                Text(prefecture)
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                // 「行った 2 回」「写真 5 枚」。区切りの記号を使わず、余白で分ける
                HStack(spacing: JPSpace.s) {
                    Text(count > 0 ? VisitedMapText.visitedLine(count) : VisitedMapText.notVisited)
                    if photoCount > 0 { Text(VisitedMapText.photoCountLine(photoCount)) }
                }
                .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text2)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("visitedMap.card.summary")
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - 回数

    /// 「− 1 回」の幅（板 VisitedPrefectureCard: 350 の中で 1 対 1.6）。残りを「＋ 1 回」に使う。大きな文字では字に合わせて伸びる
    static let minusWidth: CGFloat = 132

    /// 「− 1 回」（線）と「＋ 1 回」（写真の無い画面の主ボタンなので真鍮の塗りに墨）。写真の県は 1 回より減らせない
    private var counter: some View {
        let canRemove = model.record.canRemove(prefecture)
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.xs) {
                Button { model.remove(prefecture) } label: {
                    Text(VisitedMapText.minusOne)
                        .frame(minWidth: Self.minusWidth - JPSpace.m * 2)
                        .jpOutlineButton(.confirm)
                        .opacity(canRemove ? 1 : StampBookEntry.disabledOpacity)
                }
                .buttonStyle(.plain)
                .disabled(!canRemove)
                .accessibilityLabel(VisitedMapText.removeVisit)
                .accessibilityIdentifier("visitedMap.card.minus")
                Button { model.add(prefecture) } label: {
                    Text(VisitedMapText.plusOne)
                        .jpOutlineButton(.confirm, tone: .accent, fullWidth: true)
                        .opacity(count < VisitedPrefectures.maxCount ? 1 : StampBookEntry.disabledOpacity)
                }
                .buttonStyle(.plain)
                .disabled(count >= VisitedPrefectures.maxCount)
                .accessibilityLabel(VisitedMapText.addVisit)
                .accessibilityIdentifier("visitedMap.card.plus")
            }
            if model.record.isFromPhotos(prefecture) && !canRemove {
                Text(VisitedMapText.photoFloorNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            } else if count >= VisitedPrefectures.maxCount {
                Text(VisitedMapText.limitReached(prefecture))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
        }
    }

    // MARK: - その県で撮った自分の写真（2026-11-12 判断・案「県の札に写真」）

    /// 画面が読んだ自分の写真から県で分けたもの（新しい口なし）。無ければ何も出さない
    @ViewBuilder
    private var photosBlock: some View {
        let photos = model.photosByPrefecture[prefecture] ?? []
        if !photos.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                // 枚数は頭の「写真 5 枚」で言う
                HStack(spacing: 2) {
                    ForEach(photos.prefix(4)) { photo in
                        PhotoFrame(photo: photo, aspect: 1, corner: 0)
                    }
                    ForEach(0..<max(0, 4 - photos.count), id: \.self) { _ in
                        Color.clear.aspectRatio(1, contentMode: .fit)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("\(prefecture)で撮った写真\(photos.count)枚", "\(photos.count) of your photos in \(prefecture)"))
                .accessibilityIdentifier("visitedMap.card.photos")
            }
        }
    }

    // MARK: - スタンプ（2026-11-29 判断（札 #763））

    private var stampColumns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs), count: 3) }

    /// その県のスタンプ。紙の地に押す（朱肉の色は黒い地で読めない・`StampBookView` の注記）。
    /// 札には 5 つまでと「まだ」を1つ。全部は節を押して県のページで見る
    @ViewBuilder
    private var stampsBlock: some View {
        if let book = stamps.book {
            let here = book.stamps(in: prefecture)
            let total = book.totals[prefecture]
            let remaining = book.remaining(in: prefecture) ?? 1
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Button {
                    openedStamps = .opening(.prefecture(prefecture), over: openedStamps, with: stamps.pageInput)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                        Text(eyebrow: VisitedMapText.stamps)
                            .jpEyebrow()
                            .foregroundStyle(WebTheme.accent)
                        Spacer(minLength: JPSpace.xs)
                        Text(VisitedMapText.stampRatio(here.count, total: total))
                            .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
                            .foregroundStyle(WebTheme.text2)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WebTheme.text2)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: Self.tapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(VisitedMapText.stampRatioSpoken(here.count, total: total))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("visitedMap.card.stamps")
                if here.isEmpty && remaining == 0 {
                    EmptyView()
                } else if here.isEmpty {
                    Text(VisitedMapText.noStampsHere)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    StampPaper {
                        LazyVGrid(columns: stampColumns, spacing: JPSpace.xs) {
                            ForEach(here.prefix(remaining > 0 ? 5 : 6)) { stamp in
                                StampView(stamp: stamp).padding(JPSpace.xxs)
                            }
                            // 空きの枠の言葉は県のページと同じ「つぎのひとつ」（前は札だけ「まだ」・2026-11-30 札 #767 の2）
                            if remaining > 0 { StampEmptySlot(text: StampBookText.nextSlot) }
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        } else if stamps.phase == .failed {
            HStack(spacing: JPSpace.xs) {
                Text(VisitedMapText.stampsUnavailable)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { Task { await stamps.load(userId: auth.userId, environment: environment) } } label: {
                    Text(VisitedMapText.retry)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accent)
                        .frame(minWidth: Self.tapTarget, minHeight: Self.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("visitedMap.card.stamps.retry")
            }
        } else if stamps.phase == .loading {
            // 読み込み中は節の高さだけ取っておく（読み終わったあとに下の行が飛ばないよう、骨格の行を1つ）
            JPLoadingState(kind: .rows)
                .frame(maxHeight: 120)
                .accessibilityIdentifier("visitedMap.card.stamps.loading")
        }
    }

    // MARK: - 日付

    @ViewBuilder
    private var dates: some View {
        let days = model.record.days(prefecture)
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(eyebrow: VisitedMapText.recentDates)
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
                .accessibilityAddTraits(.isHeader)
            if days.isEmpty {
                Text(VisitedMapText.noDates)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            } else {
                // 新しい 3 つ（保存は古い順）
                let start = max(0, days.count - 3)
                ForEach(Array(days.indices.reversed().filter { $0 >= start }), id: \.self) { index in
                    dateRow(index: index, day: days[index])
                }
            }
        }
    }

    /// 日付の行。**行全体が押せる**（46pt・札 #763 確かめ役）。押すと、その下に暦を開く。
    /// 前は系統の小さな日付のボタン（`.compact`）で、押せる所が字の大きさしかなかった
    private func dateRow(index: Int, day: String) -> some View {
        let editing = editingDay == index
        let binding = Binding<Date>(
            get: { VisitedDay.date(from: day) ?? Date() },
            set: { model.changeDay(prefecture, at: index, to: VisitedDay.string(from: $0)) })
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            Button { editingDay = editing ? nil : index } label: {
                HStack(spacing: JPSpace.s) {
                    Text(VisitedMapText.dayText(day))
                        .font(JPFont.number(JPTypeScale.body, weight: .regular, relativeTo: .body))
                        .foregroundStyle(WebTheme.foreground)
                    Spacer(minLength: JPSpace.xs)
                    Text(editing ? VisitedMapText.doneEditingDay : VisitedMapText.editDay)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accent)
                }
                .padding(.horizontal, JPSpace.s)
                .frame(maxWidth: .infinity, minHeight: Self.tapTarget, alignment: .leading)
                .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.field))
                .contentShape(RoundedRectangle(cornerRadius: JPRadius.field))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("\(VisitedMapText.dayText(day)) の記録", "Visit on \(VisitedMapText.dayText(day))"))
            .accessibilityHint(editing ? VisitedMapText.doneEditingDay : VisitedMapText.editDay)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("visitedMap.card.date.\(index)")
            if editing {
                DatePicker(day, selection: binding,
                           in: Date(timeIntervalSince1970: 0)...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(WebTheme.accent)
                    .accessibilityIdentifier("visitedMap.card.date.picker")
                    // 日付の行は札の下の方。暦の半分以上が札の下に隠れて開くので送る（2026-12-22 判断）
                    .jpRevealsWhenShown()
            }
        }
    }

    // MARK: - 近くの県

    private var nearbyBlock: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(eyebrow: VisitedMapText.nearby)
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: JPSpace.xs) {
                ForEach(nearby, id: \.self) { name in
                    Button { model.selected = name } label: {
                        VStack(spacing: 0) {
                            Text(name).font(JPFont.footnote).foregroundStyle(WebTheme.foreground).lineLimit(1)
                            Text(model.record.count(name) > 0 ? VisitedMapText.visitCount(model.record.count(name))
                                                              : VisitedMapText.legendNone)
                                .font(JPFont.caption).foregroundStyle(WebTheme.text2)
                        }
                        .frame(maxWidth: .infinity, minHeight: Self.tapTarget)
                        .overlay(RoundedRectangle(cornerRadius: JPRadius.field)
                            .strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(VisitedMapText.prefectureAccessibility(
                        name, count: model.record.count(name), fromPhotos: model.record.isFromPhotos(name)))
                    .accessibilityIdentifier("visitedMap.card.nearby.\(name)")
                }
            }
        }
    }
}
