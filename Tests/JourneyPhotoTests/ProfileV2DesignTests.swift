import XCTest
@testable import JourneyPhoto

/// デザイン v2 の第5段（マイページ・人のページ・プロフィールの編集・フォローの一覧・お気に入り・
/// 行きたい場所・アルバム・招待・バッジの棚・名前の横）の見た目の決まりを見張る（2026-10-14）。
///
/// 画面は Linux の模型では描けないので、**値**と**書いてあること**を見る。直しを戻すと落ちる。
/// owner の好み（CLAUDE.md）が板より優先する所は、その旨をメッセージに書いてある。
final class ProfileV2DesignTests: XCTestCase {

    private func slice(_ text: String, from start: String, to end: String) throws -> String {
        let lower = try XCTUnwrap(text.range(of: start), "「\(start)」が見つからない")
        let upper = try XCTUnwrap(text.range(of: end, range: lower.upperBound..<text.endIndex), "「\(end)」が見つからない")
        return String(text[lower.lowerBound..<upper.lowerBound])
    }

    // MARK: - 物差し

    /// 写真の格子（板 v2 MyPage・UserProfile の `.g3`: 3 列・すき間 2・縦長 4:5）と画面の端 16
    func testProfileGridAndGutter() {
        XCTAssertEqual(ProfileV2.gridColumns, 3)
        XCTAssertEqual(ProfileV2.gridSpacing, 2, "v1 の 4 に戻っている")
        XCTAssertEqual(ProfileV2.gridAspect, 0.8, accuracy: 0.0001, "板 v2 は縦長 4:5")
        XCTAssertEqual(ProfileV2.gutter, JPSpace.gutter)
        XCTAssertEqual(ProfileV2.gutter, 16, "v1 の 20 に戻っている")
        XCTAssertEqual(ProfileTabStyle.gap, 24, "区分の札の間は 24（#418 案A。v2 の 22 に戻っている）")
    }

    /// カバーとアイコン（帯 150＝2026-12-02 owner の決定・札 #794 の案 A「表紙は細く残す」。前は 240・板 v2 は 196。
    /// アイコン 88 を 44 重ねる・黒 4 の縁。カバーの無い人は 72）
    func testCoverMetrics() {
        XCTAssertEqual(ProfileCover.height, 150, "owner の決定（2026-12-02・案 A）は 150。前の 240 に戻っている")
        XCTAssertEqual(ProfileCover.avatarSize, 88)
        XCTAssertEqual(ProfileCover.avatarOverlap, 44)
        XCTAssertEqual(ProfileCover.compactAvatarSize, 72)
        XCTAssertEqual(ProfileCover.cutoutWidth, 4)
    }

