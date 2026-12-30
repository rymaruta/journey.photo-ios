import Foundation

/// 撮影地の候補の見本（画面写真の試験だけ・Debug のみ）。本物の索引にある所を並べる。模擬機の字の読み取りと写真ライブラリは使わない
@MainActor
enum PreviewPlaceCandidates {

    private static let names = ["角島大橋", "伊良部大橋", "古宇利大橋", "高屋神社", "清水寺"]

    /// 見本の探す係（見本の写真で開いた投稿画面と、見本の下書き）。ふだんは nil（本物の係を使う）
    static func search(spots: OfficialSpotService) -> PlaceCandidateSearch? {
        guard PreviewSession.opensUploadSample || PreviewSession.showsPlaceCandidates else { return nil }
        let names = ScreenshotPlaceCatalogLoader()
        let search = PlaceCandidateSearch(sources: .init(readLines: { _ in [] }, spots: { (try? await spots.fetchIndex()) ?? [] },
                                                         catalog: { nil },
                                                         ai: { await PlaceCandidateSearch.askAI($0, names: names, spots: spots, mayAsk: $1) }),
                                          hints: UploadPlaceHintsModel(libraryAccess: { .denied }))
        guard PreviewSession.showsPlaceCandidates else { return search }
        search.extraSteps = { _ in
            [PlaceCandidateStep(source: .text) {
                // 探している間の薄い札も撮れるように、少し待つ
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                return await candidates(spots: spots)
            }]
        }
        return search
    }

    /// AI の見本の答え（`PreviewSession.asksPhotoPlace`）。台帳に無い名前も1つ混ぜる
    static func reply() async throws -> PhotoPlaceReply {
        try await Task.sleep(nanoseconds: 2_000_000_000)
        return PhotoPlaceReply(candidates: (names + ["架空の岬"]).map { .init(name: $0) })
    }

    static func candidates(spots: OfficialSpotService) async -> [PlaceCandidate] {
        let index = (try? await spots.fetchIndex()) ?? []
        let named = names.compactMap { name in index.first { $0.name == name } }
        let picked = named.isEmpty ? Array(index.filter { !$0.isDraft }.prefix(5)) : named
        return picked.map { PlaceCandidate(place: .spot($0), source: .text) }
    }
}
