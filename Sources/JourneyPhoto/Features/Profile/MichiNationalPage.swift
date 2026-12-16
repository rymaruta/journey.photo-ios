import SwiftUI
import UIKit

/// 全国の頁: 日本の形に寄せた県のタイル（沖縄は左上に離す）。行った県は真鍮の縁と埋まり具合の棒
///
/// 2026-12-13（ひゃんさん「最高で最強にして」）: タイルの下に「次に寄れる道の駅」（今いる所か、最後に押した駅から近いまだの駅）と
/// 「記録」（今年の駅、いちばん多く回った日、いちばん押した県、はじめて押した日）を足した。すべて押した県のタイルは数の代わりに「制覇」
struct MichiNationalPage: View {
    let ledger: MichiStampLedger
    let stations: MichiStations
    /// 台帳を読めなかった（数は「—」、空の案内は出さない。断りは頁の上に出す）
    var readFailed = false
    let open: (String) -> Void
    /// 駅の札を開く（次に寄れる駅の行）
    let peek: (MichiStation) -> Void

    /// 今いる所（許可済みのときだけ取る。尋ねない・保存しない・送らない）
    @StateObject private var location = CurrentLocation()

    /// 県 → [列, 行]（8列 × 12行・案の頁の並び）
    static let tiles: [String: (Int, Int)] = [
        "沖縄県": (0, 0), "北海道": (7, 0), "青森県": (7, 1), "秋田県": (6, 2), "岩手県": (7, 2), "石川県": (4, 3),
        "新潟県": (5, 3), "山形県": (6, 3), "宮城県": (7, 3), "福井県": (3, 4), "富山県": (4, 4), "長野県": (5, 4),
        "群馬県": (6, 4), "福島県": (7, 4), "島根県": (0, 5), "鳥取県": (1, 5), "兵庫県": (2, 5), "京都府": (3, 5),
        "岐阜県": (4, 5), "山梨県": (5, 5), "埼玉県": (6, 5), "栃木県": (7, 5), "山口県": (0, 6), "広島県": (1, 6),
        "岡山県": (2, 6), "大阪府": (3, 6), "滋賀県": (4, 6), "静岡県": (5, 6), "東京都": (6, 6), "茨城県": (7, 6),
        "愛媛県": (0, 7), "香川県": (1, 7), "徳島県": (2, 7), "奈良県": (3, 7), "愛知県": (4, 7), "神奈川県": (6, 7),
        "千葉県": (7, 7), "福岡県": (0, 8), "高知県": (1, 8), "和歌山県": (2, 8), "三重県": (3, 8), "佐賀県": (0, 9),
        "大分県": (1, 9), "長崎県": (0, 10), "熊本県": (1, 10), "宮崎県": (2, 10), "鹿児島県": (1, 11),
    ]
    /// タイルの高さと間。縦は中心どうしが 50pt（48 + 2）。横は 8 列なので幅いっぱいでも 50pt に届かない——
    /// 押し損ねても入れるよう、下に県の一覧（行）を置く（2026-12-06 確かめ役の指摘）
    static let tileHeight: CGFloat = 48
    static let gap: CGFloat = 2
    static let columnGap: CGFloat = 1
    /// 全国の頁の左右の余白（タイルを幅 375 の画面でも 44pt 以上にする）。字の段は内側に `textInset` を足す
    static let pagePadding: CGFloat = 4
    static let textInset: CGFloat = 12

    /// 1つのタイルの幅（頁の幅から）
    static func tileWidth(pageWidth: CGFloat) -> CGFloat {
        (pageWidth - pagePadding * 2 - columnGap * 7) / 8
    }

    /// 地方ごとの地の色（案の頁: 隣の地方と交互に少しだけ変えて、まとまりを見せる）
    static func regionFill(_ prefecture: String) -> Color {
        let index = PrefectureAreas.area(of: prefecture).flatMap { PrefectureAreas.all.firstIndex(of: $0) } ?? 0
        return StampInk.swiftUIColor(index % 2 == 0 ? 0x1B1B1F : 0x141417)
    }

