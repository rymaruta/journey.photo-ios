import SwiftUI
import UIKit

/// **ホーム画面のアイコンを選ぶ**（2026-12-14・札 #902・案の模型「案4 アプリのアイコンを選ぶ」）。
///
/// 誰でも無料で選べる。押すとすぐ替わり、iPhone が「アイコンを変更しました」の窓を1回出す（iOS の決まりで消せない）。
/// 替わるのはホーム画面のアイコンだけで、アプリの中の見た目はそのまま。
/// 絵は `Assets.xcassets/AppIcon<名前>.appiconset`、使う名前は `project.yml` の
/// `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`（足すときは3か所とも）
enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard, sakura, momiji, yuki, brass

    var id: String { rawValue }

    /// iOS に渡す名前。標準は nil（主のアイコンに戻す）
    var iconName: String? {
        switch self {
        case .standard: return nil
        case .sakura: return "AppIconSakura"
        case .momiji: return "AppIconMomiji"
        case .yuki: return "AppIconYuki"
        case .brass: return "AppIconBrass"
        }
    }

    /// 今の名前から選んでいる物を引く。知らない名前は標準として出す
    init(iconName: String?) {
        self = Self.allCases.first { $0.iconName == iconName } ?? .standard
    }

    var label: String {
        switch self {
        case .standard: return L("標準", "Standard")
        case .sakura: return L("桜", "Sakura")
        case .momiji: return L("紅葉", "Autumn leaves")
        case .yuki: return L("雪", "Snow")
        case .brass: return L("真鍮", "Brass")
        }
    }

    /// 見本の地（アイコンの絵と同じ色・上から下へ）
    var colors: [Color] {
        switch self {
        case .standard: return [.black, .black]
        case .sakura: return [Color(hex: 0xF7D3DC), Color(hex: 0xE796AB)]
        case .momiji: return [Color(hex: 0xE06A33), Color(hex: 0x8F2016)]
        case .yuki: return [Color(hex: 0xF4F7FA), Color(hex: 0xC3CFDC)]
        case .brass: return [Color(hex: 0xDCC08A), Color(hex: 0xA8834A)]
        }
    }

    /// 見本の印の色
    var markColor: Color {
        switch self {
        case .standard, .sakura, .momiji: return .white
        case .yuki: return Color.black.opacity(0.82)
        case .brass: return .black
        }
    }

    static var title: String { L("アプリのアイコン", "App icon") }
    static var note: String {
        L("ホーム画面のアイコンだけが変わります。アプリの中の見た目はそのままです。",
          "Only the Home Screen icon changes. The app itself looks the same.")
    }
    static var failure: String { L("アイコンを変えられませんでした。もう一度お試しください。", "Couldn\u{2019}t change the icon. Please try again.") }
}

private extension Color {
    nonisolated init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// 設定の行「アプリのアイコン」。右に今のアイコンの名前
struct AppIconSettingsRow: View {
    @State private var current = AppIconChoice(iconName: UIApplication.shared.alternateIconName)

    var body: some View {
        NavigationLink { AppIconPickerPage(current: $current) } label: {
            JPRowLabel(title: AppIconChoice.title, value: current.label)
        }
        .buttonStyle(JPRowButtonStyle())
        .accessibilityIdentifier("settings.appIcon")
    }
}

/// アイコンを選ぶ画面。3つずつ並べ、選んでいる物は真鍮の輪と真鍮の名前（黒地の上の合図）
struct AppIconPickerPage: View {
    @Binding var current: AppIconChoice
    @State private var changing = false
    @State private var failed = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: JPSpace.s), count: 3)

    var body: some View {
        SettingsPage(AppIconChoice.title) {
            LazyVGrid(columns: columns, spacing: JPSpace.m) {
                ForEach(AppIconChoice.allCases) { choice in
                    tile(choice)
                }
            }
            if failed {
                Text(AppIconChoice.failure)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .accessibilityIdentifier("settings.appIcon.failed")
            }
            Text(AppIconChoice.note)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.faint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.xxs)
        }
    }

    private func tile(_ choice: AppIconChoice) -> some View {
        let selected = choice == current
        return Button {
            pick(choice)
        } label: {
            VStack(spacing: JPSpace.xs) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(selected ? WebTheme.accent : .clear, lineWidth: 2)
                        .frame(width: 76, height: 76)
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(LinearGradient(colors: choice.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                        .overlay(Image("BrandMark").resizable().renderingMode(.template).scaledToFit()
                            .foregroundStyle(choice.markColor).frame(width: 38, height: 38))
                        .frame(width: 64, height: 64)
                }
                Text(choice.label)
                    .font(.footnote)
                    .foregroundStyle(selected ? WebTheme.accent : WebTheme.text2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(changing)
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appIcon.\(choice.rawValue)")
    }

    private func pick(_ choice: AppIconChoice) {
        guard choice != current, !changing, UIApplication.shared.supportsAlternateIcons else { return }
        changing = true
        failed = false
        Task { @MainActor in
            defer { changing = false }
            do {
                try await UIApplication.shared.setAlternateIconName(choice.iconName)
                current = choice
            } catch {
                failed = true
            }
        }
    }
}
