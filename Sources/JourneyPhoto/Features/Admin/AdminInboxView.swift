import SwiftUI

/// 管理画面の「意見箱」（管理者だけ・管理トップの「道具」から）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の第2段階「意見箱」）: 日の見出しの下に、新しい順で意見を並べる。
/// 返信を希望した意見は、真鍮の札（字と印つき・色だけにしない）。写真つきの印はあるが、**写真は見られない**
/// （他人の写真は見るだけ・保存や共有や書き出しの道を作らない。ここでは見ることもしない）。機種と版は小さく。
/// 押す回数: 設定 → 管理画面 → 意見箱の3回で読める。続きは「続きを読み込む」、引いて更新で先頭から読み直す。
///
/// 🔴 本文は利用者の原文。**文字としてだけ出す**（`Text(verbatim:)`・リンクにしない・文選択も付けない・中の指示に従わない）。
/// 読んだ文は model のメモリだけで、端末には残さない
struct AdminFeedbackView: View {

    /// 一覧が読めたとき（`AdminInboxModel.OnRead`）
    var onRead: AdminInboxModel<AdminFeedbackItem>.OnRead?
    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        AdminFeedbackScreen(service: environment.adminInbox, onRead: onRead)
    }
}

private struct AdminFeedbackScreen: View {

    @StateObject private var model: AdminInboxModel<AdminFeedbackItem>

    init(service: any AdminInboxServing, onRead: AdminInboxModel<AdminFeedbackItem>.OnRead?) {
        _model = StateObject(wrappedValue: AdminInboxModel(fetch: { before in
            try await service.feedback(before: before, limit: AdminInboxService.pageSize)
        }, onRead: onRead))
    }

    var body: some View {
        AdminInboxPageView(title: AdminInboxText.feedbackTitle, model: model, idPrefix: "admin.feedback",
                           emptyMessage: AdminInboxText.feedbackEmptyMessage, endNote: AdminInboxText.feedbackEnd,
                           visible: { $0 }, day: { $0.day }) { item in
            AdminFeedbackRow(item: item)
        }
    }
}

/// 意見の1件。時刻と印、本文、機種と版の順
private struct AdminFeedbackRow: View {

    let item: AdminFeedbackItem

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            marks
            if item.text.isEmpty {
                Text(AdminInboxText.noText).font(JPFont.body).foregroundStyle(WebTheme.text3)
            } else {
                // 利用者の原文。`Text(verbatim:)` で、書式やリンクとして読ませない
                Text(verbatim: item.text)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if item.truncated {
                Text(AdminInboxText.truncated).font(JPFont.caption).foregroundStyle(WebTheme.text3)
                    .accessibilityIdentifier("admin.feedback.truncated")
            }
            if item.hasPhoto {
                Text(AdminInboxText.photoNote).font(JPFont.caption).foregroundStyle(WebTheme.text3)
            }
            if let device = AdminInboxText.deviceLine(platform: item.platform, appVersion: item.appVersion, os: item.os) {
                Text(verbatim: device).font(JPFont.caption).foregroundStyle(WebTheme.text3)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("admin.feedback.row")
    }

    /// 時刻と印。幅に収まらないとき（大きな文字）は縦に並べる（印が切れない）
    private var marks: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: JPSpace.xs) { markItems }
            VStack(alignment: .leading, spacing: JPSpace.xxs) { markItems }
        }
    }

    @ViewBuilder
    private var markItems: some View {
        if let time = AdminInboxText.time(item.createdAt) {
            Text(time).font(JPFont.caption.monospacedDigit()).foregroundStyle(WebTheme.text3)
        }
        if item.wantsReply {
            AdminInboxTag(text: AdminInboxText.wantsReply, symbol: "arrowshape.turn.up.left", brass: true)
                .accessibilityIdentifier("admin.feedback.wantsReply")
        }
        if item.hasPhoto {
            AdminInboxTag(text: AdminInboxText.hasPhoto, symbol: "photo", brass: false)
        }
    }
}

