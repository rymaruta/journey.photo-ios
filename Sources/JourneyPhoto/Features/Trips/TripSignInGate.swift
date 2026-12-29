import SwiftUI

/// 旅行プランを作る前のログイン（見えない部品。旅行プランを作るボタンのある画面の裏に置く）。
///
/// 旅行プランは本人の物なので、ログインしていないと保存できない。作る画面はログインを見ないので、先に聞かないと、
/// 場所と日付を選び終えて「保存」を押したときに断られ、選んだ物が消える。ログインできたら、押し直させずに続きを開く
struct TripSignInGate: View {

    /// 作るボタンを押した（受け取ったら下ろす）
    @Binding var isRequested: Bool
    /// 作る画面を開く
    let proceed: () -> Void

    @EnvironmentObject private var auth: AuthStore
    @State private var signIn: SignInRequest?

    /// 先に出すログインの画面（登録の側）。ログイン中と、起動直後の確かめの間は nil＝そのまま作る画面へ
    nonisolated static func request(userId: String?, isResolving: Bool) -> SignInRequest? {
        SignInPrompt.request(SignUpBenefit.tripPlan.signInReason, signUpReason: SignUpBenefit.tripPlan.signUpReason,
                             userId: userId, isResolving: isResolving)
            .map(SignInPrompt.signUpRequest(from:))
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: isRequested) { _, requested in
                guard requested else { return }
                isRequested = false
                signIn = Self.request(userId: auth.userId, isResolving: auth.isResolving)
                if signIn == nil { proceed() }
            }
            .sheet(item: $signIn, onDismiss: {
                if auth.userId != nil { proceed() }
            }) { request in
                SignInSheet(reason: request.reason, entry: request.entry)
            }
    }
}
