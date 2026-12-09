import SwiftUI

/// 開いた一冊の上の飾りと、送りに合わせて替わる所（札 #859・2026-12-09 owner 承認・案の頁「今の一冊を、細部まで磨く」）。
/// 投稿した一冊（`TripBookView`）と端末の一冊（`DeviceTripBookView`）で同じものを使う。決まりと数は `TripBookReading`。
///
/// - 上のバー: 表紙が見えている間は「戻る」だけ。表紙の字の塊が上に届く少し前から、地と題を透明度だけで出す。
///   状態バーの所には、送っても動かない陰をいつも置く（`TripBookChrome`）
/// - いまの日の表示: 送っている間、バーの下に「1日目 金沢」を1行で出す（`TripBookDayPill`）
/// - 動きを減らす設定では、バーといまの日の表示を移り変わりなしですぐ替える

// MARK: - 読んでいる所

/// 送りに合わせて替わる所（バーの濃さ・いまの日）。**一冊の `body` はこれを見張らない**——見張るのはバーと表示の小さな子だけ
/// （送るたびに一冊を描き直さない）。値は変わったときだけ知らせる
@MainActor
final class TripBookReadingModel: ObservableObject {
    @Published private(set) var barOpacity: Double = 0
    @Published private(set) var pill: TripBookReading.Pill?

    /// 日ごとの表示の中身（日の番号が鍵）
    var pills: [Int: TripBookReading.Pill] = [:] {
        didSet { refresh() }
    }
    private var zones: [Int: TripBookReading.HeaderZone] = [:]
    private var endNear = false

    func setBar(_ opacity: Double) {
        if opacity != barOpacity { barOpacity = opacity }
    }

    func header(_ day: Int, zone: TripBookReading.HeaderZone) {
        // 並びの順で整える（知らせの来ない見出しを古い居場所のまま残さない・`TripBookReading.settle`）
        let next = TripBookReading.settle(zones, day: day, zone: zone)
        guard next != zones else { return }
        zones = next
        refresh()
    }

    func end(near: Bool) {
        guard near != endNear else { return }
        endNear = near
        refresh()
    }

    private func refresh() {
        let next = TripBookReading.pillDay(zones: zones, endNear: endNear).flatMap { pills[$0] }
        if next != pill { pill = next }
    }
}

private struct TripBookReadingKey: EnvironmentKey {
    static var defaultValue: TripBookReadingModel? { nil }
}

private struct TripBookTopInsetKey: EnvironmentKey {
    static var defaultValue: CGFloat { 0 }
}

/// 棚から開いた一冊の、前と次の一冊と棚へ戻る道（`TripBookshelfView` が置く）
struct TripBookShelfLinks {
    let previous: TripBookshelf.Book?
    let next: TripBookshelf.Book?
    /// 今の一冊を閉じて、ほかの一冊を開く（棚へ閉じる動き → 開く動き。動きは今のまま）
    let open: (TripBookshelf.Book) -> Void
    let backToShelf: () -> Void
}

private struct TripBookShelfLinksKey: EnvironmentKey {
    static var defaultValue: TripBookShelfLinks? { nil }
}

extension EnvironmentValues {
    /// 開いた一冊の読んでいる所（`TripBookChrome` が置く）
    var tripBookReading: TripBookReadingModel? {
        get { self[TripBookReadingKey.self] }
        set { self[TripBookReadingKey.self] = newValue }
    }

    /// 開いた一冊の上の安全域の高さ（状態バーと上のバー）。表紙の写真をここまで上へ伸ばす
    var tripBookTopInset: CGFloat {
        get { self[TripBookTopInsetKey.self] }
        set { self[TripBookTopInsetKey.self] = newValue }
    }

    /// 棚から開いた一冊の前後（棚の外から開いた一冊は nil）
    var tripBookShelfLinks: TripBookShelfLinks? {
        get { self[TripBookShelfLinksKey.self] }
        set { self[TripBookShelfLinksKey.self] = newValue }
    }
}

// MARK: - 上のバーと陰・いまの日の表示

