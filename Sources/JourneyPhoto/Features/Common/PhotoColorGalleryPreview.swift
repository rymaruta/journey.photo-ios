import SwiftUI
import UIKit

/// UI テストで「写真の色」の書き出し画像を、写真の形（縦長 3:4・横長 3:2・正方形）× 置き場（ストーリー・投稿 4:5・1:1）で撮るための
/// 見本の画面（Debug のみ・`-JPPreviewPhotoColor YES`・2026-11-18）。
///
/// 写真はアプリに入っている見本の1枚（`PreviewUploadSample.assetName`・利用者の写真ではない）を、その形に真ん中で切って使う。
/// ほかに、白い写真・黒い写真（明暗の比の端）と、撮影地の長い見本、ストーリーの縦長 9:16。字は見本の中身（兼六園・2026-10-10）。
/// ログインも通信も要らない。Release では出ない
struct PhotoColorGalleryPreview: View {
    static let launchKey = "JPPreviewPhotoColor"

    static var isRequested: Bool { GalleryPreviewPager.isRequested(launchKey) }

    enum Shape: String, CaseIterable {
        case portrait, landscape, square, tall
        /// 幅 ÷ 高さ（tall は縦長 9:16・ストーリーの見本だけ）
        var aspect: CGFloat {
            switch self {
            case .portrait: return 3.0 / 4.0
            case .landscape: return 3.0 / 2.0
            case .square: return 1
            case .tall: return 9.0 / 16.0
            }
        }
    }

    enum Target: String, CaseIterable { case story, post4x5, post1x1 }

    /// 見本の写真（アプリの見本の1枚・白・黒）と中身（ふつう・撮影地の長い見本）
    enum Sample: String { case kenrokuen, white, black, long }

    struct Combo {
        let shape: Shape
        let target: Target
        let sample: Sample
        var name: String { "\(target.rawValue)-\(shape.rawValue)-\(sample.rawValue)" }
    }

    static let combos: [Combo] = Target.allCases.flatMap { target in
        [Shape.portrait, .landscape, .square].map { Combo(shape: $0, target: target, sample: .kenrokuen) }
    } + [Combo(shape: .landscape, target: .story, sample: .white),
         Combo(shape: .portrait, target: .post4x5, sample: .black),
         Combo(shape: .portrait, target: .story, sample: .long),
         Combo(shape: .square, target: .post4x5, sample: .long),
         // 縦長 9:16 のストーリー（上の余白を左右とそろえて写真を縮める形・2026-11-18）
         Combo(shape: .tall, target: .story, sample: .kenrokuen)]

    static let takenDay = TripBook.utcCalendar.date(from: DateComponents(year: 2026, month: 10, day: 10))

    static func location(_ sample: Sample) -> String {
        switch sample {
        case .kenrokuen, .white, .black: return "兼六園, 兼六町, 金沢市, 石川県, 920-0936, 日本"
        // 最小の字でも入らない地名（一つ上の単位を大きく出す形になる）
        case .long: return "Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch, Isle of Anglesey County, United Kingdom"
        }
    }

    /// 見本の写真を、形の縦横比にした JPEG（白・黒は一色の写真）
    static func photo(_ shape: Shape, sample: Sample) -> Data? {
        #if os(Linux)
        return nil   // Linux の SDK 模型には画像の描画が無い（見本は Mac の UI テストだけで使う）
        #else
        if sample == .white || sample == .black {
            let size = CGSize(width: 1200, height: (1200 / shape.aspect).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.92) { context in
                (sample == .white ? UIColor.white : UIColor.black).setFill()
                context.cgContext.fill(CGRect(origin: .zero, size: size))
            }
        }
        return KoyomiGalleryPreview.photo(aspect: shape.aspect)
        #endif
    }

    static func render(_ combo: Combo) async -> Data? {
        guard let photo = photo(combo.shape, sample: combo.sample) else { return nil }
        let location = location(combo.sample)
        switch combo.target {
        case .story:
            let facts = TravelStory.Facts(location: location, takenDay: takenDay, name: "旅灯")
            var choice = TravelStory.Choice()
            choice.kind = .photoColor
            choice.placeLevel = .city
            choice.dateLevel = .date
            return TravelStoryRenderer.render([photo], facts: facts, choice: choice)?.data
        case .post4x5, .post1x1:
            let credit = SignatureShareCardRenderer.Credit(
                name: "旅灯", username: "tabi_akari", location: LocationMatch.shareCardDisplay(location), coords: nil,
                camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
                verified: false, proStyle: nil, early: false, badge: nil,
                place: LocationMatch.shareCardPlace(location), takenDay: takenDay)
            return await SignatureShareCardRenderer.render(photo, credit: credit,
                                                           ratio: combo.target == .post4x5 ? .portrait : .square,
                                                           style: .photoColor)
        }
    }

    var body: some View {
        GalleryPreviewPager(identifier: "photoColorGallery", names: Self.combos.map(\.name)) { await Self.render(Self.combos[$0]) }
    }
}
