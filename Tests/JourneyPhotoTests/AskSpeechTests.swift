import XCTest
@testable import JourneyPhoto

/// 「AI に頼む」の答えを普通の文にそろえる（2026-12-17 判断・owner「書式的なのがきらい」・`AskSpeech`）
final class AskSpeechTests: XCTestCase {

    /// 見出し、太字、罫線、引用の印を外す。句点の無い短い見出しの行は消す
    func testDropsHeadingsAndMarkup() {
        let text = """
        ## 雪の兼六園
        **ポイント**
        いちばんは1月の終わりから2月の初めです。
        ---
        > 雪の降った翌朝は、**雪吊り**に光が当たってきれいです。
        """
        XCTAssertEqual(AskSpeech.plain(text), "いちばんは1月の終わりから2月の初めです。\n雪の降った翌朝は、雪吊りに光が当たってきれいです。")
    }

    /// 決まり文句の前置きと締めは外す。中身の文が1つしか無いときは外さない
    func testDropsStockOpenersAndClosers() {
        let text = "いい質問ですね！\n夕日は日の入りの20分前から撮り始めると、色の変わり方を全部残せます。\n参考になれば幸いです。"
        XCTAssertEqual(AskSpeech.plain(text), "夕日は日の入りの20分前から撮り始めると、色の変わり方を全部残せます。")
        XCTAssertEqual(AskSpeech.plain("以下にまとめます:\n- 三脚を持っていく\n楽しい旅を！"), "三脚を持っていく。")
        XCTAssertEqual(AskSpeech.plain("いかがでしょうか。"), "いかがでしょうか。", "ほかに文が無ければ残す")
        // 中の文の「何かあれば」は外さない（終わりの文だけ）
        let middle = "何かあれば駅の案内所で聞けます。バスは30分ごとに出ています。"
        XCTAssertEqual(AskSpeech.plain(middle), middle)
    }

    /// 手順に見えて手順でない数（「1、2月」「1.5km」）と、印に見えて印でない字（「-5度」「**」）はそのまま
    func testNumbersThatAreNotSteps() {
        XCTAssertEqual(AskSpeech.plain("1、2月がいちばん空いています。"), "1、2月がいちばん空いています。")
        XCTAssertEqual(AskSpeech.plain("1.5km ほど歩きます。"), "1.5km ほど歩きます。")
        XCTAssertEqual(AskSpeech.plain("-5度になる朝もあります。"), "-5度になる朝もあります。")
        XCTAssertEqual(AskSpeech.plain("2つ選びました。"), "2つ選びました。")
    }

    /// 丸の数字の手順も文にする。もう「まず」「次に」が付いていれば足さない
    func testCircledStepsAndExistingConnectors() {
        XCTAssertEqual(AskSpeech.plain("①アプリを開きます\n②右上の印を押します"),
                       "まず、アプリを開きます。\n最後に、右上の印を押します。")
        XCTAssertEqual(AskSpeech.plain("1. まずアプリを開きます。\n2. 次に右上の印を押します。\n3. 保存します。"),
                       "まずアプリを開きます。\n次に右上の印を押します。\n最後に、保存します。")
        XCTAssertEqual(AskSpeech.plain("1. アプリを開きます。"), "アプリを開きます。", "1つだけの手順につなぎの言葉は要らない")
    }

    /// 英語で聞かれた答えは、英語の句点と空白でつなぐ
    func testEnglishAnswers() {
        XCTAssertEqual(AskSpeech.plain("Sunsets look best here:\n- Arrive early\n- Bring a tripod"),
                       "Sunsets look best here. Arrive early. Bring a tripod.")
        XCTAssertEqual(AskSpeech.plain("1. Open the app\n2. Tap Post\n3. Pick a photo"),
                       "First, open the app.\nNext, tap Post.\nFinally, pick a photo.")
        XCTAssertEqual(AskAnswerShape.lead("Two quiet spots:\n1. Open the map\n2. Tap a pin"),
                       "Two quiet spots. First, open the map. Finally, tap a pin.")
    }

    /// 何度かけても同じ（控えから戻した答えに、出す前にもう一度かける）
    func testIsIdempotent() {
        let samples = [
            "ストーリーの付け方です:\n1. 投稿を押す\n2. 写真を選ぶ\n- 曲も付けられる\nお気軽にどうぞ。",
            "いい質問ですね。\n## 見頃\n例年は11月下旬です。\n- 朝が空いています",
            "夕方がおすすめです。",
        ]
        for text in samples {
            let once = AskSpeech.plain(text)
            XCTAssertEqual(AskSpeech.plain(once), once, text)
            XCTAssertFalse(once.contains("- "), once)
            XCTAssertFalse(once.contains("#"), once)
            XCTAssertFalse(once.contains("**"), once)
        }
    }

    /// 札のある答えの頭の文も1つの段落の文にする
    func testCardLeadIsOneParagraph() {
        XCTAssertEqual(AskAnswerShape.lead("**おすすめ**\n香川で夕日がきれいな所を2つ選びました。"), "香川で夕日がきれいな所を2つ選びました。")
    }

    /// 端末の AI への指示: 書式を使わず普通の文で書くよう頼み、箇条書きを許す言い方は残さない
    func testDeviceInstructionsAskForPlainSpeech() {
        let text = AskDevice.instructions(today: "2026年12月17日")
        XCTAssertTrue(text.contains("普通の日本語の文で書きます"))
        XCTAssertTrue(text.contains("箇条書き、番号、太字"))
        XCTAssertFalse(text.contains("「- 」で始める"))
    }
}