    /// カバーの下端は**多段で溶かす**（2026-10-28 owner が案A を選び、値を直した・`ProfileCoverFade`）。
    /// 初めは 40% の透明から下端の黒まで1本の直線で「バッサリ黒」。案A の1回目は 40% から濃くして
    /// 帯の 6 割から下がほぼ黒になり、owner「元の写真のほとんど映ってないかも」。
    /// 2026-12-02（札 #794・帯を 150 に）: 溶かし始めを 80% に下げた（マイページ案 A の模型の下 30pt）。段の濃さはそのまま
    func testCoverBottomFadesInSteps() throws {
        let stops = ProfileCoverFade.stops
        XCTAssertEqual(stops.map(\.opacity), [0.25, 0, 0, 0.03, 0.10, 0.22, 0.42, 0.70, 1.0],
                       "段（80% から 0, .03, .10, .22, .42, .70, 1.0）でない")
        let locations = stops.map(\.location)
        let want: [CGFloat] = [0, 0.4, 0.8] + (1...6).map { 0.8 + 0.2 * CGFloat($0) / 6 }
        XCTAssertEqual(locations.count, want.count)
        for (got, expected) in zip(locations, want) {
            XCTAssertEqual(got, expected, accuracy: 0.0001, "段の位置がずれている（80% から下端まで等間隔）")
        }
        XCTAssertEqual(stops.last?.location, 1)
        XCTAssertEqual(stops.last?.opacity, 1, "下端でちょうど黒（地の黒と継ぎ目が出ない）")
        // 帯の上 8 割は写真がそのまま見える（上端の歯車の地は 40% で消え、80% まで透明）
        XCTAssertEqual(ProfileCoverFade.fadeStart, 0.8, accuracy: 0.0001, "透明の所が上がっている（細い帯の写真が隠れる）")
        // 入りは緩い（継ぎ目の上端に線を出さない）: 最初の段の濃さの上がり方は 1pt あたり 1% 未満
        let fade = Array(stops.dropFirst(2))
        let first = (fade[1].opacity - fade[0].opacity) / Double((fade[1].location - fade[0].location) * ProfileCover.height)
        XCTAssertLessThan(first, 0.01, "入りが急")

        // マイページ・人のページは同じ部品（`ProfileCover`）で、掛けは共通の `ProfileCoverFade` だけ
        let cover = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileCover.swift")
        let band = try slice(cover, from: "private func band(", to: "struct ProfileCoverFade")
        XCTAssertTrue(band.contains("ProfileCoverFade()"), "カバーの掛けが共通の部品を使っていない")
        XCTAssertFalse(band.contains("LinearGradient("), "カバーに直書きの掛けが残っている")
        for path in ["Features/Profile/MyPageView.swift", "Features/Profile/UserProfileView.swift"] {
            XCTAssertTrue(try AppSources.text("Sources/JourneyPhoto/" + path).contains("ProfileCover(url:"), "\(path) がカバーの共通の部品を使っていない")
        }
    }

    /// 押せるもの 44（見た目が小さくても当たりは 44）
    func testTapTargetsReach44() {
        XCTAssertEqual(ProfileV2.headerButtonHeight + 2 * ProfileV2.tapSlack(visible: ProfileV2.headerButtonHeight),
                       WebTheme.minTapTarget)
        XCTAssertEqual(ProfileV2.followButtonHeight + 2 * ProfileV2.tapSlack(visible: ProfileV2.followButtonHeight),
                       WebTheme.minTapTarget)
        XCTAssertEqual(JPHeight.inlineButton + 2 * ProfileV2.tapSlack(visible: JPHeight.inlineButton),
                       WebTheme.minTapTarget)
        XCTAssertEqual(ProfileV2.tapSlack(visible: 60), 0, "大きいものは広げない")
        XCTAssertGreaterThanOrEqual(HighlightsRow.ringSide, WebTheme.minTapTarget)
        XCTAssertEqual(HighlightsRow.ringSide, 64)
        XCTAssertEqual(FollowListView.followButtonMinWidth, 96)
    }

    // MARK: - 選んでいるタブは真鍮（owner の好み）

