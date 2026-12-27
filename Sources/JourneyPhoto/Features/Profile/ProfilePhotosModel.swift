import SwiftUI
import Combine

/// プロフィールの編集で使う自分の写真（カバーの候補とアイコンの候補）の読み込み（2026-12-27 判断、札 #1099）。
///
/// 前は編集画面の `.task` の中で読んでいた。読み終わる前にアイコンの画面へ進むと取り消され、写真があるのに
/// 「写真を投稿すると、ここから選べます。」と出ていた（圏外や失敗も同じ文）。画面が隠れても続く処理で読み、
/// 読み込み中、読めた（0枚も）、読めなかったを分けて渡す
@MainActor
final class ProfilePhotosModel: ObservableObject {
    @Published private(set) var photos: DMAttach.Load<Photo> = .loading
    private var task: Task<Void, Never>?

    /// 読む。もう読めているとき、読んでいる最中は何もしない。`fetch` は読めなければ nil
    func load(fetch: @escaping @MainActor () async -> [Photo]?) {
        guard task == nil, photos.items == nil else { return }
        photos = .loading
        task = Task { [weak self] in
            let fetched = await fetch()
            self?.photos = fetched.map { .loaded($0) } ?? .failed
            self?.task = nil
        }
    }
}

/// 自分の写真を読めなかったときに、候補の所に出す帯（カバーとアイコンで同じ形）
struct ProfilePhotosFailedBand: View {
    let identifier: String
    let retry: () -> Void

    var body: some View {
        JPStateBand(kind: .partial, title: L("写真を読み込めませんでした", "Couldn\u{2019}t load your photos"),
                    message: L("電波の届く所で、もう一度お試しください", "Try again where you have a signal"),
                    actionIdentifier: identifier, action: retry)
    }
}
