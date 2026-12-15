import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 旅の一冊の「その日のことば」の下書きを**端末の中だけで**書く（決まりは `DayWords` の注記）。
///
/// 端末の AI（`SystemLanguageModel.default`・iOS 26 から）に、その日の写真の題と撮影地と時刻を渡す。
/// 失敗（使えない機種、安全の決まりで止まった、時間切れ、見張りに当たった）は黙って nil（下書きを出さないだけ）
enum DayWordsDrafter {

    /// 下書きを書く口（試験は差し替える）。nil なら出さない
    typealias Run = @Sendable (DayWords.Input) async -> String?

    /// 本物（`OnDeviceAI` が使えないときは何もしない）
    static let live: Run = { input in
        switch OnDeviceAI.mode {
        case .sample?: return DayWords.sample
        case .off?: return nil
        case nil: break
        }
        guard OnDeviceAI.isAvailable, !input.isEmpty else { return nil }
        guard let raw = await ask(input) else { return nil }
        // 見張り（`AskGuard.leaks`）は字の多い正規表現なので、画面の処理の外で当てる
        return await Task.detached(priority: .userInitiated) { DayWords.tidyDraft(raw) }.value
    }

    /// 端末の AI に問う。使えない OS・失敗は nil
    static func ask(_ input: DayWords.Input) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            do {
                let session = LanguageModelSession(model: SystemLanguageModel.default, tools: [],
                                                   instructions: DayWords.instructions)
                let response = try await session.respond(to: DayWords.prompt(input),
                                                         generating: DayWordsDraft.self,
                                                         options: GenerationOptions(temperature: 0.6))
                return response.content.text
            } catch {
                DevLog.print("[dayWords] failed \(error)")
                return nil
            }
        }
        return nil
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)
/// 端末の AI の答えの形（2026-12-16 判断）
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct DayWordsDraft {
    @Guide(description: "その日をふり返る短い文。日本語で2〜3文、120文字まで。材料に無いことは書かない")
    var text: String
}
#endif
