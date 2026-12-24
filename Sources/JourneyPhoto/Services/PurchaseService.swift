import Foundation

/// Pro の購入をサーバーへ渡す口（`POST /user/purchases`・第2段階）。
///
/// StoreKit が署名した取引（JWS）をそのまま送る。サーバーは Apple の署名を確かめ、
/// `appAccountToken` が本人の印（`AppAccountToken`）と合うかを見てから、Pro・サポーターの番号・
/// メダルを付ける。**権利を決めるのはサーバー**——アプリは送るだけで、Pro の印は
/// プロフィールの `pro` を読み直して出す。
struct PurchaseService {
    let api: APIClient

    /// 送る形（サーバーと同じ名前）
    struct Body: Encodable, Equatable {
        let signedTransaction: String
    }

    /// 取引を1件送る。結果は「終えてよいか」の判断に使う（`PurchaseDelivery`）。
    ///
    /// 200 の本文は本人のプロフィール（`pro`・`supporter`・`badges`）。**Pro かどうかは読まない**——
    /// 画面は自分のプロフィールを読み直して出す（`AuthStore.noteProfileChanged`）。読むのは `badges` だけ
    /// （買った直後に、手に入れた Pro のメダルを見せるため・2026-12-23 判断）。**読めなくても購入は成功のまま**
    /// （メダルを見せないだけ）
    func submit(signedTransaction jws: String) async -> PurchaseDelivery.Result {
        let errorBody = APIErrorBody()
        do {
            // 失敗の本文（`{ error, code }`）を受け取る（`APIClient.errorBodySink`）
            let data = try await APIClient.$errorBodySink.withValue(errorBody) {
                try await api.authorizedVoid(.post, "/user/purchases", body: Body(signedTransaction: jws))
            }
            let badges = (try? JSONDecoder.api.decode(UserProfile.self, from: data))?.earnedBadges
            return PurchaseDelivery.Result(.accepted, badges: badges)
        } catch let error as APIError {
            if case .server(let status, let message) = error {
                // 理由も終えるかもサーバーの `code` で見る（403 別のアカウント・ファミリー共有／
                // 409 ほかのアカウント）。同じ `code` を両方に渡す
                let code = APIClient.errorCode(from: errorBody.data)
                // 英語の画面では日本語の本文を出さない（nil なら画面が自分の文を出す・2026-10-21 判断）
                return PurchaseDelivery.Result(PurchaseDelivery.outcome(statusCode: status, code: code),
                                               message: APIError.displayableServerText(message),
                                               refusal: PurchaseDelivery.refusal(statusCode: status, code: code))
            }
            // 圏外・ログインしていない・応答が読めない → あとでやり直す
            return PurchaseDelivery.Result(.retryLater)
        } catch {
            return PurchaseDelivery.Result(.retryLater)
        }
    }
}
