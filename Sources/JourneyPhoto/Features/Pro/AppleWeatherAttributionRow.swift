import SwiftUI

/// Apple Weather の印と法的な出典のリンク。**WeatherKit の表示の決まり**（天気の近くに出す）。
/// 印の画像は出典の口から読む（`WeatherAttribution`）。読めない間は字の印。天気を出す画面は全部これを使う
struct AppleWeatherAttributionRow: View {
    let legalURL: URL

    /// Apple Weather の印（出典の口から読んだもの・読めなければ nil のまま字の印）
    @State private var weatherMarks: WeatherAttributionMarks?

    var body: some View {
        HStack(spacing: JPSpace.s) {
            appleWeatherMark
            Spacer(minLength: JPSpace.xs)
            Link(destination: legalURL) {
                Text(LightForecastText.legalLink)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.accent)
                    .underline()
                    .frame(minHeight: WebTheme.minTapTarget, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("lightForecast.attribution")
        }
        .task { weatherMarks = await WeatherAttribution.load() }
    }

    /// 印の画像（読めたら）か、字の印（読めない間・読めないとき）。読み上げは「Apple Weather」
    @ViewBuilder
    private var appleWeatherMark: some View {
        if let url = weatherMarks?.darkMark, StoreDemo.allowsImage(url) {
            // 画像は 3x（高さ 42px）。高さ 14pt の枠に縦横比のまま収める
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: .fit)
                default:
                    textMark
                }
            }
            .frame(height: WeatherAttributionMarks.markHeight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(weatherMarks?.serviceName ?? "Apple Weather")
            .accessibilityIdentifier("lightForecast.appleWeather")
        } else {
            textMark
                .accessibilityLabel("Apple Weather")
                .accessibilityIdentifier("lightForecast.appleWeather")
        }
    }

    private var textMark: some View {
        Text(WeatherAttribution.textMark)
            .font(JPFont.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.text)
            .fixedSize()
    }
}
