import XCTest
import SwiftUI
@testable import JourneyPhoto

/// 札 #1055「まず出す14行」の行5、6、8、12（2026-12-23）。画面に並んだ位置は UI テスト
/// （`testCapturesTripShare`、`testCapturesTripPlansOffline`、`testCapturesPassPhotoGone`、`testCapturesMiniPlayerSeeThrough`）が見る
@MainActor
final class DesignFirst14CTests: XCTestCase {

    /// お金のメモ: 1人あたりと精算が、使ったお金の一覧より上。1件も無ければ案内だけ
    func testMoneyAnswerComesFirst() async {
        let item = TripMoney.Expense(id: "e", title: "宿", amount: 3_000, paidBy: "a", createdBy: nil, createdAt: nil)
        let members = ["a", "b"].map { TripMoney.Member(userId: $0, name: $0) }
        XCTAssertEqual(TripMoneyPane.parts(.init(items: [item], members: members)), [.summary(perPerson: 1_500), .items])
        XCTAssertEqual(TripMoneyPane.parts(.init(items: [], members: members)), [.empty])
    }

    /// 旅行プランの一覧: 読めないときは、保存した旅を AI で作る所より上に
    func testSavedTripsComeFirstWhenListCannotBeRead() async {
        func first(_ s: TripPlansModel.Status, _ offline: Bool, _ saved: Bool) -> Bool {
            TripPlansView.showsSavedFirst(status: s, isOffline: offline, hasSaved: saved)
        }
        XCTAssertTrue(first(.failed, true, true))
        XCTAssertTrue(first(.failed, false, true), "圏外と分からない失敗でも、保存した旅は上")
        XCTAssertTrue(first(.loading, true, true), "圏外の読み込み中に骨組みを出してから並びが変わる")
        XCTAssertFalse(first(.loading, false, true))
        XCTAssertFalse(first(.loaded, true, true), "一覧と同じ旅が2度並ぶ")
        XCTAssertFalse(first(.failed, true, false), "保存した旅が無いのに、見出しだけ出る")
        XCTAssertEqual(TripPlansView.parts(savedFirst: true), [.saved, .ai, .list])
        XCTAssertEqual(TripPlansView.parts(savedFirst: false), [.ai, .list])
    }

    /// 写真が見られなくなった券: 券面に写真を渡さず、案内も「写真を押すと全面」と言わない
    func testGonePhoto() async throws {
        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"p1","src":"/uploads/p1.jpg","userId":"u1"}"#.utf8))
        let card = PassEncounter(id: "c", photoId: "p1", note: "", showsFrom: true, metHour: Date(), deliverAt: Date(),
                                 placeName: nil, placeLat: nil, placeLng: nil, number: 87, opened: false, ownerId: "u1")
        let content = PassCardContent(card: card, photo: photo, owner: nil, fromPrefecture: nil, meetingCount: 1)
        XCTAssertNotNil(content.face().photo)
        XCTAssertFalse(content.face().photoGone)
        XCTAssertNil(content.face(photoGone: true).photo, "見られなくなった写真を券面に渡している")
        XCTAssertTrue(content.face(photoGone: true).photoGone)
        for reduce in [true, false] {
            XCTAssertFalse(PassViewerView.hintText(photoGone: true, reduceMotion: reduce).contains("写真"))
            XCTAssertTrue(PassViewerView.hintText(photoGone: false, reduceMotion: reduce).contains("写真を押すと全面"))
        }
    }

    /// 小さい再生の帯: リンクは歌手名の右。大きな文字だけ、その下に積む。当たりの高さ 44 は変えず、上へずらす
    func testMiniPlayerLink() async {
        XCTAssertFalse(MiniPlayerBar.stacksLink(.large))
        XCTAssertFalse(MiniPlayerBar.stacksLink(.xLarge))
        XCTAssertTrue(MiniPlayerBar.stacksLink(.xxLarge))
        XCTAssertTrue(MiniPlayerBar.stacksLink(.accessibility1))
        let text = CGRect(x: 0, y: 100, width: 90, height: 16)
        let hit = VerticalSlackShape.hitRect(text, slack: AppleMusicLink.verticalSlack, lift: MiniPlayerBar.linkHitLift)
        XCTAssertGreaterThanOrEqual(hit.height, WebTheme.minTapTarget)
        XCTAssertEqual(hit.maxY, text.maxY + AppleMusicLink.verticalSlack - MiniPlayerBar.linkHitLift, accuracy: 0.001)
    }
}
