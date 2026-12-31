import SwiftUI

/// 旅の記録の節（`TravelRecordView` と、押すと出る数え方の説明）。
///
/// **空（`summary.isEmpty`）なら呼ぶ側が出さない**
/// ——空の部品を並びに置くと、上下の間だけが残る
///
/// 2026-12-02（札 #794・マイページ案 A）: プロフィールの見出しの下から、旅の記録の画面（`TravelRecordScreen`）へ移した。
/// プロフィールには高さ 44 の一行（`TravelSummaryCard`）だけを置く。画面に余白があるので、写真をつないだ線は
/// **初めから開いて出す**（2026-10-21 に格子を上げるために畳んだ「線を見る」は、ここでは要らないので外した）
struct TravelRecordSection: View {

    let summary: ProfileTravelRecord.Summary

    @State private var showDistanceNote = false
    @State private var showCountriesNote = false

    var body: some View {
        TravelRecordView(kilometers: summary.kilometers,
                         countries: summary.countries,
                         coordinates: summary.coordinates,
                         firstYear: summary.firstYear,
                         onDistanceTap: { showDistanceNote = true },
                         onCountriesTap: { showCountriesNote = true })
        .padding(.horizontal, ProfileV2.gutter)
        .padding(.top, JPSpace.xs)
        .alert(L("訪れた国と地域", "Countries and regions"),
               isPresented: $showCountriesNote) {
            Button(Labels.Common.close, role: .cancel) {}
        } message: {
            // **数え方をそのまま書く。** 「思ったより少ない」の答えが
            // ここにある（国名を書いた写真しか数えていない）
            Text(ProfileTravelRecord.countriesNote)
        }
        .alert(L("旅した距離の数え方", "How distance is counted"),
               isPresented: $showDistanceNote) {
            Button(Labels.Common.close, role: .cancel) {}
        } message: {
            Text(ProfileTravelRecord.distanceNote)
        }
    }
}
