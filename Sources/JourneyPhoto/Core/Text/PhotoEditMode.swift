import Foundation

/// 写真の編集画面の2つの形（2026-12-29 owner 承認）。写真のすぐ下で切り替える。
/// 直した内容は同じレシピなので、切り替えても消えない
enum PhotoEditMode: String, CaseIterable, Identifiable, Equatable {
    /// 「かんたん」。フィルムを選んで強さを決める。つまみは4つだけ
    case simple
    /// 「くわしく」。全部のつまみ、トーンカーブ、色ごと
    case detailed

    var id: String { rawValue }

    var label: String { label(in: Locale.preferredAppLanguage) }

    func label(in language: String) -> String {
        switch self {
        case .simple: return L("かんたん", "Simple", language: language)
        case .detailed: return L("くわしく", "Detailed", language: language)
        }
    }

    var identifier: String { "photoEdit.mode.\(rawValue)" }
}

extension PhotoEditScreen {

    /// 「かんたん」の札。画面の状態は札を1つ（`PhotoEditScreen.tab`）だけ持ち、「明るさと色」は「明るさ」の札に当てる
    /// （`PhotoEditScreen.simpleTab`）。だから切り替えても、フィルムと切り抜きはそのまま残る
    enum SimpleTab: CaseIterable, Equatable, PagedTab {
        case film, light, crop

        /// 対応する「くわしく」の札
        var tab: Tab {
            switch self {
            case .film: return .film
            case .light: return .adjust
            case .crop: return .crop
            }
        }

        init(_ tab: Tab) {
            switch tab {
            case .film: self = .film
            case .crop: self = .crop
            case .adjust, .color, .effects, .region: self = .light
            }
        }

        var tabTitle: String { self == .light ? L("明るさと色", "Light & color") : tab.tabTitle }
        var tabIdentifier: String { tab.tabIdentifier }
    }
}

extension PhotoEditScreen.Adjustment {

    /// 「かんたん」のつまみ（並びは画面の順）。「くわしく」と同じ項目を動かす
    static let simple: [PhotoEditScreen.Adjustment] = [.exposure, .contrast, .temperature, .vibrance]

    /// 「かんたん」での名前
    var simpleLabel: String {
        switch self {
        case .exposure: return L("明るさ", "Brightness")
        case .contrast: return L("くっきり", "Contrast")
        case .temperature: return L("暖かさ", "Warmth")
        case .vibrance: return L("鮮やかさ", "Vividness")
        default: return label
        }
    }

    /// 「かんたん」の印（SF Symbols の名前。「くわしく」の行は字だけ）
    var simpleSymbol: String {
        switch self {
        case .contrast: return "circle.lefthalf.filled"
        case .temperature: return "thermometer.medium"
        case .vibrance: return "drop"
        default: return "sun.max"
        }
    }
}
