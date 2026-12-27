import Foundation

/// アプリに同梱したデータの出典（設定 → 利用規約とプライバシーポリシー → データの出典・`LegalLinksView`）。
///
/// 2026-11-19 判断（担当の取りまとめ役）: 共有カードの地図に市区町村の役所の位置（国土数値情報・CC BY 4.0）と
/// 総務省の団体コードを同梱したので、それぞれの決まりが求める出典の表示をアプリの中に置く。Web の規約は変えない。
/// 地図の国と都道府県の輪郭（Natural Earth・パブリックドメイン）も、今まで出していなかったので一緒に並べる。
///
/// 書き方は各決まりの出典記載例に合わせる（「〜を加工して作成」）。中黒「・」で区切らない（owner の好み）
enum DataSources {
    struct Source: Equatable, Identifiable {
        /// 読み上げと UI テストの識別子の末尾
        let id: String
        /// 出典の名前（リンクの字・真鍮）
        let title: String
        /// 何に使っているかと、決まり
        let detail: String
        /// 出典の頁
        let url: URL
        /// 決まりの本文（CC BY 4.0 など）。あれば行の下に押せるリンクとして出す
        var license: License? = nil
    }

    struct License: Equatable {
        let label: String
        let url: URL
    }

    /// CC BY 4.0 の本文（日本語の頁）
    static let ccBy4 = License(label: L("CC BY 4.0 の本文", "CC BY 4.0 license"),
                               url: URL(string: "https://creativecommons.org/licenses/by/4.0/deed.ja")!)

    static let all: [Source] = [
        Source(id: "ksj",
               title: L("国土数値情報（国土交通省）", "National Land Numerical Information (MLIT)"),
               detail: L("市区町村役場の位置: 「国土数値情報（市町村役場等及び公的集会施設データ）」（国土交通省）を加工して作成（CC BY 4.0）",
                         "Municipal office locations: adapted from \"National Land Numerical Information (Municipal Offices and Public Meeting Facilities)\" (MLIT) (CC BY 4.0)"),
               url: URL(string: "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-P05-2022.html")!,
               license: ccBy4),
        Source(id: "soumu",
               title: L("総務省「全国地方公共団体コード」", "MIC Local Government Codes"),
               detail: L("市区町村の名前と都道府県: 「全国地方公共団体コード」（総務省、令和6年1月1日現在）を加工して作成（公共データ利用規約 第1.0版）",
                         "Municipality names and prefectures: adapted from \"Local Government Codes\" (Ministry of Internal Affairs and Communications, as of January 1, 2024) (Public Data License 1.0)"),
               url: URL(string: "https://www.soumu.go.jp/denshijiti/code.html")!),
        Source(id: "naturalEarth",
               title: "Natural Earth",
               detail: L("共有カードの地図の国と都道府県の輪郭: Natural Earth（パブリックドメイン）を加工して作成",
                         "Country and prefecture outlines on share card maps: adapted from Natural Earth (public domain)"),
               url: URL(string: "https://www.naturalearthdata.com/")!),
        // 2026-12-06（札 #829）: スタンプ帳の道の駅の段の駅の表（`michi-stations.json`・`Tools/generate-michi-stations.py`）
        Source(id: "mlitMichi",
               title: L("国土交通省『道の駅』一覧", "MLIT roadside station list"),
               detail: L("スタンプ帳の駅の名前と所在地: 国土交通省『道の駅』一覧（国土交通省ウェブサイト）を加工して作成（公共データ利用規約 第1.0版）",
                         "Station names and locations in the stamp book: adapted from the MLIT roadside station list (Public Data License 1.0)"),
               url: URL(string: "https://www.mlit.go.jp/road/Michi-no-Eki/list.html")!),
        Source(id: "wikidata",
               title: "Wikidata",
               detail: L("スタンプ帳の駅の位置: Wikidata（CC0）を加工して作成",
                         "Station locations in the stamp book: adapted from Wikidata (CC0)"),
               url: URL(string: "https://www.wikidata.org/wiki/Q1187691")!),
        // 2026-12-23: 海外の国と地域の国旗（`Assets.xcassets/Flags`・`Tools/make-country-flags.cjs`）。
        // MIT は著作権の表示と文面を一緒に配ることが条件なので、文面をアプリに持つ
        Source(id: "flagIcons",
               title: "flag-icons",
               detail: L("海外の国と地域の国旗の絵: flag-icons を加工して作成（MIT License）",
                         "Country flag images: adapted from flag-icons (MIT License)") + "\n\n" + flagIconsLicense,
               url: URL(string: "https://github.com/lipis/flag-icons")!),
        // 2026-12-27: 撮影地の候補を、端末の中で代表写真と見比べる部品（`PlacePartsCenter` が落とす）。表示の中身は、配っている
        // `LICENSE-TinyCLIP.txt` と同じ
        Source(id: "tinyClip",
               title: "TinyCLIP",
               detail: L("撮影地の候補を探すとき、iPhone の中で写真を見比べる部品: TinyCLIP を iPhone 向けに変換して使用（MIT License）",
                         "On-device photo matching for place ideas: TinyCLIP, converted for iPhone (MIT License)") + "\n\n" + tinyClipLicense,
               url: URL(string: "https://github.com/microsoft/Cream/tree/main/TinyCLIP")!),
    ]

    /// TinyCLIP の許諾の文面（行の折り返しだけ外した）
    static let tinyClipLicense = """
        MIT License
        Copyright (c) Microsoft Corporation.

        """ + "\n" + mitTerms + """


        MIT license: CLIP (https://github.com/openai/CLIP), CoFi (https://github.com/princeton-nlp/CoFiPruning), OpenCLIP (https://github.com/mlfoundations/open_clip)
        BSD-style license: PyTorch (https://github.com/pytorch/pytorch)
        """

    /// MIT License の、著作権の表示より後ろ（どの部品でも同じ）
    private static let mitTerms = """
        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
        """

    /// flag-icons の MIT License の文面（配られている `LICENSE` のまま。行の折り返しだけ外した）
    static let flagIconsLicense = """
        The MIT License (MIT)

        Copyright (c) 2013 Panayiotis Lipiridis

        """ + "\n" + mitTerms
}
