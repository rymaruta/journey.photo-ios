// swift-tools-version: 5.9
//
// **Dependabot に Swift の部品の新しい版を知らせてもらうための写し。ビルドには使わない。**
//
// 2026-11-30 判断: アプリの部品は `project.yml`（XcodeGen）の `packages:` で決めていて、
// .xcodeproj も Package.resolved もコミットしていない。Dependabot が読めるのは Package.swift と
// .xcodeproj（project.pbxproj）だけなので、そのままでは1つも見つけられない。ルートの Package.swift は
// Linux の型検査用で外の部品を持たず、`swift-tools-version: 6.4` は Dependabot の Swift（v5・v6）では読めない。
//
// だからここに、`project.yml` の部品を**同じ URL・下限の版を `exact:` で**並べる。
// `exact:` にするのは、小さい版（minor・patch）が出ても Dependabot が PR を出すように（`from:` だと、
// 範囲の中の新しい版では何も言わない）。アプリの版の決め方は `project.yml` の「この版以上」のまま。
//
// Dependabot の PR が来たら: ここで上がった版を、`project.yml` の同じ部品の下限（`from:` / `minVersion:`）にも書く。
// 片方だけだと `Tools/check-config.py` が落ちる（PR の検証の「静的な検査」が赤になり、Mac の段も回らない）。
// 両方そろえて push すると、PR の検証の Mac が新しい版で組んで試す。
//
// 部品を足す・消すときも、`project.yml` とここを一緒に変える。
import PackageDescription

let package = Package(
    name: "JourneyPhotoDependencies",
    dependencies: [
        .package(url: "https://github.com/aws-amplify/amplify-swift", exact: "2.65.0"),
        .package(url: "https://github.com/google/GoogleSignIn-iOS", exact: "10.1.0"),
        .package(url: "https://github.com/awslabs/aws-crt-swift", exact: "0.64.6"),
    ],
    targets: []
)
