import Foundation
import PhotosUI
import SwiftUI

/// 写真選びで選んだ1枚を読む共通の口（1.6.29・2026-12-27）。
///
/// iCloud にしか無い写真は選んだあとに落としてくるので、弱い電波では長くかかり、返らないこともある。
/// 上限なしで待つと、閉じさせない印（差し替え・カバー）が解けず画面に閉じ込める。待つのは60秒まで
/// （投稿の `UploadViewModel.pickedLoadTimeout`、ストーリーの `StorySimpleRules.pickLoadTimeout` と同じ長さ）
enum PickedPhoto {

    /// 待つ上限（秒）
    static let limit: TimeInterval = 60

    /// 選んだ1枚の中身。読めない・時間切れ・待つのをやめた回は nil
    static func read(_ item: PhotosPickerItem) async -> Data? {
        await read { try await item.loadTransferable(type: Data.self) }
    }

    /// 読む口を差し替えられる形（試験で、終わらない読み込みを作る）
    static func read(within seconds: TimeInterval = limit, isolation: isolated (any Actor)? = #isolation,
                     _ load: @escaping () async throws -> Data?) async -> Data? {
        await AsyncTimeout.firstWithin(seconds: seconds) { () async -> Data? in try? await load() }
    }

    /// 読んでから使うまでの流れ。
    ///
    /// - 読んでいる間だけ `setReading(true)`。**使い始める前に下ろす**ので、画面は「読んでいる間は閉じられる、
    ///   送っている間は閉じさせない」を分けられる
    /// - 読んでいる間に取り消された（閉じた）・人が替わった回は、**遅れて届いた写真を使わず、何も言わない**
    @MainActor
    static func take(viewer: () -> String?, setReading: (Bool) -> Void, read: () async -> Data?,
                     unreadable: () -> Void, use: (Data) async -> Void) async {
        let owner = viewer()
        setReading(true)
        let data = await read()
        setReading(false)
        guard !Task.isCancelled, viewer() == owner else { return }
        guard let data else { return unreadable() }
        await use(data)
    }

    /// 整えてから送る。**取り消せないのは、実際に送っている間（`setSending(true)`）だけ。**
    ///
    /// 整えている間に閉じた・人が替わった（`wanted` が false）ら送らずに nil。閉じる動きの途中で読み終えると、
    /// 画面はもう閉じるのに、やめたはずの写真が公開中の写真に送られていた（2026-12-27）
    @MainActor
    static func send<Ready, Answer>(wanted: () -> Bool, setSending: (Bool) -> Void, prepare: () async throws -> Ready,
                                    send: (Ready) async throws -> Answer) async throws -> Answer? {
        let ready = try await prepare()
        guard wanted() else { return nil }
        setSending(true)
        defer { setSending(false) }
        return try await send(ready)
    }
}
