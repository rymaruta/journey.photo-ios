import Foundation

/// Pro の頁（`ProPageView`・板「journey.photo 最高の案」18m）の言葉。
///
/// 2026-12-21 判断（ひゃんさんの許可「最高の案作業していいよ！」）: Pro の人が設定やメニューの Pro を押すと、
/// Pro で使えるものと Pro の設定を1か所に並べた頁を開く。前は App Store の定期購入の管理が開くだけで、
/// Pro の機能は設定の3つの節と、すれちがい、トランクに分かれていた。押す回数 3 → 2
enum ProPageText {
    static var title: String { "Journey Photo Pro" }
    static var manage: String { L("App Store で管理", "Manage in App Store") }
    static var featuresTitle: String { L("Pro で使えるもの", "Included with Pro") }
    static var showTitle: String { L("見せ方", "How you appear") }

    /// AI に頼む行の値（2026-12-28・札 #874 の4）。残りの回数は読むだけの口が無いので、Pro の1日の回数を出す
    static var askValue: String { L("1日 \(AskLimits.proDay)回まで", "Up to \(AskLimits.proDay) a day") }

    /// AI で旅行プランを作る行（回数は旅行プランの AI のもの）
    static var aiTripTitle: String { L("AI で旅行プランを作る", "Plan trips with AI") }

    /// 「今月 あと 280回」。読めていなければ nil（「0」と言い切らない）
    static func aiRemaining(_ remaining: Int?) -> String? {
        guard let remaining else { return nil }
        return L("今月 あと \(remaining)回", "\(remaining) left this month")
    }

    static var passTitle: String { L("特別な乗車券", "Special Pass tickets") }

    /// 乗車券の右の値（選んでいる券面の名前）。読めない値は既定の券面
    static func passValue(faceStyle: UInt8?) -> String {
        (PassTicketFaceStyle(rawValue: faceStyle ?? PassTicketFaceStyle.mars.rawValue) ?? .mars).name
    }

    /// トランクの右の値（特別な型の数・`TrunkModel.pro`）
    static var trunkValue: String { L("特別な型 \(TrunkModel.pro.count)", "\(TrunkModel.pro.count) special trunks") }

    /// メニューの Pro の行の一言（板 18g）
    static var menuNote: String {
        L("朝焼けと夕焼けの予報、圏外で開ける旅、Pro の設定", "Sunrise and sunset forecast, offline trips, Pro settings")
    }
}