    func testProfileTabsSelectBrass() throws {
        let bar = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileTabBar.swift")
        XCTAssertTrue(bar.contains("selected ? WebTheme.accent : WebTheme.text3"), "選んでいる札の字が真鍮でない")
        // 2026-10-24: 下線は選んだ札にだけ1本描き、選び替えで滑らせる（`matchedGeometryEffect`）
        XCTAssertTrue(bar.contains("if selected {\n                        RoundedRectangle(cornerRadius: ProfileTabStyle.underlineRadius)\n                            .fill(WebTheme.accent)"),
                      "下線が真鍮でない")
        XCTAssertTrue(bar.contains(".frame(height: JPStroke.emphasis)"), "下線は 2pt")
        XCTAssertFalse(bar.contains("selected ? Color.white : WebTheme.faint"), "v1 の白い選択に戻っている")
        XCTAssertTrue(bar.contains(".fill(Color.white.opacity(ProfileTabStyle.lineOpacity(stuck: stuck)))"), "区切り線は白 8%（留まると 12%）")
        XCTAssertTrue(bar.contains("accessibilityAddTraits(selected ? .isSelected : [])"), "色だけで選択を言っている")
        XCTAssertTrue(bar.contains(".accessibilityIdentifier(option.tabIdentifier)"), "画面写真の目印を落とした")
        XCTAssertEqual(ProfileTab.posts.tabIdentifier, "profile.tab.posts", "画面写真の目印が変わった")

        // 2026-10-31（#426）: フォロー一覧もマイページと同じ札の部品（真鍮の字と下線は部品が持つ）
        let follow = try AppSources.text("Sources/JourneyPhoto/Features/Profile/FollowListView.swift")
        XCTAssertTrue(follow.contains("ProfileTabSection(tabs: Kind.order, selection: selection,"), "フォロー一覧の切り替えが共通の札でない")
        XCTAssertFalse(follow.contains("WebTheme.foreground : WebTheme.muted2"), "v1 の白い選択に戻っている")
        XCTAssertEqual(FollowListView.Kind.order, [.followers, .following], "札の並びが板（フォロワー → フォロー中）と違う")
    }

    /// 「行きたい場所」のタブ名はマイページのタブ名（owner の決め）。4 つ目は 2026-10-16 に「お気に入り」→「保存」
    /// （メニューの「保存した写真」と呼び名をそろえた・板 v2 の「保存」。プロフィールの編集の「保存」と同じ字になる点は承知の上）
    func testMyPageTabNames() {
        XCTAssertEqual(ProfileTab.tabs(isMe: true).map(\.label), ["投稿", "旅の記録", "行きたい場所", "保存"])
        XCTAssertEqual(ProfileTab.tabs(isMe: false).map(\.label), ["投稿", "マップ"])
    }

    // MARK: - マイページ・人のページ

    func testGridsUseTheV2Grid() throws {
        for path in ["Features/Profile/MyPageView.swift", "Features/Profile/UserProfileView.swift"] {
            let text = try AppSources.text("Sources/JourneyPhoto/" + path)
            XCTAssertTrue(text.contains("private let columns = ProfileV2.gridItems"), path)
            XCTAssertTrue(text.contains("aspect: ProfileV2.gridAspect"), "\(path) の格子が縦長 4:5 でない")
            XCTAssertTrue(text.contains("spacing: ProfileV2.gridSpacing"), path)
            XCTAssertFalse(text.contains("GridItem(.flexible(), spacing: 4)"), "\(path) が v1 の 4pt に戻っている")
        }
    }

