import XCTest
@testable import JourneyPhoto

/// すれちがいの画面のつなぎ（読み直し 2026-10-16 の直し）。画面は Linux で動かせないので、書き方を見張る
final class PassWiringTests: XCTestCase {

    /// 🔴 札が空の間は子が無く `.task` が走らない・時計で 18 時を待つとロック中に越えて古いまま →
    /// 札は中身だけ。写真を引くのも「いま」を入れ直すのもホーム（`LazyVStack` の外）
    func testHomeSlotIsContentOnlyAndGalleryRefreshesNow() throws {
        let slot = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassHomeSlot.swift")
        XCTAssertFalse(slot.contains(".task"), "札に .task が残っている")
        XCTAssertFalse(slot.contains("Task.sleep"), "時計で 18 時を待っている")
        XCTAssertFalse(slot.contains("@State"), "札が自分で「いま」を持っている")
        let gallery = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        XCTAssertTrue(gallery.contains("await pass.resolve(gallery: environment.gallery, profiles: environment.profiles, now: now)"))
        XCTAssertTrue(gallery.contains("if phase == .active { passNow = Date() }"), "前面に来ても「いま」を入れ直さない")
        XCTAssertTrue(gallery.contains(".onChange(of: pass.openRequests) { _, _ in\n            passNow = Date()"),
                      "知らせを押しても「いま」を入れ直さない")
    }

    /// カードの「…」（通報・ブロック・帳から外す）が束の画面と帳の両方にある（審査 1.2）
    func testCardsHaveReportBlockAndRemove() throws {
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardMenu.swift")
        for word in ["通報する", "この人をブロック", "すれちがい帳から外す"] { XCTAssertTrue(menu.contains(word), word) }
        for path in ["Features/Pass/PassViewerView.swift", "Features/Pass/PassBookView.swift"] {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            XCTAssertTrue(text.contains("PassCardMenu(content:"), "\(path) に「…」が無い")
            XCTAssertTrue(text.contains("ReportSheet(photoId: target.photo.id"), "\(path) から通報できない")
            XCTAssertTrue(text.contains(".blockConfirmation(presenting: $blockTarget)"), "\(path) のブロックに確認が無い")
            XCTAssertTrue(text.contains("pass.remove("), "\(path) から帳から外せない")
        }
        let back = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCards.swift")
        XCTAssertTrue(back.contains("Text(PassPrivacyText.noteSource)"), "ひとことが届いた文だと分からない")
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassViewerView.swift")
        XCTAssertTrue(viewer.contains("Text(PassPrivacyText.thanksNotice)"), "「ありがとう」が名前つきのいいねだと言わない")
    }

