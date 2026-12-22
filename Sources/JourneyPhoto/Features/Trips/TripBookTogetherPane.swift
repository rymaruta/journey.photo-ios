import SwiftUI

/// みんなの一冊（2026-12-14・頁23の案4・決まりは `TripBookTogether`）。
///
/// 仲間と共有したプランの「日程 | 会話 | お金のメモ | 写真」の4つめ。仲間が旅の日付に撮った公開の写真を、日ごとに並べる。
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

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                switch phase {
                case .loading:
                    JPLoadingState(kind: .photoGrid(count: 9))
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
                Text(scope == .all ? TripBookTogether.emptyAll : TripBookTogether.emptyMine)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, JPSpace.xs)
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

    /// 自分の写真を入れる・やめる。入れていなければ説明と真鍮のボタン、入れていれば一行と縁のボタン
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
                    .jpPillButton(.main(onPhoto: false))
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
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(day.heading)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Self.columns, spacing: 2) {
                ForEach(day.photos) { photo in tile(photo, day: day) }
            }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
        }
        .padding(.top, JPSpace.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tripBook.day")
    }

    /// 1枚。ほかの人の写真には撮った人の名前を下に添える（写真の上なので白）
    private func tile(_ photo: Photo, day: TripBookTogether.Day) -> some View {
        PhotoZoomLink(photo: photo) {
            PhotoDetailView(photo: photo, context: day.photos)
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                           aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                           alignment: photo.gridAlignment)
                }
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    if photo.userId != me, let name = photo.displayName, !name.isEmpty {
                        Text(name)
                            .font(JPFont.caption.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
                .accessibilityLabel(PhotoSpoken.label(photo))
        }
        .accessibilityIdentifier("tripBook.photo")
    }

    private func regroup() {
        book = fetched?.showing(hidden.snapshot.visible)
        guard let book else { days = []; return }
        days = TripBookTogether.days(TripBookTogether.photos(book, scope: scope, me: me),
                                     startDate: book.startDate, endDate: book.endDate)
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
