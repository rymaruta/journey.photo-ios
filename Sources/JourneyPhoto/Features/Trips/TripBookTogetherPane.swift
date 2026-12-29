import SwiftUI

/// みんなの一冊（2026-12-14・頁23の案4・決まりは `TripBookTogether`）。
///
/// 仲間と共有したプランの「日程 | 会話 | お金のメモ | 写真」の4つめ。仲間が旅の日付に撮った公開の写真を、日ごと、撮った人ごとに並べる。
/// 2026-12-29 owner: 写真には字も陰も重ねない。撮った人の名前は写真の上の見出しに出し、写真は切らずに見せる。
/// 自分の写真を入れるかどうかは自分で決める（入れる・やめるの1つのボタン）。写真を押すと写真の詳細を開く
/// （ほかの人の写真の保存やストーリーは、写真の詳細が撮った人だけに出す）
struct TripBookTogetherPane: View {
    let planId: String
    let me: String?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var hidden: ModerationStore

    /// サーバーの答えのまま（出す前の材料）
    @State private var fetched: TripBookTogether.Book?
    /// 画面に出す一冊。通報した写真とブロックした人の写真を外したもの（2026-12-22。前は外していなかった）
    @State private var book: TripBookTogether.Book?
    @State private var phase: Phase = .loading
    @State private var scope: TripBookTogether.Scope = .all
    @State private var days: [TripBookTogether.Day] = []
    @State private var working = false
    @State private var changeFailed = false

    enum Phase: Equatable { case loading, loaded, failed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                switch phase {
                case .loading:
                    skeleton
                case .failed:
                    ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection) {
                        Task { await reload() }
                    }
                case .loaded:
                    if let book { content(book) }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        .accessibilityIdentifier("tripBook.pane")
        // 写真を1枚見て戻ったときもここを通る。見ている最中に並びは変えず、戻ったときに通報とブロックを効かせる
        .onAppear { regroup() }
        .task(id: planId) { await reload() }
        .onChange(of: scope) { _, _ in regroup() }
    }

