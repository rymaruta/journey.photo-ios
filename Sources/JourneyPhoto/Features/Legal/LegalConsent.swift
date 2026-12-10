import Foundation
// `ObservableObject` と `@Published` は Combine のもの。SwiftUI を読む
// ファイルは再輸出で使えるが、ここは読んでいないので明示する
import Combine

/// 規約への同意。
///
/// **審査要件（1.2 / UGC）。** 利用者が作った内容を載せるアプリは、
/// 「不適切な内容を許さない」ことを含む規約に**使う前に同意させる**必要が
/// ある。Web 版には `/terms` と `/privacy` があるので、文面はそちらに寄せ、
/// アプリは同意の記録だけを持つ。
@MainActor
final class LegalConsent: ObservableObject {

    /// 規約を変えたら上げる。上げると全員にもう一度出る。
    ///
    /// 2026-11-25 判断（審査 1.2 の差し戻し・札 #604）: 2 に上げた。規約に「不適切な投稿といやがらせは一切許さない。
    /// 違反した投稿は消し、利用を止める」を足したので、前の版に同意した人にもう一度出す（Web の `LEGAL_CONSENT_VERSION` と同じ数）
    nonisolated static let currentVersion = 2

    /// この画面が求める版。**テストから差し替えるために開けてある。**
    ///
    /// 開けていないと、`currentVersion` が 1 のあいだは
    /// 「古い版に同意済み」が 0（＝既定値）としか書けず、
    /// **`< ` を `== 0` に変えても落ちないテスト**しか書けない
    /// （実際そう書いてしまい、変異で当てて気づいた）。
    let requiredVersion: Int

    private static let key = "legal.consent.version"

    @Published private(set) var acceptedVersion: Int

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, requiredVersion: Int = LegalConsent.currentVersion) {
        self.defaults = defaults
        self.requiredVersion = requiredVersion
        self.acceptedVersion = defaults.integer(forKey: Self.key)
    }

    var needsConsent: Bool { acceptedVersion < requiredVersion }

    func accept() {
        defaults.set(requiredVersion, forKey: Self.key)
        acceptedVersion = requiredVersion
    }

    /// 規約とプライバシーポリシーの場所。サイトと同じ文面を出す
    /// （2か所に置くと必ず食い違う）。
    static var termsURL: URL { AppConfig.siteBaseURL.appendingPathComponent("terms") }
    static var privacyURL: URL { AppConfig.siteBaseURL.appendingPathComponent("privacy") }

    /// プライバシーポリシーの当たる節へ直接開く URL（Web の各節の `id="section-<番号>"`・2026-12-10 owner 了承）。
    /// 設定の「くわしく」から開く: すれちがい乗車券とトランクは 5、Google などの検索は 4、AI への送信は 9
    static func privacySectionURL(_ section: PrivacySection) -> URL {
        sectionURL(section, in: privacyURL)
    }

    /// ポリシーの URL に節の印（`#section-<番号>`）を付ける（試験は接続先を読まずに確かめる）
    nonisolated static func sectionURL(_ section: PrivacySection, in policy: URL) -> URL {
        var parts = URLComponents(url: policy, resolvingAgainstBaseURL: false)
        parts?.fragment = "section-\(section.rawValue)"
        return parts?.url ?? policy
    }

    /// プライバシーポリシーの節の番号（Web のポリシーの第◯条）
    enum PrivacySection: Int {
        /// 第4条（検索に出さない）
        case searchEngines = 4
        /// 第5条（すれちがい乗車券・トランクで、ほかの人に伝わること）
        case sharedWithOthers = 5
        /// 第9条（第三者への提供と委託先。AI への送信）
        case thirdParties = 9
    }

    /// 問い合わせ先。
    ///
    /// **審査で要る。** 利用者が作った内容を載せるアプリは、通報の受け皿に
    /// 連絡が取れる必要がある（ガイドライン 1.2）。サイトの規約ページと
    /// 同じ宛先を使う（`.github/workflows/deploy.yml` の `contactEmail`）。
    /// 2か所に別の宛先を書くと、どちらかが必ず死ぬ。
    /// **`nonisolated`**: 画面を持たない層（通報のメール・`ModerationService`）からも読む定数。
    /// main actor に縛ると、そこから読むたびに Swift 6 で止まる警告が出た（2026-10-16）
    nonisolated static let contactEmail = "journey.photo.official@gmail.com"

    static var contactURL: URL? {
        URL(string: "mailto:\(contactEmail)?subject=" +
            ("Journey Photo（iOS）について".addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed) ?? ""))
    }
}