/// 一冊の上の飾り。バーの地を透かし（`toolbarBackground(.hidden)`）、送りに合わせて地と題を出す。
/// 「戻る」はバーのまま（画面の左端から払って戻る操作を残す・`UserProfileView` と同じ理由）
struct TripBookChrome: ViewModifier {
    let title: String
    /// 日ごとのいまの日の表示の中身
    let pills: [Int: TripBookReading.Pill]

    @StateObject private var model = TripBookReadingModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                content
                    .environment(\.tripBookReading, model)
                    .environment(\.tripBookTopInset, geo.safeAreaInsets.top)
                TripBookTopLayer(model: model, topInset: geo.safeAreaInsets.top, reduceMotion: reduceMotion)
                TripBookDayPill(model: model, reduceMotion: reduceMotion)
                    .padding(.top, 6)
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            // 表紙が見えている間は題を出さない（表紙の題と二重にしない）。題は戻る文字と読み上げのために `navigationTitle` に持つ
            ToolbarItem(placement: .principal) {
                TripBookBarTitle(title: title, model: model, reduceMotion: reduceMotion)
            }
        }
        .onAppear { model.pills = pills }
        .onChange(of: pills) { _, next in model.pills = next }
    }
}

/// 状態バーの所の陰（いつも）と、バーの地（送りに合わせて）。押しは下へ通す
private struct TripBookTopLayer: View {
    @ObservedObject var model: TripBookReadingModel
    let topInset: CGFloat
    let reduceMotion: Bool

    var body: some View {
        ZStack(alignment: .top) {
            // 陰は送っても動かない（前は表紙の上にあり、送ると一緒に消えた）。形は時計の裏の陰と同じ部品（`TopBarScrim`・
            // 自分で画面の上端まで上へずらす）
            TopBarScrim(topInset: topInset, shade: TripStyle.bookTopShadeStops, fade: TripStyle.bookTopShadeBelowBar)
            Color.black
                .frame(height: topInset)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                }
                .opacity(model.barOpacity)
                .animation(reduceMotion ? nil : .linear(duration: TripBookChromeMotion.fade), value: model.barOpacity)
                .offset(y: -topInset)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 上のバーの真ん中の題（送りに合わせて出す）
private struct TripBookBarTitle: View {
    let title: String
    @ObservedObject var model: TripBookReadingModel
    let reduceMotion: Bool

    var body: some View {
        Text(title)
            .font(JPFont.headline)
            .foregroundStyle(WebTheme.foreground)
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(model.barOpacity)
            .animation(reduceMotion ? nil : .linear(duration: TripBookChromeMotion.fade), value: model.barOpacity)
            // 見えていない間は読み上げない（表紙の題を読む）
            .accessibilityHidden(model.barOpacity < 0.5)
    }
}

/// いまの日の表示（「1日目 金沢」。1行で、はみ出す分は省略記号）。押しは下へ通す
private struct TripBookDayPill: View {
    @ObservedObject var model: TripBookReadingModel
    let reduceMotion: Bool

    /// 表示の高さと幅の上限（案の頁の 30・240）
    static let height: CGFloat = 30
    static let maxWidth: CGFloat = 240

    var body: some View {
        ZStack {
            if let pill = model.pill {
                HStack(spacing: JPSpace.xs) {
                    Text(pill.day)
                        .font(JPFont.number(JPTypeScale.caption, weight: .semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .fixedSize()
                    Text(pill.label)
                        .font(pill.isDate ? JPFont.number(13, weight: .semibold) : JPFont.display(14, relativeTo: .footnote))
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 14)
                .frame(height: Self.height)
                // 地は字に合わせる（幅の上限は外側の枠で決め、はみ出す地名は省略記号）
                .background(Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255).opacity(0.78), in: Capsule())
                // 縁は上だけの内側の光（案の頁の inset 0 .5px 0 白 20%）。全周の線は引かない
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.2), Color.white.opacity(0)],
                                                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.2)),
                                                lineWidth: 0.5))
                .frame(maxWidth: Self.maxWidth)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("trips.dayPill")
            }
        }
        .animation(reduceMotion ? nil : .linear(duration: TripBookChromeMotion.fade), value: model.pill)
        .allowsHitTesting(false)
    }
}

/// 上のバーといまの日の表示の移り変わり（透明度だけ・案の頁の 0.15 秒）
enum TripBookChromeMotion {
    static let fade = 0.15
}
