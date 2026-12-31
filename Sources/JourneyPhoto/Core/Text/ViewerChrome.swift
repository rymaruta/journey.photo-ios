import Foundation

/// 写真を大きく見る画面（`PhotoViewerView`）の**上下の情報を隠すか**。決まりはここに1つだけ置き、画面はこれを読むだけにする。
///
/// 1. **1回押すと隠す、もう1回で出す。** 2回押す（いいね、拡大を戻す）は別の身振りで、1回押しは2回押しが成り立たなかったときだけ届く
/// 2. **隠したまま左右に送っても隠したまま**
/// 3. **拡大中に1回押しても、倍率はそのまま隠す、出すだけ**
/// 4. 🔴 **VoiceOver が動いている間は隠さない。** 途中で点けたときも、隠していた分をすぐ出す
/// 5. 隠している間の戻り方は、もう1回押すか、写真を下へ引いて閉じる（`PhotoDetailPull.viewerStarts`）か、VoiceOver の「戻る」
/// 6. 切り替えは 0.2 秒の濃さ＋少しの寄り。「視差効果を減らす」がオンなら濃さだけ
struct ViewerChrome: Equatable {

    /// 利用者が1回押して隠したか
    private(set) var isHidden = false

    /// 1回押した。**VoiceOver が動いている間は何もしない**（隠さない・4）
    mutating func singleTap(voiceOver: Bool) {
        guard !voiceOver else { return }
        isHidden.toggle()
    }

    /// 上下の情報を出すか
    func shows(voiceOver: Bool) -> Bool {
        voiceOver || !isHidden
    }

    /// 消える・出るのにかける秒（短く・ふわっと）
    static let fadeDuration: Double = 0.2

    /// 消えるときに、端の方へ寄る量（pt）。「視差効果を減らす」がオンなら寄らない（濃さだけ）
    static func slide(reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : 12
    }
}
