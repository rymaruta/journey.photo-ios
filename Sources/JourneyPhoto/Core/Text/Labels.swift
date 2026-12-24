import Foundation

/// 画面の文字。**Web と同じく ja / en の2つだけ。**
///
/// Web 側は `app/i18n/labels.ts` の表と、部品の中の
/// `locale === "en" ? … : …` の2本立てになっている。アプリも同じ形にする:
/// 共通の語は下の `Labels`、画面ごとの文は `L(_:_:)`。
///
/// **端末の言語に従う。** Web は自分で切り替えられる（`LocaleProvider`）が、
/// アプリで同じものを作ると「設定が2か所にある」状態になる。
/// iOS は設定アプリで言語を選べるので、そちらに従う。
func L(_ ja: String, _ en: String) -> String {
    L(ja, en, language: Locale.preferredAppLanguage)
}

/// 言語を渡して選ぶ形。**試験が英語の画面を作るため**（いまアプリは日本語で固定・
/// `Locale.preferredAppLanguage`）。画面のコードは上の `L(_:_:)` を使う
func L(_ ja: String, _ en: String, language: String) -> String {
    language == "en" ? en : ja
}

/// 語をまたいで使う共通の文字。**Web の `labels.ts` から写したもの**
/// ——同じ画面で違う言葉を使わないため。
enum Labels {

    /// アプリの一言（2026-10-16 判断・owner「写真から、次の旅が始まるSNS」）。
    /// 同意画面とログイン画面で別々の一言（「次に撮りたい場所が、見つかる。」「旅の写真を、一冊の記録に。」）
    /// だったのを、この1本にそろえた。**App Store の文言（docs）は別に人が直す**
    enum Brand {
        static var tagline: String { L("写真から、次の旅が始まる。", "Your next journey starts with a photo.") }
        /// 一言を大きな見出しで出すときの改行（「写真から、／次の旅が始まる。」・2026-10-21）。
        /// 字は `tagline` と同じ（改行を抜くと同じ文になる・試験で縛る）
        static var taglineLines: String { L("写真から、\n次の旅が始まる。", "Your next journey\nstarts with a photo.") }
    }

    enum Navigation {
        static var favorites: String { L("いいねした写真", "Liked Photos") }
        static var map: String { L("撮影地マップ", "Map") }
        /// 下のタブの札と、その画面の見出し・戻る。**同じ語を1か所で持つ**
        /// （札が「Search」で見出しが「Explore」のように英語で割れていた）
        static var searchTab: String { L("探す", "Search") }
        static var mapTab: String { L("マップ", "Map") }
        static var mypage: String { L("マイページ", "My Page") }
        static var albums: String { L("共同アルバム", "Shared Albums") }
        static var account: String { L("アカウント", "Account") }
        static var upload: String { L("アップロード", "Upload") }
        static var profile: String { L("プロフィール", "Profile") }
        static var login: String { L("ログイン", "Sign in") }
        static var logout: String { L("ログアウト", "Logout") }
        static var signup: String { L("新規登録", "Sign up") }
    }

    enum Gallery {
        static var empty: String { L("該当する写真がありません。", "No photos found.") }
        /// ホームが0枚のとき。2026-12-21 判断: ホームは絞り込みが無いので「該当する」と言わない
        static var homeEmpty: String { L("まだ写真がありません", "No photos yet") }
        static var search: String { L("写真を検索（タイトル、説明、タグなど）", "Search photos") }
    }

    enum Category {
        static var all: String { L("すべて", "All") }

        /// 保存されている分類の語を、画面の言葉にする。
        /// **知らない語はそのまま出す**——消すと分類が無いように見える。
        static func name(_ raw: String) -> String {
            let table: [String: String] = [
                "photography": "写真", "illustration": "イラスト", "design": "デザイン",
                "nature": "自然", "landscape": "風景", "architecture": "建築",
                "street": "街", "people": "人物", "animal": "動物", "food": "食べ物",
            ]
            guard Locale.preferredAppLanguage != "en" else {
                // 英語では保存されている語（英語）をそのまま出す
                return raw
            }
            return table[raw] ?? raw
        }
    }

