import SwiftUI

/// 最近の操作（管理者だけ・この端末の中の記録・20件まで）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案`）: 写真の ID と時刻と操作の種類だけを**この端末**に覚える。
/// 題・投稿した人・場所は覚えない（開くときに今の一覧から引く）。端末の外へは送らない。消すボタンで空にできる
struct AdminActivityView: View {

    @ObservedObject var model: AdminPhotosModel
    @State private var openId: String?

    var body: some View {
        SettingsPage(AdminText.activity) {
            if model.log.entries.isEmpty {
                EmptyState(icon: "clock", title: AdminText.activityEmpty, message: AdminText.activityEmptyHint)
            } else {
                SettingsGroup(nil) {
                    ForEach(Array(model.log.entries.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { JPCardDivider() }
                        entryRow(entry)
                    }
                }
                Text(AdminText.activityNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, JPSpace.xxs)
                Button { model.clearLog() } label: {
                    Text(AdminText.activityClear).jpOutlineButton(tone: .danger, fullWidth: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.activity.clear")
            }
        }
        .navigationDestination(item: $openId) { id in AdminPhotoDetailView(model: model, photoId: id) }
    }

    @ViewBuilder
    private func entryRow(_ entry: AdminLogEntry) -> some View {
        let time = RelativeTime.ago(ServerDate.string(entry.at)) ?? ""
        // 開けるのは、1枚の操作で、いまも一覧にある写真だけ
        if let id = entry.photoId, let row = model.row(id), !row.isRestricted, !model.deleting.contains(id) {
            Button { openId = id } label: { JPRowLabel(title: entry.text, detail: time) }
                .buttonStyle(JPRowButtonStyle())
        } else {
            JPRowLabel(title: entry.text, detail: time, chevron: false)
        }
    }
}
