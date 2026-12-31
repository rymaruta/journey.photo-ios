import Foundation

/// 投稿を書くときの補助——撮影地の候補と、曲の検索。
///
/// **どちらも認証が要る**（`api-user/serverless.yml` の authorizer）。
/// 外の API（Nominatim・iTunes）を叩く口なので、未認証で開けていない。
struct DiscoveryService {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    // MARK: - 撮影地

    /// 地名の候補。**座標は約1kmに丸めて返る**（サーバー側で丸め済み）。
    struct Place: Decodable, Equatable {
        /// 欄に入れる字。前のサーバーは長い住所（「富士吉田市, 山梨県, 403-8601, 日本」）を返す
        let label: String
        /// 候補の1行目と2行目。前のサーバーは返さない
        var name: String?
        var region: String?
        let lat: Double
        let lng: Double

        var coords: Photo.Coords { Photo.Coords(lat: lat, lng: lng) }
    }

    private struct PlaceList: Decodable { let results: [Place] }

    func searchPlaces(_ query: String) async throws -> [Place] {
        // 保存した字「富士吉田市（山梨県）」でも探し直せるように、括弧は空白にする（サーバーと同じ）
        let trimmed = query.components(separatedBy: CharacterSet(charactersIn: "（）()")).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try await api.authorized(
            .get, "/geocode/search", query: ["q": trimmed, "locale": Locale.preferredAppLanguage], as: PlaceList.self
        ).results
    }

    private struct ReverseResult: Decodable { let place: String? }

    /// 座標から地名を引く。写真に座標だけあって地名が無いときに使う。
    func placeName(lat: Double, lng: Double) async throws -> String? {
        let place = try await api.authorized(
            .get, "/geocode/reverse",
            query: ["lat": String(lat), "lng": String(lng), "locale": Locale.preferredAppLanguage],
            as: ReverseResult.self
        ).place
        return place.map(LocationMatch.fieldText(answer:))
    }

    // MARK: - 曲

    /// 検索結果の1曲。`previewUrl` が無い曲はサーバー側で落としてある。
    struct Song: Decodable, Identifiable, Equatable {
        let id: String
        let title: String
        let artist: String
        let artwork: String
        let previewUrl: String
        let trackUrl: String?

        var artworkURL: URL? { URL(string: artwork) }

        /// 写真に保存する形（`api-user/src/photoUpdate.ts` の `PhotoSong`）。
        var asPhotoSong: Photo.Song {
            Photo.Song(title: title, artist: artist, artwork: artwork,
                       previewUrl: previewUrl, trackUrl: trackUrl)
        }
    }

    private struct SongList: Decodable { let results: [Song] }

    func searchSongs(_ query: String) async throws -> [Song] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try await api.authorized(
            .get, "/music/search", query: ["q": trimmed], as: SongList.self
        ).results
    }
}
