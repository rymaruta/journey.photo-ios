import Foundation

/// 「同じ日に撮ったあなたの写真」の札（`GroupPhotoShare`）を × で閉じたまとまり（人ごと・端末の中だけ）。
/// 日付の印なので、旅の下書きの控え（`DevelopProgressStore`・30日で消える）とは分ける。グループの写真は後から開き直すため、
/// 日がたっても同じ札をまた出さない
struct GroupPhotoShareStore {

    private struct Entry: Codable, Equatable {
        let groupId: String
        let days: GroupPhotoShare.Days
    }

    private static let baseKey = "journey-photo-group-share-closed"
    /// 残す件数（古い方から消す）
    static let limit = 100

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ userId: String) -> String { "\(Self.baseKey):\(userId)" }

    private func entries(_ userId: String) -> [Entry] {
        guard let data = defaults.data(forKey: key(userId)) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    /// そのグループで閉じたまとまり
    func closed(groupId: String, userId: String?) -> [GroupPhotoShare.Days] {
        guard let userId, !userId.isEmpty else { return [] }
        return entries(userId).filter { $0.groupId == groupId }.map(\.days)
    }

    func close(_ days: GroupPhotoShare.Days, groupId: String, userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        let entry = Entry(groupId: groupId, days: days)
        let next = entries(userId).filter { $0 != entry } + [entry]
        guard let data = try? JSONEncoder().encode(Array(next.suffix(Self.limit))) else { return }
        defaults.set(data, forKey: key(userId))
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) { defaults.removeObject(forKey: key(userId)) }
}