    enum Common {
        static var close: String { L("閉じる", "Close") }
        static var cancel: String { L("キャンセル", "Cancel") }
        static var delete: String { L("削除", "Delete") }
        static var save: String { L("保存する", "Save") }
        static var retry: String { L("もう一度", "Try again") }
        /// フォローの失敗の知らせ。押した操作で言う（「うまくいきませんでした」では、何がだめだったか分からない）
        static func followFailed(wanted: Bool) -> String {
            wanted ? L("フォローできませんでした", "Couldn't follow") : L("フォローを外せませんでした", "Couldn't unfollow")
        }
        /// 送れなかった物を送り直す（投稿・ストーリー・ストーリーの返信・DM・投稿の送り直しの1枚目から。
        /// 2026-12-10 判断: 6か所に写して書いていて、英語も「Try again」と「Send again」に割れていた）
        static var sendAgain: String { L("もう一度送る", "Send again") }
        static var send: String { L("送信", "Send") }
        /// 「通報する」と旗の印（2026-11-30 判断）。写真、人、コメント、DM、グループ、旅行プランの共有で同じ。
        /// 前は DM とグループが「通報」と吹き出しの印で、ほかの「通報する」と旗に割れていた
        static var report: String { L("通報する", "Report") }
        static let reportSymbol = "flag"
        /// 「共有」（2026-11-30 判断・観光スポットと撮影地、写真の束の頁だけ「シェア」だった）
        static var share: String { L("共有", "Share") }
        /// 撮影地の頁へのリンク（写真の詳細の撮影地の行、地図の札。2026-11-30 判断で地図の札もこの呼び名に）
        static var placeDetails: String { L("撮影地の詳細", "Place details") }
        /// 一覧の右の「すべて見る」（2026-11-30 判断・「いまの季節の写真」だけ「すべて」だった）
        static var seeAll: String { L("すべて見る", "See all") }
        static var unreachable: String {
            L("通信できませんでした。電波の良いところでもう一度お試しください",
              "Couldn't connect. Please try again with a better signal.")
        }
        static var loadFailed: String { L("読み込めませんでした", "Couldn't load") }
        /// 通信で失敗したときの、次にすることの一文（「もう一度」のボタンと合わせる・2026-11-30 判断）
        static var checkConnection: String {
            L("通信を確かめて、もう一度お試しください。", "Check your connection and try again.")
        }
        /// 見出しを持たない帯（マイページの古い形 `ErrorBanner.Look.classic`）に出す一続きの文
        static var loadFailedCheckConnection: String {
            L("読み込めませんでした。", "Couldn't load. ") + checkConnection
        }
        static var signInRequired: String { L("ログインが必要です", "Please sign in") }
        static var deletedUser: String { L("退会したユーザー", "Deleted user") }

        /// 名前を入れていない人の呼び方。
        ///
        /// 🔴 **利用者 ID を名前として出さない。** ここは長いあいだ
        /// `String(userId.prefix(8))` で、実機の絵（run 51）に
        /// **`d7e4da78`** と人の名前の場所に出ていた。内部の値が漏れて
        /// いるうえ、壊れているようにも見える。
        ///
        /// Web 版も ID は出さない（`app/users/search/page.tsx` などが
        /// 「ユーザー」）。同じ言葉に揃える。
        static var unnamedUser: String { L("ユーザー", "User") }
    }
}

extension Labels {
    /// 英語の月名。年表の見出しで使う（Web 側 `lib/utils/photoDate.ts` と同じ並び）。
    static func monthName(_ month: Int) -> String {
        let names = ["January", "February", "March", "April", "May", "June",
                     "July", "August", "September", "October", "November", "December"]
        guard (1...12).contains(month) else { return "" }
        return names[month - 1]
    }
}
