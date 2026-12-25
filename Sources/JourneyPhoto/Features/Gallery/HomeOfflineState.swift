import SwiftUI

/// ホームの「電波なし」（2026-11-12 判断・デザインの案 第2章「画面の状態とそろえ」・板 v2 Main）。
///
/// **電波が無くても一覧は消さない。** 前に見た写真（端末の控え）はそのまま出し、上に帯で知らせる
/// （今は読めないと一覧ごと中央の失敗に置き換わり、前に見た写真も見えなかった）。
/// 写真を見るまでの押す回数: 今 = 電波が戻るまで見られない → 0 回。読み直しは帯の「もう一度」1 回。
/// 確かめのダイアログは足さない。電波が戻れば押さなくても読み直す（`GalleryView` の `onChange`）
struct HomeOfflineBand: View {
    var isBusy = false
    let retry: () -> Void

    static var message: String { L("前に見た写真だけを出しています", "Showing photos you've already seen") }

    var body: some View {
        JPStateBand(kind: .offline, title: JPStateBand.offlineTitle, message: Self.message,
                    isBusy: isBusy, actionIdentifier: "home.offline.retry", action: retry)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.s)
            .padding(.bottom, JPSpace.xs)
            .accessibilityIdentifier("home.offline.band")
    }
}

/// 電波が無く、**前に見た写真も1枚も無い**ときだけの中央の状態（消えた電波の印・見出し・説明・もう一度）
struct HomeOfflineState: View {
    var isBusy = false
    let retry: () -> Void

    static var message: String {
        L("前に見た写真もまだありません。電波の届く所で開くと並びます",
          "There are no saved photos yet. Open the app where you have a signal to see them.")
    }

    var body: some View {
        VStack(spacing: JPSpace.s) {
            JPStateIcon(symbol: JPStateIcon.offline)
            Text(JPStateBand.offlineTitle)
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(Self.message)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.muted2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            RetryButton(isBusy: isBusy, action: retry)
                .padding(.top, JPSpace.xs)
        }
        .padding(.horizontal, JPSpace.xl)
        .padding(.top, JPSpace.emptyTop)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("home.offline.state")
    }
}

/// 圏外のホームの「圏外で開ける旅」（最高の案「新しい案」3・2026-12-21 ひゃんさん「まかせる」）。
///
/// 山や島で電波が無いときにいちばん要るのは、端末に保存した旅（地図と行き先）。前は ≡ のメニュー、設定、旅行プランの一覧の
/// 頭からしか開けなかった。**保存した旅があるときだけ**、圏外の状態と帯の下に出す（無い人には何も足さない）。
/// 押す回数: 今 3（タブ → 旅行プラン → 旅）→ 案 1
struct HomeOfflineTrips: View {
    @EnvironmentObject private var offline: OfflineTripStore

    /// 出す数の上限（多い人は一覧へ）
    static let limit = 3

    var body: some View {
        let saved = offline.saved
        if !saved.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                JPEyebrowLine(Self.heading)
                JPCard {
                    ForEach(Array(saved.prefix(Self.limit).enumerated()), id: \.element.id) { i, manifest in
                        if i > 0 { JPCardDivider() }
                        NavigationLink {
                            OfflineTripView(manifest: manifest, preview: false)
                        } label: {
                            // 札の中の左右は行の部品（`JPRowLabel`）と同じ 14
                            OfflineTripRowLabel(manifest: manifest)
                                .padding(.horizontal, 14)
                        }
                        .buttonStyle(JPRowButtonStyle())
                        .viewTypeBoundary()
                    }
                    if saved.count > Self.limit {
                        JPCardDivider()
                        NavigationLink { OfflineSavedView() } label: {
                            JPRowLabel(title: L("すべて見る（\(saved.count)件）", "See all (\(saved.count))"))
                        }
                        .buttonStyle(JPRowButtonStyle())
                    }
                }
                Text(Self.note)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.vertical, JPSpace.s)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.offline.trips")
        }
    }

    static var heading: String { OfflineTripText.featureName }
    static var note: String { L("電波が無くても、地図と行き先は開けます", "Maps and stops open without a signal") }
}

/// 電波が戻ったときにホームを読み直すかの決まり（2026-11-12・確かめ役の指摘）。
///
/// 画面に出ている間に戻ればすぐ読み直す。**別のタブ・上に詳細を積んでいる間に戻ったら印だけ立て**、
/// 戻ってきたとき（`GalleryView.landOnScreen`）に読み直す——以前は出ていない間に戻った回を捨て、
/// 戻ってもホームに「電波が届いていません」の帯が残った（前に見た写真のまま）
enum HomeReconnect {
    enum Action: Equatable { case reloadNow, reloadWhenBack, nothing }

    nonisolated static func onConnectivityChange(offline: Bool, isOnScreen: Bool) -> Action {
        guard !offline else { return .nothing }
        return isOnScreen ? .reloadNow : .reloadWhenBack
    }

    /// 戻ってきたときに読み直すか（印があり、いま電波がある）
    nonisolated static func reloadOnLanding(pending: Bool, offline: Bool) -> Bool {
        pending && !offline
    }
}
