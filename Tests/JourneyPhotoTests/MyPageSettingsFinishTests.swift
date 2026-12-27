import XCTest
@testable import JourneyPhoto

/// マイページと設定の仕上げ（2026-12-27）。画面の部品ではなく、出し分けの答えを確かめる
final class MyPageSettingsFinishTests: XCTestCase {

    // MARK: - パスワードの決まり（新規登録、再設定、パスワードを変える画面で同じ）

    /// 新規登録は決まりを全部満たすまで押せない。ログインは決まりを見ない（前のパスワードで入れなくしない）
    @MainActor
    func testSignUpWaitsForEveryRule() {
        XCTAssertFalse(SignInLayout.isReady(mode: .signUp, email: "a@example.com", password: "abcdefgh"),
                       "決まりを満たさないまま登録を送れる")
        XCTAssertTrue(SignInLayout.isReady(mode: .signUp, email: "a@example.com", password: "Abcdef1!"))
        XCTAssertFalse(SignInLayout.isReady(mode: .signUp, email: "", password: "Abcdef1!"))
        XCTAssertTrue(SignInLayout.isReady(mode: .signIn, email: "a@example.com", password: "abcdefgh"),
                      "ログインで新しい決まりを求めている")
        XCTAssertFalse(SignInLayout.isReady(mode: .signIn, email: "a@example.com", password: ""))
    }

    /// サーバー（Cognito）が記号と数える字を、端末でも全部記号と数える。1つでも漏れると、
    /// 通るはずのパスワードで登録の「登録する」が押せなくなる
    func testEveryServerSymbolCounts() {
        let symbols = "^$*.[]{}()?\"!@#%&/\\,><':;|_~`=+-"
        XCTAssertEqual(symbols.filter { !PasswordRule.allMet("Abcdef1\($0)") }, "")
        // iPhone が作る強いパスワードの形
        XCTAssertTrue(PasswordRule.allMet("rywhiX-6zybfe-xarmox"))
    }

    /// サーバーは途中の空白も記号と数える。先頭と末尾の空白、全角の空白、タブは数えない
    func testInnerSpaceCountsAsSymbol() {
        XCTAssertTrue(PasswordRule.allMet("Abcd efg1"), "サーバーで通る、途中に空白のあるパスワードを断った")
        for password in [" Abcdefg1", "Abcdefg1 ", "  Abcdefg1  ", "Abcd\u{3000}efg1", "Abcd\tefg1", "   "] {
            XCTAssertFalse(PasswordRule.symbol.isMet(by: password), "記号と数えた: [\(password)]")
        }
    }

    // MARK: - 送っている間のボタン

    func testBusyButtonSaysSending() {
        XCTAssertEqual(JPBusyLabel.spokenValue(isBusy: true), L("送信中", "Sending"))
        XCTAssertEqual(JPBusyLabel.spokenValue(isBusy: false), "")
    }

    // MARK: - プロフィールの編集

    /// 骨組みは、読んでいて手元に前の中身も無い間だけ。読み終えたら（失敗でも）残さない
    func testProfileEditBonesOnlyWhileNothingToShow() {
        XCTAssertTrue(ProfileEditView.showsBones(isLoading: true, hasContent: false))
        XCTAssertFalse(ProfileEditView.showsBones(isLoading: true, hasContent: true), "前の中身があるのに骨組みで隠した")
        XCTAssertFalse(ProfileEditView.showsBones(isLoading: false, hasContent: false), "読めなかったのに骨組みのまま")
    }

    /// 前の中身を出して読み直している間だけ、右上に輪を出す。骨組みや「もう一度」の輪と重ねない
    func testProfileEditSaysItIsRereading() {
        func ring(_ isLoading: Bool, _ hasContent: Bool, _ loadFailed: Bool) -> Bool {
            ProfileEditView.showsRereading(isLoading: isLoading, hasContent: hasContent, loadFailed: loadFailed)
        }
        XCTAssertTrue(ring(true, true, false), "中身が見えているのに押せない間、待っている印が無い")
        XCTAssertFalse(ring(true, false, false), "骨組みと輪を2つ出した")
        XCTAssertFalse(ring(true, true, true), "「もう一度」の輪と2つ出した")
        XCTAssertFalse(ring(false, true, false), "読み終えたのに輪が残った")
    }

    // MARK: - Pro の頁

    private func subscription(_ payment: ProSubscriptionState.Payment) -> ProSubscriptionState {
        ProSubscriptionState(plan: .monthly, renewalDate: Date(timeIntervalSince1970: 1_800_000_000), willAutoRenew: true,
                             displayPrice: nil, payment: payment)
    }

    /// Pro と確かめられるまで、会員の中身（「App Store で管理」）を出さない
    func testProPageWaitsUntilProIsKnown() {
        XCTAssertEqual(ProPagePhase.of(isPro: nil, isReading: true, state: nil), .loading)
        XCTAssertEqual(ProPagePhase.of(isPro: nil, isReading: false, state: nil), .failed)
        XCTAssertEqual(ProPagePhase.of(isPro: false, isReading: true, state: nil), .paywall)
        XCTAssertEqual(ProPagePhase.of(isPro: false, isReading: false, state: nil), .paywall)
    }

    /// 払っている人は、読み直しの間も圏外でも会員の中身のまま。支払いができていない人は案内ではなく管理へ
    func testProPageKeepsPayingMembers() {
        XCTAssertEqual(ProPagePhase.of(isPro: true, isReading: true, state: nil), .member)
        XCTAssertEqual(ProPagePhase.of(isPro: true, isReading: false, state: nil), .member)
        XCTAssertEqual(ProPagePhase.of(isPro: nil, isReading: false, state: subscription(.fine)), .member)
        XCTAssertEqual(ProPagePhase.of(isPro: false, isReading: false, state: subscription(.retrying)), .member)
    }

    // MARK: - マイページの失敗

    /// 下に「もう一度」のある札が出ているタブだけ、上の知らせを重ねない。写真や場所が並んでいる間は上の知らせを残す
    func testFailureIsSaidOnce() {
        func shown(_ tab: ProfileTab, _ saved: LikedPhotos.EmptyState?, _ wishlist: ProfileSections.WishlistState) -> Bool {
            ProfileSections.failureCardShown(tab: tab, saved: saved, wishlist: wishlist)
        }
        XCTAssertTrue(shown(.favorites, .unresolved, .list), "保存のタブで同じ失敗を2か所に出す")
        XCTAssertTrue(shown(.wishlist, nil, .couldNotLoad), "行きたい場所のタブで同じ失敗を2か所に出す")
        XCTAssertFalse(shown(.favorites, nil, .couldNotLoad), "写真が並んでいるのに失敗を黙った")
        XCTAssertFalse(shown(.wishlist, .unresolved, .list), "場所が並んでいるのに失敗を黙った")
        XCTAssertFalse(shown(.favorites, LikedPhotos.EmptyState.none, .couldNotLoad))
        XCTAssertFalse(shown(.trips, .unresolved, .couldNotLoad), "ほかのタブの失敗まで黙った")
    }
}