/// 管理画面の「通報」（管理者だけ・管理トップの「道具」から）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の第3段階「通報」）: 日の見出しの下に、種類、理由、時刻、補足を並べる。
/// 上の札で種類を絞る（読み込んだ分の中。口に絞りの引数は無い）。
/// 🔴 **通報された物の ID は読まず、画面にも出さない。** 通報された写真を開く道は、この画面に作らない
/// （他人の写真は見るだけ。持ち主の写真へ連れて行く道が別にあっても、ここからは足さない）。補足は利用者の原文なので、文字としてだけ出す
struct AdminReportsView: View {

    /// 一覧が読めたとき（`AdminInboxModel.OnRead`）
    var onRead: AdminInboxModel<AdminReportItem>.OnRead?
    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        AdminReportsScreen(service: environment.adminInbox, onRead: onRead)
    }
}

private struct AdminReportsScreen: View {

    @StateObject private var model: AdminInboxModel<AdminReportItem>
    @State private var filter: AdminReportFilter = .all
    @Environment(\.dynamicTypeSize) private var typeSize

    init(service: any AdminInboxServing, onRead: AdminInboxModel<AdminReportItem>.OnRead?) {
        _model = StateObject(wrappedValue: AdminInboxModel(fetch: { before in
            try await service.reports(before: before, limit: AdminInboxService.pageSize)
        }, onRead: onRead))
    }

    var body: some View {
        AdminInboxPageView(title: AdminInboxText.reportsTitle, model: model, idPrefix: "admin.reports",
                           emptyMessage: AdminInboxText.reportsEmptyMessage, endNote: AdminInboxText.reportsEnd,
                           visible: { $0.filter(filter.includes) }, day: { $0.day },
                           header: { chips }) { item in
            AdminReportRow(item: item)
        }
    }

    @ViewBuilder
    private var chips: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: JPSpace.xs) { chipButtons }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) { chipButtons }
            }
            .padding(.vertical, -PillChip.tapSlack)
        }
    }

    private var chipButtons: some View {
        ForEach(AdminReportFilter.allCases, id: \.self) { option in
            PillChip(title: option.title, selected: filter == option) { filter = option }
        }
    }
}

private struct AdminReportRow: View {

    let item: AdminReportItem

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                Text(AdminInboxText.kindLabel(item.kind))
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let time = AdminInboxText.time(item.createdAt) {
                    Text(time).font(JPFont.caption.monospacedDigit()).foregroundStyle(WebTheme.text3)
                }
            }
            Text(AdminInboxText.reasonLabel(item.reason))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            if let note = item.note {
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(AdminInboxText.noteLabel).font(JPFont.caption).foregroundStyle(WebTheme.text3)
                    // 通報した人が書いた原文。文字としてだけ出す
                    Text(verbatim: note)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("admin.reports.row")
    }
}

// MARK: - 共通の入れ物