    @ViewBuilder
    private func content(_ book: TripBookTogether.Book) -> some View {
        JPEyebrowLine(TripBookTogether.title)
        joinCard(book)
        if let waiting = TripBookTogether.waitingLine(book.members, me: me) {
            Text(waiting)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tripBook.waiting")
        }
        if !book.hasDates {
            Text(TripBookTogether.noDates)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tripBook.noDates")
        } else {
            scopeChips(book)
            if days.isEmpty {
                EmptyState(title: TripBookTogether.emptyTitle(scope), message: TripBookTogether.emptyNote)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("tripBook.empty")
            } else {
                ForEach(days) { day in dayBlock(day) }
                if book.photos.contains(where: { $0.userId != me }) {
                    Text(TripBookTogether.othersNote)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 読み込み中の形。読めたあとと同じ並び（入れるかどうかの札、切り替え、日の見出し、人の行、写真の段）
    private var skeleton: some View {
        let bone = WebTheme.surface4
        return VStack(alignment: .leading, spacing: JPSpace.m) {
            RoundedRectangle(cornerRadius: JPRadius.l).fill(bone).frame(height: 64)
            HStack(spacing: JPSpace.xs) {
                ForEach(0..<2, id: \.self) { _ in Capsule().fill(bone).frame(width: 120, height: PillChip.height) }
            }
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(bone).frame(width: 150, height: 15)
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: JPSpace.xs) {
                    Circle().fill(bone).frame(width: Self.faceSide, height: Self.faceSide)
                    RoundedRectangle(cornerRadius: JPRadius.xs).fill(bone).frame(width: 96, height: 13)
                }
                HStack(spacing: TripBookTogether.photoSpacing) {
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: JPRadius.xs).fill(bone).frame(height: 118)
                    }
                }
            }
        }
        .revealsLate()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    /// 自分の写真を入れる・やめる。入れていなければ説明と主ボタン（写真が並んでいれば白、無ければ真鍮）、入れていれば一行と縁のボタン
    @ViewBuilder
    private func joinCard(_ book: TripBookTogether.Book) -> some View {
        let isIn = book.isIn(me)
        VStack(alignment: .leading, spacing: JPSpace.s) {
            if isIn {
                HStack(spacing: JPSpace.s) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityHidden(true)
                    Text(TripBookTogether.inLine)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: JPSpace.xs)
                    Button { Task { await setIn(false) } } label: {
                        HStack(spacing: JPSpace.xs) {
                            if working { ProgressView().controlSize(.small).tint(WebTheme.foreground) }
                            Text(TripBookTogether.leaveButton)
                        }
                        .font(JPFont.footnote.weight(.semibold))
                        .jpOutlineButton(.regular, tone: .plain, fullWidth: false)
                    }
                    .buttonStyle(.plain)
                    .disabled(working || connectivity.isOffline)
                    .accessibilityIdentifier("tripBook.leave")
                }
            } else {
                Text(TripBookTogether.joinNote)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Button { Task { await setIn(true) } } label: {
                    HStack(spacing: JPSpace.xs) {
                        if working { ProgressView().tint(WebTheme.accentText) }
                        Text(TripBookTogether.joinButton)
                    }
                    .frame(maxWidth: .infinity)
                    .jpPillButton(.main(onPhoto: !days.isEmpty))
                }
                .buttonStyle(.plain)
                .disabled(working || connectivity.isOffline)
                .accessibilityIdentifier("tripBook.join")
            }
            if connectivity.isOffline {
                // 押せない理由を言う（圏外の間は入れる、やめるを送れない）
                Text(TripBookTogether.offlineNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("tripBook.offline")
            } else if changeFailed {
                Text(TripBookTogether.joinFailed)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("tripBook.changeFailed")
            }
        }
        .padding(JPSpace.m)
        .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: JPRadius.l))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
    }

    /// 「みんなの写真」と「自分の写真」（枚数つき）
    private func scopeChips(_ book: TripBookTogether.Book) -> some View {
        HStack(spacing: JPSpace.xs) {
            ForEach([TripBookTogether.Scope.all, .mine], id: \.self) { value in
                PillChip(title: TripBookTogether.scopeName(value),
                         count: TripBookTogether.photos(book, scope: value, me: me).count,
                         selected: scope == value) { scope = value }
                    .accessibilityIdentifier(value == .all ? "tripBook.scope.all" : "tripBook.scope.mine")
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, -PillChip.tapSlack)
    }

    private func dayBlock(_ day: TripBookTogether.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(day.heading)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            ForEach(day.people) { person in personBlock(person, day: day) }
        }
        .padding(.top, JPSpace.xxs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tripBook.day")
    }

    /// 顔の大きさ（板 24）
    private static let faceSide: CGFloat = 24

    /// 1人ぶん。顔、名前、枚数の行の下に、その人の写真だけを並べる
    private func personBlock(_ person: TripBookTogether.Person, day: TripBookTogether.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: JPSpace.xs) {
                FaceImage(url: person.id.isEmpty ? nil : UserProfile.profileAssetURL(userId: person.id, suffix: nil, cacheBust: nil),
                          name: person.faceName, username: person.username)
                    .frame(width: Self.faceSide, height: Self.faceSide)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                Text(person.name)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.muted)
                    .lineLimit(1)
                Text(person.countText)
                    .font(JPFont.caption.monospacedDigit())
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize()
            }
            .frame(minHeight: 40)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tripBook.person")
            LazyVStack(alignment: .leading, spacing: TripBookTogether.photoSpacing) {
                ForEach(person.rows, id: \.first?.id) { row in
                    WholePhotoRow(ratios: row.map(TripBookTogether.ratio)) {
                        ForEach(row) { photo in tile(photo, day: day) }
                    }
                }
            }
        }
    }

    /// 1枚。枠は写真の縦横比のまま（寸法の分からない写真は正方形の枠に全体を収める）。写真の上には何も置かない。
    /// 撮った人は読み上げで言う
    private func tile(_ photo: Photo, day: TripBookTogether.Day) -> some View {
        PhotoZoomLink(photo: photo, corner: JPRadius.xs) {
            PhotoDetailView(photo: photo, context: day.photos)
        } label: {
            // 枠を先に取ってから写真を敷く。記録の比と実際の絵が違う写真が、枠を広げて隣や下の段に重ならない
            Color.clear
                .overlay {
                    DownsampledRemoteImage(url: photo.gridImageURL, contentMode: photo.aspectRatio == nil ? .fit : .fill,
                                           aspectRatio: photo.aspectRatio.map { CGFloat($0) })
                }
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                .contentShape(Rectangle())
        }
        // 名前はリンクに付ける。絵の枠の中に付けると、読み込む前や読めない写真では中に読み上げる物が無く、名前が付かない
        .accessibilityLabel(PhotoSpoken.label(photo))
        .accessibilityIdentifier("tripBook.photo")
    }

    private func regroup() {
        book = fetched?.showing(hidden.snapshot.visible)
        guard let book else { days = []; return }
        days = TripBookTogether.days(TripBookTogether.photos(book, scope: scope, me: me),
                                     startDate: book.startDate, endDate: book.endDate, members: book.members, me: me)
    }

    private func reload() async {
        if book == nil { phase = .loading }
        do {
            fetched = try await environment.tripShare.book(planId: planId)
            regroup()
            phase = .loaded
        } catch {
            // 一度読めていれば、それを出したまま（読み直しの失敗で一冊を消さない）
            if book == nil { phase = .failed }
        }
    }

    private func setIn(_ value: Bool) async {
        guard !working else { return }
        working = true
        changeFailed = false
        defer { working = false }
        do {
            fetched = try await environment.tripShare.setBook(planId: planId, inBook: value)
            // やめたら「自分の写真」は空になるので、みんなの写真へ戻す
            if !value { scope = .all }
            regroup()
        } catch {
            changeFailed = true
        }
    }
}

/// 写真を切らずに並べる1段（高さは `TripBookTogether.rowHeight`、幅は縦横比のまま、左から詰める）
private struct WholePhotoRow: Layout {
    let ratios: [Double]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { CGFloat($0) } ?? 0
        return CGSize(width: width, height: TripBookTogether.rowHeight(ratios: ratios, width: width))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, ratio) in zip(subviews, ratios) {
            let width = bounds.height * CGFloat(ratio)
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + TripBookTogether.photoSpacing
        }
    }
}
