import Foundation
import Combine

/// メダルを名前の横に飾る・外す（手に取った画面と、新しい段の画面で同じに使う）
@MainActor
final class MedalDecorator: ObservableObject {
    @Published private(set) var saving = false
    @Published private(set) var errorMessage: String?
    /// 押して変えたあとの値（押す前は nil＝開いた画面が渡した値のまま）
    @Published private(set) var decorated: Bool?

    /// 名前の横の画面で決めるのと同じ部分更新。棚とマイページは `noteProfileChanged` で読み直す
    func set(_ on: Bool, key: String, profiles: ProfileService, auth: AuthStore) async {
        guard !saving else { return }
        saving = true
        errorMessage = nil
        defer { saving = false }
        do {
            try await profiles.update(Self.patch(key: key, on: on))
            decorated = on
            auth.noteProfileChanged()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? Self.failed(on: on)
        }
    }

    nonisolated static func patch(key: String, on: Bool) -> ProfilePatch {
        var patch = ProfilePatch()
        patch.displayBadge = Clearable(on ? key : nil)
        return patch
    }

    nonisolated static func failed(on: Bool) -> String {
        on ? L("飾れませんでした。時間をおいてもう一度お試しください。", "Couldn't save. Please try again later.")
            : L("外せませんでした。時間をおいてもう一度お試しください。", "Couldn't remove it. Please try again later.")
    }
}
