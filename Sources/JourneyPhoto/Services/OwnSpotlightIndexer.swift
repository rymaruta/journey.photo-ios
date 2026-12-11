import Foundation
#if canImport(CoreSpotlight)
import CoreSpotlight
import UniformTypeIdentifiers
#endif

/// 端末の検索（Spotlight）の索引を書き換える係（案8・2026-12-11）。中身は `OwnSpotlight` が決める。
///
/// 書くたびに自分の区分（`OwnSpotlight.domain`）を消してから載せ直す（消した写真・旅を残さない）。
/// Linux の型の確かめでは CoreSpotlight が無いので、何もしない形になる。
enum OwnSpotlightIndexer {

    static func replace(with entries: [OwnSpotlight.Entry]) async {
        #if canImport(CoreSpotlight)
        let index = CSSearchableIndex.default()
        let items = entries.map { entry -> CSSearchableItem in
            let attributes = CSSearchableItemAttributeSet(contentType: .content)
            attributes.title = entry.title
            attributes.contentDescription = entry.detail
            attributes.keywords = entry.keywords
            return CSSearchableItem(uniqueIdentifier: entry.id, domainIdentifier: OwnSpotlight.domain,
                                    attributeSet: attributes)
        }
        try? await index.deleteSearchableItems(withDomainIdentifiers: [OwnSpotlight.domain])
        guard !items.isEmpty else { return }
        try? await index.indexSearchableItems(items)
        #endif
    }

    /// ログアウトしたとき（同じ端末の次の人に前の人の旅を見せない）
    static func clear() async {
        #if canImport(CoreSpotlight)
        try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [OwnSpotlight.domain])
        #endif
    }
}
