import Foundation

/// 写真を見た人の数（2027-01-01 owner 承認）。**見えるのは写真の持ち主だけ**。だれが見たかは、持ち主にも出さない
///
/// - 詳細か大きく見る画面で `watchSeconds` 以上見たら、`POST /user/photos/{id}/view` を1回送る（`PhotoViewRecorder`）
/// - アプリと Web で見た人を、ログインしているかに関係なく足した1つの数（2027-01-02 owner）。同じ人は何回見ても1人。持ち主は数えない
/// - ログインしていない人は `POST /photos/{id}/view`。だれかを示す物は送らず、2回目を送らないのは端末の控え（`SentPhotoViews.guest`）だけ
/// - 持ち主は `GET /user/photos/{id}/views` の数を、写真の下に目の印と「128人が閲覧」で見る（`PhotoViewCountLine`）
enum PhotoViews {

    /// 見たと数えるまでの秒数（左右に送って通り過ぎた写真は数えない）
    nonisolated static let watchSeconds: TimeInterval = 1

    /// 見たことを送る写真か（自分の写真でなければ送る）
    static func counts(_ photo: Photo, viewerId: String?) -> Bool {
        !photo.id.isEmpty && !PhotoOwnership.isMine(photo: photo, me: viewerId)
    }

    /// 画面に出す文（読み上げも同じ）。0 も出す（出さないと、数える仕組みが無いように見える・2027-01-01）
    static func label(_ n: Int, language: String = Locale.preferredAppLanguage) -> String {
        L("\(n.formatted())人が閲覧", n == 1 ? "Seen by 1 person" : "Seen by \(n.formatted()) people", language: language)
    }
}