    /// 二度目の読み直し: 束の画面にトースト・ひとことの通報は写真の通報と分ける・写真は全面で見られる
    func testViewerShowsToastsAndSeparatesNoteReports() throws {
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassViewerView.swift")
        XCTAssertTrue(viewer.contains(".overlay(alignment: .top) { ToastOverlay() }"), "束の画面にトーストが出ない")
        XCTAssertTrue(viewer.contains("PassPhotoFullView(photo: photo)"), "写真を全面で見られない")
        XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassSpinCard.swift").contains(".allowsHitTesting(!back)"),
                      "裏を見ている間に表の写真が押せる")
        for path in ["Features/Pass/PassViewerView.swift", "Features/Pass/PassBookView.swift"] {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            XCTAssertTrue(text.contains("ReportSheet(photoId: target.photo.id, ownerId: nil, passNote: target.card.writtenText,"),
                          "\(path) のひとことの通報が写真の通報になっている")
            XCTAssertTrue(text.contains("pass.setNoteHidden("), "\(path) でひとことを伏せられない")
        }
        let sheet = try AppSources.code("Sources/JourneyPhoto/Features/Social/ReportSheet.swift")
        XCTAssertTrue(sheet.contains("passNote.map { ModerationService.passNoteReportNote($0, note: note) }"))
        XCTAssertTrue(sheet.contains("if comment == nil && passNote == nil {\n                hidden.markReported"),
                      "ひとことの通報で写真を隠している")
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardMenu.swift")
        for word in ["写真を通報する", "書かれた言葉を通報する", "ひとことを伏せる", "ひとことを出す"] {
            XCTAssertTrue(menu.contains(word), word)
        }
        let pick = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardPickView.swift")
        XCTAssertTrue(pick.contains("PassExchange.noteProblem(note)"), "超えた訳を出さない")
        XCTAssertTrue(pick.contains("foregroundStyle(PassExchange.noteProblem(note) == nil ? WebTheme.text3 : WebTheme.danger)"),
                      "ひとことの字数が、発・着のエラーで赤くなる")
        XCTAssertFalse(pick.contains("foregroundStyle(noteTooLong"), "ひとことの字数が別の欄のエラーを見ている")
    }

    /// きっぷ（案C）: 表は写真・眉・区間・破線・改札の穴、裏は帯・ご案内・4つの欄
    func testTicketShape() throws {
        let cards = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCards.swift")
        // 2026-10-17 マルス券: 表の改札の穴はやめ（破線は裏へ）、種類の名は「乗車券」の位置（`face.headline`）
        for part in ["PassTicketArrow()", "PassTicketDash(shine: shine)", "PassTicketHead(text: face.headline)",
                     "PassTicketHead(text: L(\"ご案内\", \"NOTICE\"))", "face.fields", "PassTicketEdge(kind: face.kind, corner: corner, shine: shine)"] {
            XCTAssertTrue(cards.contains(part), "きっぷに \(part) が無い")
        }
        let ticket = try AppSources.code("Sources/JourneyPhoto/Core/Text/PassTicket.swift")
        for part in ["L(\"発行\", \"Issued by\")", "L(\"有効\", \"Valid\")", "L(\"区間\", \"Route\")",
                     "L(\"回数\", \"Times\")", "L(\"日付\", \"Date\")"] {
            XCTAssertTrue(ticket.contains(part), "きっぷの欄に \(part) が無い")
        }
        XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassBookView.swift").contains("PassTicketSlot(content: content)"))
    }

    /// 三度目の読み直し: 縁は外側・光は後ろ・見本は縮めない・裏は裏のときだけ押せる・通報の終わりで伏せる
    func testEdgeOutsideAndReportFollowUps() throws {
        let cards = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCards.swift")
        let edge = try XCTUnwrap(cards.range(of: "struct PassTicketEdge")).upperBound
        let glow = try XCTUnwrap(cards.range(of: "struct PassTicketGlow")).lowerBound
        let edgeBody = String(cards[edge..<glow])
        XCTAssertTrue(edgeBody.contains(".padding(firstInset)"), "縁を内側に引いている（写真に真鍮がかかる）")
        XCTAssertFalse(edgeBody.contains(".shadow("), "「はじめて」の光を縁に付けている（写真に光が落ちる）")
        XCTAssertEqual(cards.components(separatedBy: ".background { PassTicketGlow(").count - 1, 3)
        // 2026-10-17 判断: 表と裏は固定の字（文字を大きくする設定では変わらない・読み上げで全部読める）なので
        // `.dynamicTypeSize` を付けない。小さなきっぷ（帳の札・ホームの束）もマルス券の縮小版にしたので同じく固定の字
        XCTAssertFalse(cards.contains(".dynamicTypeSize("), "固定の字の札に効かない文字の大きさの上限が残っている")
        let front = try XCTUnwrap(cards.range(of: "struct PassCardFront")).lowerBound
        let full = try XCTUnwrap(cards.range(of: "struct PassPhotoFullView")).lowerBound
        XCTAssertFalse(cards[front..<full].contains(".font(JPFont."),
                       "きっぷ（表・裏・小さなきっぷ）に設定で大きくなる字が入った（固定の字の判断が崩れる・札からはみ出す）")
        let pick = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardPickView.swift")
        XCTAssertFalse(pick.contains("scaleEffect"), "見本を縮めて字が 12pt を割る")
        XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassSpinCard.swift").contains(".allowsHitTesting(back)"))
        for path in ["Features/Pass/PassViewerView.swift", "Features/Pass/PassBookView.swift"] {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            XCTAssertTrue(text.contains("onReported: { pass.markNoteReported(target.id) })"), "\(path): 通報したひとことを伏せない")
            XCTAssertTrue(text.contains("carriedPassNote: target.card.noteReported == true ? target.card.writtenText : nil)"),
                          "\(path): 写真の通報でひとことの通報が消える")
        }
        let sheet = try AppSources.code("Sources/JourneyPhoto/Features/Social/ReportSheet.swift")
        XCTAssertTrue(sheet.contains("onReported?()"))
        XCTAssertTrue(sheet.contains("carriedPassNote.map { ModerationService.photoReportWithPassNote(note, passNote: $0) }"))
        // 置き換わりの注記は 2026-12-10 に消した（長い説明の移し先）。前のひとことの通報は補足に入れて送るので失わない
        XCTAssertFalse(sheet.contains("report.replaceNotice"), "消した置き換わりの注記が残っている")
    }

    /// 発・着: 乗車券選びに区間の欄・見本にその場で出る・「…」に区間の字を伏せる・通報は書かれた字ぜんぶ
    func testTicketLabelsWiring() throws {
        let pick = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardPickView.swift")
        for part in ["routeSection", "PassTicket.previewOrigin(originChoice", "PassTicket.previewDestination(custom: destinationCustom",
                     "settings.setOrigin(originChoice, text: originText)", "PassExchange.labelProblem("] {
            XCTAssertTrue(pick.contains(part), part)
        }
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardMenu.swift")
        XCTAssertTrue(menu.contains("区間を隠す"))
        XCTAssertTrue(menu.contains("区間を表示"))
        XCTAssertTrue(menu.contains("書かれた言葉を通報する"))
        for path in ["Features/Pass/PassViewerView.swift", "Features/Pass/PassBookView.swift"] {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            XCTAssertTrue(text.contains("passNote: target.card.writtenText"), "\(path): 通報に発・着の字が入らない")
            XCTAssertTrue(text.contains("pass.setLabelsHidden("), "\(path): 区間の字を伏せられない")
        }
        let radio = try AppSources.code("Sources/JourneyPhoto/Services/PassRadio.swift")
        XCTAssertTrue(radio.contains("legacy: PassExchange.encodeV1(payload)"), "前のアプリ向けの版 1 を出していない")
    }

    /// 回す: メダルと同じ決め方（`SpinMotion`）を両方が使う・減らす設定では回さない・読み上げの操作は残す
    func testSpinWiring() throws {
        let medal = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MedalViewerView.swift")
        XCTAssertTrue(medal.contains("SpinMotion.yawDelta("), "メダルが同じ決め方を使っていない（写しになる）")
        XCTAssertTrue(medal.contains("SpinMotion.flipTarget(from:"))
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassViewerView.swift")
        for part in ["PassSpinTicket(yaw: yaw", "spin.liveYaw(", "PassSpinGesture.classify(",
                     "SpinMotion.snapTarget(",
                     "accessibilityAction(named: L(\"次の乗車券\"", "accessibilityAction(named: L(\"写真を全面で見る\""] {
            XCTAssertTrue(viewer.contains(part), part)
        }
        // 回す描き方・手つきは共有の部品（自分のカードの見本も使う・`PassOwnCardSpinTests`）
        let spin = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassSpinCard.swift")
        for part in ["PassSpinGesture.liveYaw(", ".rotation3DEffect(.radians(reduceMotion ? 0 : yaw)",
                     "let shine: Double? = reduceMotion ? nil : SpinMotion.shine(yaw)"] {
            XCTAssertTrue(spin.contains(part), part)
        }
    }

    /// ありがとうが届かなかった戻しは、押した人の控えにだけ書く
    func testThanksFailureStaysWithThePersonWhoPressed() throws {
        XCTAssertTrue(PassViewerView.keepsThanks(owner: "a", viewer: "a"))
        XCTAssertFalse(PassViewerView.keepsThanks(owner: "a", viewer: "b"),
                       "次の人のいいねを、前の人の失敗で消した")
        XCTAssertFalse(PassViewerView.keepsThanks(owner: nil, viewer: nil))
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassViewerView.swift")
        XCTAssertTrue(viewer.contains("favorites.set(content.photo.id, favorite: false, for: owner)"))
        XCTAssertEqual(viewer.components(separatedBy: "Self.keepsThanks(owner: owner, viewer: favorites.owner)").count - 1, 1)
    }

    /// 退会・期限切れのログアウトでも電波を止める
    func testRadioStopsOnAccountRemovalAndExpiry() throws {
        // 型の名前を分けて書く（`check-swift-refs.js` が文字列の中の呼び出しを、テストからの呼び出しと読む）
        let store = "Pass" + "Store"
        let local = try AppSources.code("Sources/JourneyPhoto/Core/Storage/AccountLocalData.swift")
        let stop = try XCTUnwrap(local.range(of: store + ".shared.use(userId: nil)"), "退会で電波を止めない")
        let remove = try XCTUnwrap(local.range(of: store + ".removeData(for: userId"))
        XCTAssertLessThan(stop.lowerBound, remove.lowerBound, "帳を消す前に止めていない")
        let app = try AppSources.code("Sources/JourneyPhoto/App/JourneyPhotoApp.swift")
        let task = try XCTUnwrap(app.range(of: store + ".shared.use(userId: auth.userId)"))
        let head = app[app.startIndex..<task.lowerBound]
        let block = try XCTUnwrap(head.range(of: ".task(id: auth.state)", options: .backwards))
        XCTAssertFalse(app[block.upperBound..<task.lowerBound].contains("signedOutByExpiry { return }"),
                       "期限切れのログアウトで電波を止めない")
    }

    /// 写真の上の真鍮の枠には内側に黒の縁・打っている途中で字数で切らない
    func testPickFrameHasInnerBlackEdge() throws {
        let pick = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardPickView.swift")
        XCTAssertTrue(pick.contains("Rectangle().strokeBorder(Color.black, lineWidth: JPStroke.hairline)"))
        XCTAssertFalse(pick.contains("String(value.prefix(PassExchange.noteLimit))"), "変換中に字数で切っている")
    }

    /// 呼び名は「わたしの乗車券」（2026-10-17 判断: owner が「名刺の一枚」から替えた）。
    /// 画面に出る字（Sources の文字列リテラル＝`L("…", "…")` の中・InfoPlist.strings）に「名刺」を残さない。
    /// 注記（`//`）の「旧: 名刺の一枚」は数えない。識別子・保存のキーは変えていない
    func testNoOldCardNameOnScreen() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/JourneyPhoto")
        let literal = try NSRegularExpression(pattern: #""(?:[^"\\\n]|\\.)*""#)
        var checked = 0
        var found: [String] = []
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? []
        for url in files where url.pathExtension == "swift" || url.pathExtension == "strings" {
            let text = try String(contentsOf: url, encoding: .utf8)
            checked += 1
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                let range = NSRange(line.startIndex..., in: line)
                for match in literal.matches(in: line, range: range) {
                    guard let r = Range(match.range, in: line), line[r].contains("名刺") else { continue }
                    found.append("\(url.lastPathComponent):\(index + 1) \(line[r])")
                }
            }
        }
        XCTAssertGreaterThan(checked, 100, "Sources を読めていない")
        XCTAssertTrue(found.isEmpty, "画面の字に「名刺」が残っている（「乗車券」に）: \(found)")
        let pick = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassCardPickView.swift")
        XCTAssertTrue(pick.contains(#".navigationTitle(L("わたしの乗車券", "My ticket"))"#), "選ぶ画面の題が「わたしの乗車券」でない")
        let settings = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassSettingsView.swift")
        XCTAssertTrue(settings.contains(#"Text(L("わたしの乗車券", "My ticket"))"#), "設定の行が「わたしの乗車券」でない")
    }

    /// 設定に「夕方にまとめて受け取る」がある（既定はオフ＝すぐ）。札のつなぎで「すぐ」に届いたカードが出る
    /// （2026-11-10 owner「すれちがったら即時交換されて欲しい」）
    func testEveningOptionAndInstantArrivalWiring() throws {
        let settings = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassSettingsView.swift")
        XCTAssertTrue(settings.contains("deliverySection"), "届き方の節を画面に置いていない")
        XCTAssertTrue(settings.contains(#"L("夕方にまとめて受け取る", "Get tickets together in the evening")"#))
        XCTAssertTrue(settings.contains("pass.update { $0.delivery = on ? .evening : .instant }"), "入切が届き方に繋がっていない")
        XCTAssertTrue(settings.contains(#".accessibilityIdentifier("pass.settings.evening")"#))
        // 前面で綴じたカードは `arrivals` で「いま」を入れ直して札へ出す（ホームの側は今のつなぎのまま）
        let gallery = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        XCTAssertTrue(gallery.contains(".onChange(of: pass.arrivals) { _, _ in passNow = Date() }"),
                      "届いた合図でホームの「いま」を入れ直さない")
        let store = try AppSources.code("Sources/JourneyPhoto/Core/Storage/PassStore.swift")
        XCTAssertTrue(store.contains("arrivals += 1\n            announceInstant(now: date)"), "すぐ届いた時にホームへ合図していない")
    }

    /// 🔴 **画面・知らせ・読み上げに「綴」を出さない**（2026-11-10 owner「すれちがい帳の表現が好きではない。
    /// 『綴じる』は使わない。『受け取ったカード』などに」）。アプリの文字列（`"…"` の中）と、配る資料（json）を見る。
    /// 注記（`//`）・識別子は数えない
    func testNoBindingWordOnScreen() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/JourneyPhoto")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { ["swift", "json", "strings"].contains($0.pathExtension) } ?? []
        XCTAssertGreaterThan(files.count, 100, "ソースを読めていない")
        var found: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (index, raw) in text.components(separatedBy: "\n").enumerated() {
                var line = raw
                if file.pathExtension == "swift" {
                    if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                    // 行の後ろの注記を落とす（文字列の中の `//` は URL くらいで、「綴」とは並ばない）
                    if let comment = line.range(of: " // ") { line = String(line[..<comment.lowerBound]) }
                    // 文字列の中だけを見る
                    let parts = line.components(separatedBy: "\"")
                    guard parts.count > 2 else { continue }
                    let literals = parts.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
                    guard literals.contains(where: { $0.contains("綴") }) else { continue }
                } else if !line.contains("綴") {
                    continue
                }
                found.append("\(file.lastPathComponent):\(index + 1): \(raw.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertTrue(found.isEmpty, "画面に「綴」が出る:\n" + found.joined(separator: "\n"))
        // 言い替えた先（板の題「すれちがい帳」はそのまま）
        XCTAssertEqual(PassBook.Order.bound.label, L("受け取った順", "Received"))
        XCTAssertEqual(PassTicket.validityJa, "ずっと\n（帳に残る）")
    }

    /// 帳の上の数は `PassBook.statItems` で出す（分からない都道府県は「—」・読み上げは「まだ分かりません」）。
    /// カードが 0 枚のときは数を出さず空の案内だけ（2026-11-10）
    func testBookStatsUseUnknownDash() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassBookView.swift")
        XCTAssertTrue(view.contains("PassBook.statItems(stats)"), "帳の数が statItems を通っていない")
        XCTAssertTrue(view.contains(".accessibilityLabel(item.spoken)"), "読み上げが「まだ分かりません」にならない")
        XCTAssertFalse(view.contains("String(stats.prefectures)"), "都道府県の数をそのまま出している（0 が出る）")
        let empty = try XCTUnwrap(view.range(of: "if contents.isEmpty {"))
        let stats = try XCTUnwrap(view.range(of: "statsRow(PassBook.stats("))
        // 空の案内（`EmptyState`）の枝の後ろの else にだけ数がある
        let emptyState = try XCTUnwrap(view.range(of: "EmptyState(", range: empty.upperBound..<view.endIndex))
        let branch = try XCTUnwrap(view.range(of: "} else {", range: emptyState.upperBound..<view.endIndex))
        XCTAssertLessThan(empty.lowerBound, emptyState.lowerBound)
        XCTAssertLessThan(branch.lowerBound, stats.lowerBound, "カードが 0 枚でも数を出している")
    }
    /// 見本の帳を消すのは、帳を人に合わせる（`use`）より前。後だと読み込んだ見本の帳で一度画面を作る（2026-11-13）
    func testAppDiscardsPreviewSeedBeforeUsingPerson() throws {
        let app = try AppSources.code("Sources/JourneyPhoto/App/JourneyPhotoApp.swift")
        let discard = try XCTUnwrap(app.range(of: "PassStore.shared.discardPreviewSeed(seeding: PreviewSession.passSample)"),
                                    "起動で前の見本の帳を消していない")
        let use = try XCTUnwrap(app.range(of: "PassStore.shared.use(userId: auth.userId)"))
        XCTAssertLessThan(discard.lowerBound, use.lowerBound)
    }
}