    /// 数の札は同じ部品（数字は owner の好みの `statNumber`・名前は 12 の text-3）
    func testStatsShareOnePart() throws {
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileV2Parts.swift")
        let stat = try slice(parts, from: "struct ProfileStat", to: "struct ProfileOutlinePill")
        XCTAssertTrue(stat.contains(".font(JPFont.statNumber)"), "数字は owner の好み（2026-10-02）の SF semibold")
        XCTAssertTrue(stat.contains(".foregroundStyle(WebTheme.foreground)"), "数は白（合図ではない）")
        XCTAssertFalse(stat.contains("WebTheme.accent"), "数を真鍮にしない")
        XCTAssertTrue(stat.contains(".font(JPFont.caption)") && stat.contains("WebTheme.text3"))

        let mine = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertTrue(mine.contains("ProfileStat(value: value, label: label)"))
        let user = try AppSources.text("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        let countText = try slice(user, from: "private func countText", to: "private static let countTapSlack")
        XCTAssertTrue(countText.contains("ProfileStat(value: item.value, label: item.label)"), "人のページの数が v1 の1行に戻っている")
    }

    /// 人のページのフォロー: 白の塗り（写真のある画面の主ボタン）／フォロー中は線＋▾（形で分ける）
    func testUserProfileFollowButtonShapes() throws {
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileV2Parts.swift")
        let label = try slice(parts, from: "struct ProfileFollowButtonLabel", to: "\n}\n")
        // 形は「メッセージ」と同じ修飾子（2026-11-10 に分けた）。フォローしていなければ塗り、フォロー中は線
        XCTAssertTrue(label.contains(".profileHeaderButton(filled: !isFollowing)"))
        let shape = try slice(parts, from: "func profileHeaderButton(filled: Bool)", to: "\n    }\n")
        XCTAssertTrue(shape.contains("filled ? WebTheme.accentBackground : Color.clear"))
        XCTAssertTrue(shape.contains("filled ? Color.clear : WebTheme.line"), "フォロー中の線が無い")
        XCTAssertTrue(label.contains("chevron.down"), "フォロー中の ▾ が無い（色だけで状態を言う）")
        let user = try AppSources.text("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        XCTAssertTrue(user.contains("ProfileFollowButtonLabel(isFollowing: model.isFollowing)"))
        XCTAssertFalse(user.contains("FollowPill("), "v1 の札に戻っている")
        XCTAssertTrue(user.contains(".unfollowConfirmation(isPresented: $showUnfollowConfirm)"), "外す確認を落とした")
    }

    /// 「プロフィールを編集」の縁は v2 の白 14%（v1 の 28% に戻さない）。目印は1つ
    func testEditButtonIsV2Outline() throws {
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileV2Parts.swift")
        let pill = try slice(parts, from: "struct ProfileOutlinePill", to: "struct ProfileFollowButtonLabel")
        XCTAssertTrue(pill.contains(".jpOutlineButton(.inline)"), "編集の線のボタンが土台の線の小ボタンでない")
        XCTAssertFalse(pill.contains("strokeBorder("), "線の小ボタンの縁を画面に書き直している")
        let mine = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertFalse(mine.contains("Color.white.opacity(0.28)"))
        XCTAssertEqual(mine.components(separatedBy: ".accessibilityIdentifier(\"mypage.edit\")").count - 1, 1,
                       "編集の目印は1か所")
    }

    /// 🔴 マイページの見出し（2026-10-30 owner #415・案 ①②）: 数は**顔の右**、「編集」は**名前の段の右端**。
    /// カバーの有無で並びを割らない（以前は有無で編集の置き場が割れていた）
    func testMyPageHeaderPutsStatsBesideAvatarAndEditOnNameRow() throws {
        let mine = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        let header = try slice(mine, from: "private func header(_ profile: UserProfile)", to: "private func avatar(")
        // 顔の段: 顔 → 数（顔の下端にそろえる）
        // 切り出しの終わりは各段の閉じかっこ（段の外へ出したら見つからずに落ちる）
        let avatarRow = try slice(header, from: "HStack(alignment: .bottom, spacing: MyPageHeaderLayout.avatarStatsGap)",
                                  to: "\n            }\n            VStack(alignment: .leading, spacing: JPSpace.xxs)")
        let face = try XCTUnwrap(avatarRow.range(of: "avatar(profile"), "顔の段に顔が無い")
        let stats = try XCTUnwrap(avatarRow.range(of: "stats\n"), "数が顔の段に無い（BGM の下へ戻っている）")
        XCTAssertLessThan(face.lowerBound, stats.lowerBound, "数が顔の右でない")
        // 名前の段: 名前 → 右端に「編集」
        let nameRow = try slice(header, from: "HStack(alignment: .center, spacing: MyPageHeaderLayout.nameEditGap)",
                                to: "\n                }\n                handleLine(profile)")
        let name = try XCTUnwrap(nameRow.range(of: "nameLine(profile)"))
        let edit = try XCTUnwrap(nameRow.range(of: "editLink()"), "「編集」が名前の段に無い")
        XCTAssertLessThan(name.lowerBound, edit.lowerBound, "「編集」が名前の右でない")
        // カバーの有無で置き場を割らない
        XCTAssertEqual(mine.components(separatedBy: "editLink(").count - 1, 2, "「編集」の呼び出しは名前の段の1か所だけ")
        XCTAssertFalse(header.contains("if bandShown {"), "カバーの有無で見出しの並びが割れている")
        // 数は見出しの外（旅の記録の上）に置かない
        let scroll = try slice(mine, from: "private func scroll(topInset: CGFloat", to: "private func reloadAll()")
        XCTAssertFalse(scroll.contains("stats\n"), "数が見出しの外にも残っている")
        // 字は「編集」、読み上げは「プロフィールを編集」
        XCTAssertEqual(MyPageHeaderLayout.editTitle, L("編集", "Edit"))
        let link = try slice(mine, from: "private func editLink()", to: "private func nameLine(")
        XCTAssertTrue(link.contains(".accessibilityLabel(L(\"プロフィールを編集\", \"Edit profile\"))"), "読み上げが変わった")
        XCTAssertTrue(link.contains("ProfileOutlinePill(title: MyPageHeaderLayout.editTitle)"), "今の線のボタンの型を使っていない")
        XCTAssertTrue(link.contains("NavigationLink { ProfileEditView() }"), "行き先が変わった")
    }

    /// 顔の右の狭い列でも、数と名前を1行に保つ（2 行に折れて「1234 / 5」にしない）。
    /// マイページの列だけ（人のページの `ProfileStat` には付けない）
    func testMyPageStatStaysOnOneLine() throws {
        let mine = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        let cell = try slice(mine, from: "private func statCell(", to: "private var travelSummary")
        XCTAssertTrue(cell.contains(".lineLimit(1)"), "数が2行に折れうる")
        XCTAssertTrue(cell.contains(".minimumScaleFactor(MyPageHeaderLayout.statMinimumScale)"), "狭い列で縮めない")
        XCTAssertGreaterThan(MyPageHeaderLayout.statMinimumScale, 0.5, "縮めすぎ")
        XCTAssertLessThan(MyPageHeaderLayout.statMinimumScale, 1, "縮めない値")
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileV2Parts.swift")
        let stat = try slice(parts, from: "struct ProfileStat", to: "struct ProfileOutlinePill")
        XCTAssertFalse(stat.contains("minimumScaleFactor"), "人のページの数まで縮めている")
    }

    /// 顔の段の寸法（板: 顔と数の間 16・列の間 8・名前と編集の間 12）。カバーが無い人は
    /// 顔の段が右上の設定の丸と同じ高さなので、数の右に丸の幅（44）を空ける
    func testMyPageHeaderLayoutMetrics() {
        XCTAssertEqual(MyPageHeaderLayout.avatarStatsGap, 16)
        XCTAssertEqual(MyPageHeaderLayout.statColumnGap, 8)
        XCTAssertEqual(MyPageHeaderLayout.nameEditGap, 12)
        XCTAssertEqual(MyPageHeaderLayout.statsTrailingReserve(coverBand: true), 0)
        XCTAssertEqual(MyPageHeaderLayout.statsTrailingReserve(coverBand: false), WebTheme.minTapTarget)
    }

    /// 旅の記録の眉ラベルは土台の部品（同じ形を画面に書かない）
    func testTravelRecordUsesFoundationEyebrow() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Profile/TravelRecordView.swift")
        XCTAssertTrue(view.contains("JPEyebrowLine(L(\"これまでの旅\""), "土台の JPEyebrowLine を使っていない")
        XCTAssertFalse(view.contains(".tracking(2)"), "眉ラベルを画面に書き直している")
        XCTAssertFalse(view.contains("LinearGradient(colors: [WebTheme.accent.opacity(0.6)"), "消える線を画面に書き直している")
        XCTAssertTrue(view.contains(".font(JPFont.figureLarge)"), "距離は字の段の Figure L")
    }

    /// 行きたい場所: 外すのは真鍮の旗（いいねの白いハートと分ける）・名前は明朝の下限 18
    func testWishlistRowsUseBrassFlag() throws {
        let mine = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        let official = try slice(mine, from: "private func officialWishlistRow", to: "private func wishlistRow")
        let derived = try slice(mine, from: "private func wishlistRow", to: "private var wishlistDivider")
        for row in [official, derived] {
            XCTAssertTrue(row.contains("Image(systemName: \"flag.fill\")"))
            XCTAssertTrue(row.contains(".foregroundStyle(WebTheme.accent)"))
            XCTAssertFalse(row.contains("heart.fill"), "v1 のハートに戻っている")
            XCTAssertTrue(row.contains(".font(JPFont.rowTitle)"), "名前は明朝（下限 18）")
            XCTAssertTrue(row.contains("を「行きたい」から外す"), "外すボタンの読み上げを落とした")
        }
        XCTAssertTrue(mine.contains("JPEyebrowLine(L(\"すべての行きたい場所"), "節の見出しが眉でない")
        XCTAssertTrue(mine.contains("EmptyState(icon: nil, title: L(\"行きたい場所はまだありません\""))
    }

    // MARK: - プロフィールの編集

    func testProfileEditIsTwoColumnTable() throws {
        XCTAssertEqual(ProfileEditView.labelColumn, 104)
        // 見本の帯と顔は人のページと同じ寸法（2026-12-15・前は板 v2 ProfileEdit の 84 で、人のページの 88 と割れていた）
        XCTAssertEqual(ProfileEditPreview.coverHeight, ProfileCover.height)
        XCTAssertEqual(ProfileEditPreview.avatarSide, ProfileCover.avatarSize)
        XCTAssertEqual(ProfileEditPreview.avatarOverlap, ProfileCover.avatarOverlap)
        let edit = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileEditView.swift")
        let labeled = try slice(edit, from: "private func labeled<Field: View>", to: "private func linkRow")
        XCTAssertTrue(labeled.contains(".frame(width: Self.labelColumn, alignment: .leading)"))
        XCTAssertTrue(labeled.contains(".frame(minHeight: JPHeight.row)"))
        XCTAssertFalse(labeled.contains("strokeBorder(WebTheme.outline"), "板 v2 は欄の縁を消した")
        XCTAssertTrue(labeled.contains(".accessibilityLabel(title)"), "欄の読み上げの名前を落とした")
        XCTAssertTrue(labeled.contains("WebTheme.danger"), "上限を超えた知らせを落とした")
        // 2026-11-12 owner 案 A で「名前の横のバッジ」の節を外したので、行の部品の次は BGM の節
        let link = try slice(edit, from: "private func linkRow", to: "/// BGM（モック2-9 の「BGM」の行）")
        XCTAssertTrue(link.contains(".foregroundStyle(WebTheme.accent)"), "BGM の行の印は真鍮（黒地の上）")
    }

    /// 編集の上は「ほかの人からの見え方」の見本で、欄は見本と同じ順（2026-12-15 owner「もっとシンプルかつわかりやすく」
    /// 「他人からの見え方とかもよくわからん」）。カバーの候補の列・帯の上の札・別の画面の「見え方」は外した
    func testProfileEditStartsWithLivePreview() throws {
        let edit = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileEditView.swift")
        let body = try slice(edit, from: "    var body: some View {", to: "static var stagedNote")
        let preview = try XCTUnwrap(body.range(of: "previewSection"))
        // 欄は見本の上から下と同じ順
        var last = preview.upperBound
        for field in ["L(\"表示名\"", "L(\"ユーザー名\"", "L(\"居住地\"", "L(\"ひとこと\"", "L(\"自己紹介\"",
                      "ThemeColorField(", "bgmSection", "HighlightCreateSection()", "linksSection"] {
            let at = try XCTUnwrap(body.range(of: field, range: last..<body.endIndex), "\(field) が見本の順に並んでいない")
            last = at.upperBound
        }
        XCTAssertFalse(body.contains("CoverPickRow("), "カバーの候補が編集の上に戻っている（シートの中だけ）")
        XCTAssertFalse(edit.contains("ProfileLooksView"), "見え方の別の画面が残っている")
        XCTAssertFalse(edit.contains("バッジは選択画面で決定します"), "古い案内の一言が残っている")
        // 見本は打った値をそのまま渡す（保存した値ではない）
        let section = try slice(edit, from: "private var previewSection", to: "private func runCoverChoice")
        for value in ["name: displayName", "username: username", "home: homeLocation", "status: statusText", "bio: bio",
                      "themeColor: themeColor", "songs: ProfileSongs.playable(songs)"] {
            XCTAssertTrue(section.contains(value), "見本に \(value) を渡していない")
        }
        // 人のページにも曲を出す（見本が本物と違わないように）
        let others = try AppSources.text("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        XCTAssertTrue(others.contains("ProfileBgmCarousel(songs: songs)"), "人のページに BGM が無い（見本と違う）")
    }

    /// ページに出す曲は鳴らせる曲だけ、5曲まで（マイページ・人のページ・編集の見本で同じ）
    func testPlayableSongsMatchPage() {
        let ok = Photo.Song(title: "A", artist: "x", artwork: nil, previewUrl: "https://example.com/a.m4a", trackUrl: nil, startSec: nil)
        let silent = Photo.Song(title: "B", artist: "x", artwork: nil, previewUrl: "", trackUrl: nil, startSec: nil)
        let untitled = Photo.Song(title: "", artist: "x", artwork: nil, previewUrl: "https://example.com/c.m4a", trackUrl: nil, startSec: nil)
        XCTAssertEqual(ProfileSongs.playable([silent, ok, untitled]).map(\.title), ["A"])
        XCTAssertEqual(ProfileSongs.playable(Array(repeating: ok, count: 7)).count, ProfileSongs.max)
    }

    /// 自己紹介の欄は空でも5行分を開ける（owner 2026-10-12: 枠が小さい・#227）
    func testBioFieldIsTall() throws {
        XCTAssertEqual(ProfileEditView.bioLines.lowerBound, 5, "自己紹介の欄が小さい（2行に戻っている）")
        XCTAssertEqual(ProfileEditView.bioLines.upperBound, 12)
        let edit = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileEditView.swift")
        let bio = try slice(edit, from: "labeled(L(\"自己紹介\", \"Bio\")", to: "} header:")
        XCTAssertTrue(bio.contains(".lineLimit(Self.bioLines)"), "自己紹介の欄が bioLines を使っていない")
    }

    // MARK: - フォロー一覧

    func testFollowListRowsAndButton() throws {
        let follow = try AppSources.text("Sources/JourneyPhoto/Features/Profile/FollowListView.swift")
        let button = try slice(follow, from: "private func followButton", to: "nonisolated static let followButtonMinWidth")
        XCTAssertTrue(button.contains("minHeight: JPHeight.inlineButton"))
        XCTAssertTrue(button.contains("isFollowing ? WebTheme.line : Color.clear"), "フォロー中の線は v2 の白 14%")
        XCTAssertFalse(button.contains("0.28"))
        XCTAssertTrue(follow.contains(".frame(minHeight: JPHeight.tallRow)"), "人の行は 64")
        XCTAssertTrue(follow.contains("ErrorBanner(message: errorMessage"), "失敗が共通の並びでない")
        XCTAssertFalse(follow.contains(".foregroundStyle(.secondary)"), "系統の灰を使っている")
    }

    // MARK: - 主ボタンの色（owner の好み: 写真の無い画面は真鍮・写真のある画面は白）

    func testPrimaryButtonColors() throws {
        let albums = try AppSources.text("Sources/JourneyPhoto/Features/Albums/AlbumsView.swift")
        XCTAssertTrue(albums.contains(".jpPillButton(.main(onPhoto: false))"), "アルバムの一覧は写真の無い画面＝真鍮")
        XCTAssertTrue(albums.contains("private func openInvite()"))
        XCTAssertEqual(albums.components(separatedBy: "InviteLink.token(from: inviteText)").count - 1, 1,
                       "招待を開く処理が2か所にある")
        XCTAssertTrue(albums.contains(".accessibilityLabel(L(\"アルバムの操作\""))

        let invite = try AppSources.text("Sources/JourneyPhoto/Features/Albums/InviteView.swift")
        XCTAssertTrue(invite.contains(".jpPillButton(.main(onPhoto: true))"), "招待は写真のある画面＝白")
        XCTAssertTrue(invite.contains("PhotoDetailView(photo: photo, fromPublicFeed: false, context: photos)"),
                      "写真を開く口を落とした")
        XCTAssertTrue(invite.contains("ForEach(Array(photos.enumerated()), id: \\.element.id)"),
                      "格子を畳むと5枚目からが開けない（全部の写真を並べる）")
        XCTAssertFalse(invite.contains("photos.prefix("), "格子を畳むと5枚目からが開けない")

        let nameSide = try AppSources.text("Sources/JourneyPhoto/Features/Profile/NameSideBadgeView.swift")
        XCTAssertTrue(nameSide.contains(".jpPillButton(.main(onPhoto: false))"), "決めるは真鍮の塗り＋墨")
        XCTAssertTrue(nameSide.contains("JPEyebrowLine(L(\"持っているバッジ\""))
        XCTAssertTrue(nameSide.contains(".jpCardFace(fill: WebTheme.background)"),
                      "見え方の下見は黒地の札（マイページと同じ地）")
    }

    // MARK: - お気に入り（いいねした写真）

    func testFavoritesHeaderAndHero() throws {
        XCTAssertEqual(FavoritesView.heroHeight, 280)
        let fav = try AppSources.text("Sources/JourneyPhoto/Features/Profile/FavoritesView.swift")
        XCTAssertTrue(fav.contains(".jpEyebrow()") && fav.contains(".foregroundStyle(WebTheme.accent)"), "眉が無い")
        XCTAssertTrue(fav.contains(".font(JPFont.screenTitle)"), "題が明朝でない")
        let hero = try slice(fav, from: "private func hero", to: "private func refilter")
        XCTAssertTrue(hero.contains(".foregroundStyle(Color.white)"), "写真の上は白だけ")
        XCTAssertFalse(hero.contains("WebTheme.accent"), "写真の上に真鍮を置いている")
    }

    // MARK: - バッジの棚

    func testShelfProgressAndMedals() throws {
        XCTAssertEqual(BadgeShelfRules.medalSide, 84)
        XCTAssertEqual(BadgeShelfRules.progress(earned: 7, total: 12), 7.0 / 12.0, accuracy: 0.0001)
        XCTAssertEqual(BadgeShelfRules.progress(earned: 0, total: 0), 0)
        XCTAssertEqual(BadgeShelfRules.progress(earned: 13, total: 12), 1, "持っている数が多くても線ははみ出さない")
        let shelf = try AppSources.text("Sources/JourneyPhoto/Features/Profile/BadgeShelfView.swift")
        XCTAssertTrue(shelf.contains("NameSideChoice.patch(profile: profile, selected: nil, style: profile.chosenProMark)"),
                      "「外す」は名前の横の画面の「なし」と同じ部分更新")
        XCTAssertTrue(shelf.contains("\"shelf.medal.\\(item.key)\""), "メダルの目印を落とした")
        XCTAssertFalse(shelf.contains("ProMarkColors.color(0x0B0B0B)"), "v1 の札の地に戻っている")
    }
}
