import SwiftUI

/// 旅の記録の節（`TravelRecordView` と、押すと出る数え方の説明）。**空（`summary.isEmpty`）なら呼ぶ側が出さない**
/// （並びに置くと、上下の間だけが残る）。写真をつないだ線は初めから開いて出す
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