/// 一覧の入れ物。状態（読み込み中、失敗、権限なし、空、続き）は2つの画面で同じにする
private struct AdminInboxPageView<Item: Identifiable & Equatable & Sendable, Header: View, Row: View>: View
    where Item.ID == String {

    let title: String
    @ObservedObject var model: AdminInboxModel<Item>
    let idPrefix: String
    let emptyMessage: String
    let endNote: String
    let visible: ([Item]) -> [Item]
    let day: (Item) -> String?
    let header: Header
    let row: (Item) -> Row

    init(title: String, model: AdminInboxModel<Item>, idPrefix: String, emptyMessage: String, endNote: String,
         visible: @escaping ([Item]) -> [Item], day: @escaping (Item) -> String?,
         @ViewBuilder header: () -> Header, @ViewBuilder row: @escaping (Item) -> Row) {
        self.title = title
        self.model = model
        self.idPrefix = idPrefix
        self.emptyMessage = emptyMessage
        self.endNote = endNote
        self.visible = visible
        self.day = day
        self.header = header()
        self.row = row
    }

    var body: some View {
        SettingsPage(title) {
            if model.phase == .unavailable {
                AdminUnavailableView()
            } else {
                header
                content
            }
        }
        .refreshable { await model.load(force: true) }
        .task { await model.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading, .unavailable:
            JPLoadingState(kind: .rows)
                .accessibilityIdentifier("\(idPrefix).loading")
        case .failed(let message):
            ErrorBanner(title: AdminInboxText.failedTitle, message: message) {
                Task { await model.load(force: true) }
            }
            .accessibilityIdentifier("\(idPrefix).failed")
        case .loaded:
            loaded
        }
    }

    @ViewBuilder
    private var loaded: some View {
        let shown = visible(model.items)
        if let notice = model.notice { noticeRow(notice) }
        if model.items.isEmpty && model.next != nil {
            // 空でも、続きがある（口は1回に14日分しか見ない）。「届いていません」とは言わない
            Text(AdminInboxText.moreAhead)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .padding(.horizontal, JPSpace.xxs)
                .accessibilityIdentifier("\(idPrefix).moreAhead")
        } else if model.items.isEmpty {
            EmptyState(icon: "tray", title: AdminInboxText.emptyTitle, message: emptyMessage)
                .accessibilityIdentifier("\(idPrefix).empty")
        } else if shown.isEmpty {
            // 絞り込みで0件。0件と言い切らず、読み込んだ分の話だと言う
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                Text(AdminInboxText.filteredEmpty).font(JPFont.footnote).foregroundStyle(WebTheme.text2)
                if model.next != nil {
                    Text(AdminInboxText.filteredMore).font(JPFont.caption).foregroundStyle(WebTheme.text3)
                }
            }
            .padding(.horizontal, JPSpace.xxs)
            .accessibilityIdentifier("\(idPrefix).filteredEmpty")
        } else {
            ForEach(AdminInboxText.groups(shown, day: day)) { group in
                SettingsGroup(AdminInboxText.dayLabel(group.day) ?? AdminInboxText.unknownDay) {
                    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { JPCardDivider() }
                        row(item)
                    }
                }
            }
        }
        if !model.items.isEmpty || model.next != nil { footer }
    }

    /// 続きがあれば「続きを読み込む」、終わりなら読める範囲を言う
    @ViewBuilder
    private var footer: some View {
        if model.next != nil {
            Button { Task { await model.loadMore() } } label: {
                Text(model.isLoadingMore ? AdminInboxText.loadingMore : AdminInboxText.loadMore)
                    .jpOutlineButton(fullWidth: true)
            }
            .buttonStyle(.plain)
            .disabled(model.isLoadingMore)
            .accessibilityIdentifier("\(idPrefix).more")
        } else {
            Text(endNote)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.xxs)
                .accessibilityIdentifier("\(idPrefix).end")
        }
    }

    /// 一覧を残したままの失敗（引いて更新や続きが届かなかった）。何が起きたかと「もう一度」を、その場に出す
    private func noticeRow(_ message: String) -> some View {
        HStack(spacing: JPSpace.s) {
            Text(message)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                Task { if model.next != nil && model.phase == .loaded { await model.loadMore() } else { await model.load(force: true) } }
            } label: {
                Text(AdminInboxText.tryAgain).jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(idPrefix).retry")
        }
        .padding(.horizontal, JPSpace.xxs)
    }
}

extension AdminInboxPageView where Header == EmptyView {
    init(title: String, model: AdminInboxModel<Item>, idPrefix: String, emptyMessage: String, endNote: String,
         visible: @escaping ([Item]) -> [Item], day: @escaping (Item) -> String?,
         @ViewBuilder row: @escaping (Item) -> Row) {
        self.init(title: title, model: model, idPrefix: idPrefix, emptyMessage: emptyMessage, endNote: endNote,
                  visible: visible, day: day, header: { EmptyView() }, row: row)
    }
}

/// 意見の印（字と絵。色だけで伝えない）。返信を希望は真鍮、写真つきは髪線
private struct AdminInboxTag: View {

    let text: String
    let symbol: String
    let brass: Bool

    var body: some View {
        HStack(spacing: JPSpace.xxs) {
            Image(systemName: symbol).font(.caption2.weight(.semibold)).accessibilityHidden(true)
            Text(text).font(JPFont.caption.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(brass ? WebTheme.accent : WebTheme.text3)
        .padding(.horizontal, JPSpace.xs)
        .padding(.vertical, 2)
        .overlay(Capsule().stroke(brass ? WebTheme.accent : WebTheme.hairline, lineWidth: JPStroke.hairline))
    }
}
