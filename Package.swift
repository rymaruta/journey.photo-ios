// swift-tools-version: 6.4
//
// **Xcode のプロジェクトはこれではない**（`project.yml` から XcodeGen が作る）。
// ここは「画面を持たない層」だけを切り出したパッケージで、目的はひとつ:
//
//     Xcode の無い環境（Linux）でも、この層を**本当に型検査して、
//     テストを走らせる**。
//
//     swift build && swift test
//
// SwiftUI・UIKit・ImageIO・Amplify に触るファイルは入れていない
// （Linux に無いため）。つまり**これが緑でも、画面側は検査されていない**。
// 画面側は `Tools/verify.sh` の構文・参照検査までしか見られない。
import PackageDescription

let package = Package(
    name: "JourneyPhoto",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "JourneyPhoto", targets: ["JourneyPhoto"]),
    ],
    targets: [
        // **SDK の模型。** Linux には SwiftUI も UIKit も無いので、
        // 使っている口の「形」だけを宣言したモジュールを置き、画面のコードを
        // そこへ向けて型検査する。実機のビルドには**一切入らない**
        // （Xcode は project.yml から作られ、この Package を見ない）。
        //
        // **これが通っても「SwiftUI として正しい」とは言えない。**
        // 修飾子はどれも素通しなので、SwiftUI 側の制約は見ていない。
        // 見えるのは自分たちのコードの誤り——綴り違い・無いプロパティ・
        // 引数ラベルの不一致・型の取り違え。
        .target(name: "Combine", path: "Shims/Combine"),
        .target(name: "SwiftUI", dependencies: ["Combine"], path: "Shims/SwiftUI"),
        // 描く層（カメラの映像の層の親）。本物は UIKit が再輸出する
        .target(name: "QuartzCore", path: "Shims/QuartzCore"),
        .target(name: "UIKit", dependencies: ["SwiftUI", "ImageIO", "QuartzCore"], path: "Shims/UIKit"),
        .target(name: "PhotosUI", dependencies: ["SwiftUI", "UIKit", "Photos"], path: "Shims/PhotosUI"),
        .target(name: "CoreLocation", path: "Shims/CoreLocation"),
        .target(name: "Photos", dependencies: ["UIKit", "CoreLocation", "ImageIO"], path: "Shims/Photos"),
        .target(name: "MapKit", dependencies: ["SwiftUI", "UIKit", "CoreLocation"], path: "Shims/MapKit"),
        .target(name: "AVFoundation", dependencies: ["QuartzCore"], path: "Shims/AVFoundation"),
        .target(name: "AVKit", dependencies: ["SwiftUI", "AVFoundation", "UIKit"], path: "Shims/AVKit"),
        .target(name: "UserNotifications", path: "Shims/UserNotifications"),
        // 電波の有無の見張り（`NWPathMonitor`・電波なしで使える旅）
        .target(name: "Network", path: "Shims/Network"),
        // 端末の傾き（構図の水準器 `LevelMotion`・2026-10-10）
        .target(name: "CoreMotion", path: "Shims/CoreMotion"),
        // 近くの人を見つける電波（すれちがい `PassRadio`・2026-10-16）
        .target(name: "CoreBluetooth", path: "Shims/CoreBluetooth"),
        // 短い効果音（旅のトランクの貼る・ハンドルの目盛り・カプセル `TrunkSound`・2026-10-17）
        .target(name: "AudioToolbox", path: "Shims/AudioToolbox"),
        // 定期購入（Pro）。SwiftUI と重なる口（`manageSubscriptionsSheet`）があるので SwiftUI を読む
        .target(name: "StoreKit", dependencies: ["SwiftUI"], path: "Shims/StoreKit"),
        .target(name: "ImageIO", path: "Shims/ImageIO"),
        .target(name: "CoreImage", dependencies: ["ImageIO"], path: "Shims/CoreImage"),
        // 写真の字を読む（道の駅のスタンプの駅の名前・`MichiStampReader`・札 #829）
        .target(name: "Vision", dependencies: ["ImageIO"], path: "Shims/Vision"),
        // 写真を特徴にする（撮影地の候補の見比べ・`PhotoFeatureModel`・2026-12-27）
        .target(name: "CoreVideo", dependencies: ["ImageIO"], path: "Shims/CoreVideo"),
        .target(name: "CoreML", dependencies: ["CoreVideo"], path: "Shims/CoreML"),
        .target(name: "UniformTypeIdentifiers", path: "Shims/UniformTypeIdentifiers"),
        // Apple でサインイン（`SignInWithAppleButton`・札 #601）。ボタンは SwiftUI の部品なので SwiftUI を読む
        .target(name: "AuthenticationServices", dependencies: ["SwiftUI"], path: "Shims/AuthenticationServices"),
        // nonce の SHA-256（Apple でサインイン・札 #601）。Linux には CryptoKit が無い
        .target(name: "CryptoKit", path: "Shims/CryptoKit"),
        // マイページの曲のフル尺（YouTube の埋め込みの再生器・2026-12-16）
        .target(name: "WebKit", dependencies: ["UIKit"], path: "Shims/WebKit"),
        // 管理画面に入るときの端末の確認（Face ID・パスコード・`DeviceOwnerAuth`・2026-12-18）
        .target(name: "LocalAuthentication", path: "Shims/LocalAuthentication"),
        .target(name: "Amplify", path: "Shims/Amplify"),
        .target(name: "AWSCognitoAuthPlugin", dependencies: ["Amplify"], path: "Shims/AWSCognitoAuthPlugin"),
        .target(name: "AWSPluginsCore", dependencies: ["Amplify"], path: "Shims/AWSPluginsCore"),

        // **アプリ全体**を模型に向けて型検査する。
        //
        // 画面だけを別モジュールにすると、同じモジュール内の型
        // （`APIClient` など internal）が見えない——iOS では1つのモジュール
        // なので、**1つの target に全部入れる**。
        .target(
            name: "JourneyPhoto",
            dependencies: [
                "SwiftUI", "Combine", "UIKit", "PhotosUI", "Photos", "MapKit", "CoreLocation",
                "AVFoundation", "AVKit", "ImageIO", "CoreImage", "Vision", "UniformTypeIdentifiers", "UserNotifications",
                "StoreKit", "QuartzCore", "Network", "CoreMotion", "CoreBluetooth", "AudioToolbox", "Amplify", "AWSCognitoAuthPlugin", "AWSPluginsCore",
                "AuthenticationServices", "CryptoKit", "WebKit", "LocalAuthentication", "CoreML", "CoreVideo",
            ],
            path: "Sources/JourneyPhoto",
            exclude: ["Resources", "Assets.xcassets"],
            // アプリは言語の版 6（Xcode の project.yml と同じ・2026-11-25）
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "JourneyPhotoTests",
            dependencies: ["JourneyPhoto"],
            path: "Tests/JourneyPhotoTests",
            // 試験は言語の版 5 のまま厳しい確かめ（Linux の XCTest は非同期の setUp・tearDown がアクタに属さず、
            // Apple の XCTest と違う警告が出るため・2026-11-25）。版 6 での確かめは Mac の回
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
    ],
    // 模型（Shims）と試験は版 5（模型は本物の SDK の形を写すだけ。試験は上の注記）。アプリだけ版 6
    swiftLanguageModes: [.v5]
)
