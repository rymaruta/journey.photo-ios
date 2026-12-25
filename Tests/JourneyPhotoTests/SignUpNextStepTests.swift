import XCTest
@testable import JourneyPhoto

/// ホームの「登録するとできること」の札から登録した人を、押した札の画面へ運ぶ（`SignUpNextStep`・2026-12-25）。
/// 画面の配線は、同じファイルを読む `SignUpBenefitsTests`、`UXDeadEndsTests`、`SignInPromptAndCommentActionsTests` で見る
@MainActor
final class SignUpNextStepTests: XCTestCase {

    private let next = SignUpNextStep()
    private var me: String?
    private var opened: [SignUpBenefit] = []

    /// 人が替わったところから、続きを開き終えるまで
    private func change(from previous: String?, to userId: String?, isFree: @escaping @MainActor () -> Bool = { true },
                        sleep: @escaping @MainActor () async -> Void = {}) async {
        me = userId
        await next.userChanged(from: previous, to: userId, current: { self.me }, isFree: isFree,
                               open: { self.opened.append($0) }, sleep: sleep)?.value
    }

    /// 入った1回だけ開く。ログアウトして入り直しても、もう開かない
    func testOpensOnceAfterSignIn() async {
        next.remember(.post)
        await change(from: nil, to: "me")
        XCTAssertEqual(opened, [.post])
        await change(from: "me", to: nil)
        await change(from: nil, to: "me")
        XCTAssertEqual(opened, [.post], "同じ続きを2回開いた")
    }

    /// 最後に押した札が勝つ（二重に押しても1つ）
    func testLastCardWins() async {
        next.remember(.post)
        next.remember(.message)
        next.remember(.message)
        await change(from: nil, to: "me")
        XCTAssertEqual(opened, [.message])
    }

    /// 札を押さずに入った人、下の「新規登録」「ログイン」から入った人は、ホームに残る
    func testNothingOpensWithoutACard() async {
        await change(from: nil, to: "me")
        next.remember(.post)
        next.forget()
        await change(from: nil, to: "me")
        XCTAssertEqual(opened, [])
    }

    /// ログインせずに閉じたら（確認コードの途中も）忘れる。閉じる動きの間に次の札を押した回と、入れた回は消さない
    func testClosingWithoutSignInForgets() async {
        next.remember(.post)
        next.sheetClosed(userId: nil, reopened: true)
        XCTAssertEqual(next.waiting, .post, "押し直した札まで忘れた")
        next.sheetClosed(userId: "me", reopened: false)
        XCTAssertEqual(next.waiting, .post, "ログインできたのに忘れた")
        next.sheetClosed(userId: nil, reopened: false)
        await change(from: nil, to: "me")
        XCTAssertEqual(opened, [], "閉じたあとで別の所から入った人に開いた")
    }

    /// ログアウトの向きと、別の人への切り替えでは開かず、次の人にも渡さない
    func testOnlySignedOutToSignedInOpens() async {
        for (previous, userId) in [("a", nil), ("a", "b")] as [(String?, String?)] {
            next.remember(.post)
            await change(from: previous, to: userId)
            XCTAssertNil(next.waiting)
        }
        await change(from: nil, to: "c")
        XCTAssertEqual(opened, [])
    }

    /// ログインの画面が閉じ切ってから開く。閉じないまま（通知から別の画面が開いた、など）なら開かない
    func testWaitsUntilTheSheetIsGone() async {
        next.remember(.post)
        var slept = 0
        await change(from: nil, to: "me", isFree: {
            if slept < 3 { XCTAssertEqual(self.opened, [], "閉じ切る前に開いた") }
            return slept >= 3
        }, sleep: { slept += 1 })
        XCTAssertEqual(slept, 3)
        XCTAssertEqual(opened, [.post])

        next.remember(.message)
        slept = 0
        await change(from: nil, to: "me", isFree: { false }, sleep: { slept += 1 })
        XCTAssertEqual(slept, SignUpNextStep.closeTries)
        XCTAssertEqual(opened, [.post], "ほかの画面の上に開いた")
    }

    /// 待つ間にログアウトしたら開かない。止まった続きが、次に入った人に開くこともない
    func testPersonChangedWhileWaiting() async {
        next.remember(.post)
        var free = false
        me = "a"
        let waiting = next.userChanged(from: nil, to: "a", current: { self.me }, isFree: { free },
                                       open: { self.opened.append($0) }, sleep: { await Task.yield() })
        await Task.yield()
        await change(from: "a", to: nil)
        // 同じ人がマイページから入り直した回も、止まった続きは開かない
        await change(from: nil, to: "a")
        free = true
        await waiting?.value
        XCTAssertEqual(opened, [])

        // 人が替わった知らせより先に待ちが明けた回も、いまの人を見て開かない
        next.remember(.post)
        me = "b"
        await next.userChanged(from: nil, to: "a", current: { self.me }, isFree: { true },
                               open: { self.opened.append($0) })?.value
        XCTAssertEqual(opened, [])
    }

    /// 4枚の行き先（今ある入口）。「探す」だけ、次に何をすればよいかを1回知らせる
    func testEachCardOpensItsOwnScreen() async {
        func open(_ benefit: SignUpBenefit) -> (TabRouter, ToastCenter) {
            let pair = (TabRouter(), ToastCenter())
            SignUpNextStep.open(benefit, router: pair.0, toasts: pair.1)
            return pair
        }
        func requests(_ router: TabRouter) -> [Int] {
            [router.postRequests, router.searchRequests, router.homeScreenRequests, router.messagesRequests]
        }
        let post = open(.post)
        XCTAssertEqual(requests(post.0), [1, 0, 0, 0])
        XCTAssertEqual(post.0.takePendingPost(), .photo)
        let wantToGo = open(.wantToGo)
        XCTAssertEqual(requests(wantToGo.0), [0, 1, 0, 0])
        XCTAssertEqual(wantToGo.1.current?.text, "観光スポットを開くと、行きたい場所に入れられます")
        XCTAssertEqual(wantToGo.1.current?.kind, .info)
        let plan = open(.tripPlan)
        XCTAssertEqual(requests(plan.0), [0, 0, 1, 0])
        XCTAssertEqual(plan.0.takePendingHomeScreen(), .tripPlans)
        let message = open(.message)
        XCTAssertEqual(requests(message.0), [0, 0, 0, 1])
        for (_, toasts) in [post, plan, message] { XCTAssertNil(toasts.current, "要らない知らせを出した") }
    }
}