    /// タイルの短い名前（「県」「府」「都」を外す。北海道はそのまま）
    static func shortName(_ prefecture: String) -> String {
        // 「道」で終わる北海道はそのまま（「県」「府」「都」だけを外す）
        guard let last = prefecture.last, "県府都".contains(last) else { return prefecture }
        return String(prefecture.dropLast())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(MichiStampText.national)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(readFailed ? "—" : MichiStampText.countWithUnit(ledger.known(stations).count, stations.all.count))
                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.text2)
            }
            .padding(.horizontal, Self.textInset)
            if ledger.isEmpty && !readFailed {
                Text(MichiStampText.emptyHint)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Self.textInset)
                    .accessibilityIdentifier("michi.empty")
            }
            HStack(spacing: JPSpace.m) {
                legend(MichiStampText.visited, fill: Self.onFill, border: WebTheme.accent.opacity(0.6))
                legend(MichiStampText.notYet, fill: StampInk.swiftUIColor(0x1C1C1F), border: .clear)
            }
            .padding(.horizontal, Self.textInset)
            GeometryReader { geo in
                let width = (geo.size.width - Self.columnGap * 7) / 8
                ZStack(alignment: .topLeading) {
                    ForEach(RegionList.prefectures, id: \.self) { prefecture in
                        if let position = Self.tiles[prefecture] {
                            tile(prefecture)
                                .frame(width: width, height: Self.tileHeight)
                                .offset(x: CGFloat(position.0) * (width + Self.columnGap),
                                        y: CGFloat(position.1) * (Self.tileHeight + Self.gap))
                        }
                    }
                }
            }
            .frame(height: Self.tileHeight * 12 + Self.gap * 11)
            // タイルの字は 12pt で固定の幅に収める（大きな文字の設定では下の行の一覧で読む）
            .dynamicTypeSize(...DynamicTypeSize.large)
            nextSection
            if !ledger.known(stations).isEmpty { recordsSection }
            // 押し損ねても入れる、県の一覧（行の形）
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Text(MichiStampText.prefectureList)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityAddTraits(.isHeader)
                JPCard {
                    ForEach(Array(RegionList.prefectures.enumerated()), id: \.element) { index, prefecture in
                        if index > 0 { JPCardDivider() }
                        Button { open(prefecture) } label: {
                            JPRowLabel(title: prefecture,
                                       value: MichiStampText.countWithUnit(ledger.count(in: prefecture, stations: stations),
                                                                           stations.total(in: prefecture)))
                        }
                        .buttonStyle(JPRowButtonStyle())
                        .accessibilityIdentifier("michi.row.\(prefecture)")
                    }
                }
            }
            .padding(.top, JPSpace.s)
            Text(MichiStampText.credit(listAsOf: stations.listAsOf))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Self.textInset)
                .accessibilityIdentifier("michi.credit")
        }
        .accessibilityIdentifier("michi.national.page")
        .onAppear { location.locateIfAllowed() }
    }

    // MARK: - 次に寄れる駅

    /// 起点（今いる所。分からなければ最後に押した駅）
    private var origin: (coords: Photo.Coords, from: MichiStation?)? {
        if case let .located(latitude, longitude) = location.state {
            return (coords: Photo.Coords(lat: latitude, lng: longitude), from: nil)
        }
        guard let last = MichiNearby.lastStation(ledger: ledger, stations: stations) else { return nil }
        return (coords: last.coords, from: last)
    }

    @ViewBuilder
    private var nextSection: some View {
        if let origin {
            let near = MichiNearby.nearest(from: origin.coords, ledger: ledger, stations: stations)
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(MichiStampText.nextStations)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text2)
                        .accessibilityAddTraits(.isHeader)
                    Text(origin.from.map(MichiStampText.fromStation) ?? MichiStampText.fromHere)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Self.textInset)
                if near.isEmpty {
                    Text(MichiStampText.noneNearby)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text2)
                        .padding(.horizontal, Self.textInset)
                } else {
                    JPCard {
                        ForEach(Array(near.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { JPCardDivider() }
                            Button { peek(item.station) } label: {
                                JPRowLabel(title: item.station.name, detail: item.station.placeLine,
                                           value: MichiNearby.distanceText(item.km))
                            }
                            .buttonStyle(JPRowButtonStyle())
                            .accessibilityIdentifier("michi.next.\(item.station.id)")
                        }
                    }
                }
            }
            .padding(.top, JPSpace.s)
            .accessibilityIdentifier("michi.next")
        }
    }

    // MARK: - 記録

    private var recordsSection: some View {
        let stats = MichiStampStats.make(ledger: ledger, stations: stations, now: Date())
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(MichiStampText.records)
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text2)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Self.textInset)
            JPCard {
                JPRowLabel(title: MichiStampText.thisYear, value: MichiStampText.stations(stats.thisYear), chevron: false)
                    .accessibilityElement(children: .combine)
                if let best = stats.bestDay {
                    JPCardDivider()
                    JPRowLabel(title: MichiStampText.bestDay,
                               value: "\(Self.dayLabel(best.day))\u{3000}\(MichiStampText.stations(best.count))", chevron: false)
                        .accessibilityElement(children: .combine)
                }
                if let top = stats.topPrefecture {
                    JPCardDivider()
                    Button { open(top.name) } label: {
                        JPRowLabel(title: MichiStampText.topPrefecture,
                                   value: "\(top.name)\u{3000}\(MichiStampText.countWithUnit(top.have, top.total))")
                    }
                    .buttonStyle(JPRowButtonStyle())
                    .accessibilityIdentifier("michi.records.top")
                }
                if stats.completed > 0 {
                    JPCardDivider()
                    JPRowLabel(title: MichiStampText.completedPrefectures,
                               value: MichiStampText.prefectures(stats.completed), chevron: false)
                        .accessibilityElement(children: .combine)
                }
                if let first = stats.firstDay {
                    JPCardDivider()
                    JPRowLabel(title: MichiStampText.firstDay, value: Self.dayLabel(first), chevron: false)
                        .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.top, JPSpace.s)
        .accessibilityIdentifier("michi.records")
    }

    /// 日付（今年なら年を省く・`TakenDay`）
    static func dayLabel(_ day: String) -> String {
        guard let ymd = TakenDay.ymd(day) else { return day }
        return TakenDay.label(year: ymd.0, month: ymd.1, day: ymd.2, now: Date())
    }

    private static let onFill = StampInk.swiftUIColor(0x2A241A)

    private func legend(_ text: String, fill: Color, border: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(border, lineWidth: 1))
                .frame(width: 16, height: 16)
            Text(text).font(JPFont.caption).foregroundStyle(WebTheme.text2)
        }
        .accessibilityElement(children: .combine)
    }

    private func tile(_ prefecture: String) -> some View {
        let have = ledger.count(in: prefecture, stations: stations)
        let total = stations.total(in: prefecture)
        let on = have > 0
        let complete = total > 0 && have == total
        return Button { open(prefecture) } label: {
            VStack(spacing: 0) {
                Text(Self.shortName(prefecture))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? WebTheme.foreground : WebTheme.text3)
                // 区切りは県の頁の見出しと同じ（細い空白の「12 / 128」）。北海道でも幅 44 に収まる
                // すべて押した県は数の代わりに「制覇」
                Text(complete ? MichiStampText.completeSeal : on ? MichiStampText.count(have, total) : "\(total)")
                    .font(complete ? .system(size: 12, weight: .bold) : JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(on ? WebTheme.accent : WebTheme.text3)
                    .fixedSize()
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(on ? Self.onFill : Self.regionFill(prefecture), in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottomLeading) {
                if on, total > 0 {
                    GeometryReader { geo in
                        Rectangle().fill(WebTheme.accent)
                            .frame(width: max(geo.size.width * 0.08, geo.size.width * CGFloat(have) / CGFloat(total)), height: 4)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? WebTheme.accent.opacity(complete ? 1 : 0.6) : .clear,
                                                                  lineWidth: complete ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(complete ? MichiStampText.completeAccessibility(prefecture)
                                     : MichiStampText.tileAccessibility(prefecture, have: have, total: total))
        .accessibilityIdentifier("michi.tile.\(prefecture)")
    }
}
