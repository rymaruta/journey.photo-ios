import XCTest
@testable import JourneyPhoto

/// **部品の多い画面の、型の入れ子の深さ**（2026-12-25・TestFlight 1.6.8 の実機で写真の詳細が落ちた件・札 #1068）。
///
/// 落ちた記録は `EXC_BAD_ACCESS (SIGSEGV)` でスタックの使い切り。撮影地の行（`PhotoDetailView.placeRow`）の
/// `__swift_instantiateConcreteTypeFromMangledNameV2` から上の 84 段が、型の名前の解読だった
/// （起動の画面・ストーリーの画面と同じ形。`RootViewTypeStackTests`・`StoryViewTypeDepthTests`）。
/// 1.6.8 で撮影地の行を写真の裾から題の下へ移し、行の部品と階層が1段ずつ深くなっていた。
/// 直す前の `body` の深さは、写真の詳細 106・マイページ 102・ストーリーを作る画面 100。
///
/// 直しは、画面を段に分けて頭を型の境目（`viewTypeBoundary`）で切ったこと。ここでは段と部品ごとの型の深さを測る。
/// 型の名前は本物の SwiftUI でないと意味が無いので、上限は Mac の模擬機だけで見る
@MainActor
final class ScreenTypeStackTests: XCTestCase {

    private var screens: [(name: String, segments: [(name: String, type: Any.Type)])] {
        [("PhotoDetailView", PhotoDetailView.typeSegments()),
         ("MyPageView", MyPageView.typeSegments()),
         ("StoryComposerView", StoryComposerView.typeSegments())]
        + moreScreens
    }

    /// 2つめの回で切った画面（観光スポットの頁と、`ScrollViewReader` を使う画面。1.6.11 の実機の落ちた記録の続き）。
    /// 直す前の `body` の深さ: 旅行プランの詳細 118、探す 104、投稿 90、ホーム 89、グループの会話 88、ログイン 70、
    /// 旅のいま 66、人のページ 63（Mac）、観光スポットの頁 62（Mac）、AI に聞く画面 60、場所の一覧 52、DM の会話 48（Mac）。
    /// ホームは、直に並ぶ部品（上の札、ストーリーの列、発見フィードなど）の `body` も深かったので、`GalleryView` に一緒に並べる（札 #1074）。
    /// Mac と書いていない数は Linux で本物と同じ形の型を組んで数えたもの（Mac の数との差は 3 以内）
    private var moreScreens: [(name: String, segments: [(name: String, type: Any.Type)])] {
        [("OfficialSpotView", OfficialSpotView.typeSegments()),
         ("AskScreen", AskScreen.typeSegments()),
         ("AskThreadView", AskThreadView.typeSegments()),
         ("DMConversationView", DMConversationView.typeSegments()),
         ("GroupConversationView", GroupConversationView.typeSegments()),
         ("TripPlanDetailView", TripPlanDetailView.typeSegments()),
         ("TripNowView", TripNowView.typeSegments()),
         ("SearchView", SearchView.typeSegments()),
         ("PlaceSpotListView", PlaceSpotListView.typeSegments()),
         ("UploadView", UploadView.typeSegments()),
         ("GalleryView", GalleryView.typeSegments()),
         ("SignInView", SignInView.typeSegments()),
         ("UserProfileView", UserProfileView.typeSegments())]
        + restScreens
    }

    /// 3つめの回で切った画面（残りの深い所。`ScrollViewReader` は使わないが、入れ子は同じくらい深かった）。
    /// 直す前の深さ（Linux の見積もり）: 地図 87、作例を重ねて撮る画面 78、旅行プランの一覧 67、経路 64、トランク 62、
    /// トランクの中 60、日を選んで足す・人のトランク・地図の行きたい場所 59、行きたい場所の地図・プロフィールの編集 58、
    /// すれちがいの札・メッセージのリクエスト 57、共有カード 56、カプセルの機械 55、今日の一問・受信箱・アルバム 54、
    /// 写真の編集・親しい友達 50、グループの詳細 48、下書き 47
    private var restScreens: [(name: String, segments: [(name: String, type: Any.Type)])] {
        [("PhotoMapView", PhotoMapView.typeSegments()),
         ("MapWishlistSheet", MapWishlistSheet.typeSegments()),
         ("ComposeGuideView", ComposeGuideView.typeSegments()),
         ("TripPlansView", TripPlansView.typeSegments()),
         ("TripAIEntrySection", TripAIEntrySection.typeSegments()),
         ("TripAddSheet", TripAddSheet.typeSegments()),
         ("SpotRouteView", SpotRouteView.typeSegments()),
         ("TrunkView", TrunkView.typeSegments()),
         ("TrunkOpenView", TrunkOpenView.typeSegments()),
         ("TheirTrunkView", TheirTrunkView.typeSegments()),
         ("TrunkGachaView", TrunkGachaView.typeSegments()),
         ("TrunkGachaOpenView", TrunkGachaOpenView.typeSegments()),
         ("TrunkGachaOddsView", TrunkGachaOddsView.typeSegments()),
         ("SavedScreen", SavedScreen.typeSegments()),
         ("SavedSpotsMapView", SavedSpotsMapView.typeSegments()),
         ("ProfileEditView", ProfileEditView.typeSegments()),
         ("EditPhotoView", EditPhotoView.typeSegments()),
         ("PhotoArrangeView", PhotoArrangeView.typeSegments()),
         ("PassViewerView", PassViewerView.typeSegments()),
         ("DMInboxView", DMInboxView.typeSegments()),
         ("DMRequestsView", DMRequestsView.typeSegments()),
         ("GroupDetailView", GroupDetailView.typeSegments()),
         ("SignatureShareCardSheet", SignatureShareCardSheet.typeSegments()),
         ("AlbumsView", AlbumsView.typeSegments()),
         ("OwnAlbumView", OwnAlbumView.typeSegments()),
         ("AlbumPhotosContent", AlbumPhotosContent.typeSegments()),
         ("DailyQuizView", DailyQuizView.typeSegments()),
         ("DraftsView", DraftsView.typeSegments()),
         ("CloseFriendsView", CloseFriendsView.typeSegments()),
         ("StoryAudienceSheet", StoryAudienceSheet.typeSegments()),
         ("TripDraftReviewView", TripDraftReviewView.typeSegments()),
         ("TripPostedView", TripPostedView.typeSegments()),
         ("PhotoEditView", PhotoEditView.typeSegments())]
    }

    /// 関数の型の名前か。`<` の前（いちばん外の型）に引数の括弧がある（`@MainActor (Bool) -> …`）
    private static func isFunctionTypeName(_ name: String) -> Bool {
        name.prefix { $0 != "<" }.contains("(")
    }

    /// 段と部品を全部並べている（名前が重ならない）
    func testSegmentsAreListed() async {
        for screen in screens.prefix(3) { XCTAssertGreaterThan(screen.segments.count, 20, screen.name) }
        for screen in screens {
            let names = screen.segments.map(\.name)
            XCTAssertEqual(Set(names).count, names.count, screen.name)
            XCTAssertGreaterThan(names.count, 4, screen.name)
            // 引数のある部品は、呼んだあとの画面の型を並べる（関数の型を並べると深さが測れていない）
            for segment in screen.segments {
                XCTAssertFalse(Self.isFunctionTypeName(String(describing: segment.type)),
                               "\(screen.name).\(segment.name): 関数の型 \(segment.type)")
            }
        }
    }

    /// **境目で切った部品は、全部 `typeSegments` に並べる。** 並べ忘れると、その部品の深さはどこでも測られない
    /// （外の型の名前からは `AnyView` の1語に見える）。ソースで `.viewTypeBoundary()` を付けて呼んでいる部品の名前と、
    /// 並びの名前を突き合わせる
    func testBoundedPartsAreAllListed() async throws {
        let paths = ["PhotoDetailView": "PhotoDetail/PhotoDetailView", "MyPageView": "Profile/MyPageView",
                     "StoryComposerView": "Stories/StoryComposerView", "OfficialSpotView": "Spots/OfficialSpotView",
                     "AskScreen": "Search/AskScreen", "AskThreadView": "Search/AskThreadView",
                     "DMConversationView": "Messages/DMConversationView", "GroupConversationView": "Messages/GroupConversationView",
                     "TripPlanDetailView": "Trips/TripPlanDetailView", "TripNowView": "Trips/TripNowView",
                     "PlaceSpotListView": "Search/PlaceSpotListView", "UploadView": "Upload/UploadView",
                     "GalleryView": "Gallery/GalleryView", "SignInView": "Auth/SignInView",
                     "UserProfileView": "Profile/UserProfileView",
                     "PhotoMapView": "Map/PhotoMapView", "MapWishlistSheet": "Map/MapWishlistSheet",
                     "ComposeGuideView": "Spots/ComposeGuideView", "TripPlansView": "Trips/TripPlansView",
                     "TripAIEntrySection": "Trips/AI/TripAIEntrySection",
                     "TripAddSheet": "Trips/TripAddSheet", "SpotRouteView": "Common/SpotRouteView",
                     "TrunkView": "Trunk/TrunkView", "TrunkOpenView": "Trunk/TrunkOpenView",
                     "TheirTrunkView": "Trunk/TheirTrunkView", "TrunkGachaView": "Trunk/TrunkGachaView",
                     "TrunkGachaOpenView": "Trunk/TrunkGachaOpenView", "TrunkGachaOddsView": "Trunk/TrunkGachaOddsView",
                     "SavedScreen": "Profile/SavedScreen", "SavedSpotsMapView": "Profile/SavedSpotsMapView", "ProfileEditView": "Profile/ProfileEditView",
                     "EditPhotoView": "Profile/EditPhotoView", "PhotoArrangeView": "Profile/PhotoArrangeView", "PassViewerView": "Pass/PassViewerView",
                     "DMInboxView": "Messages/DMInboxView", "DMRequestsView": "Messages/DMRequestsView",
                     "GroupDetailView": "Messages/GroupDetailView",
                     "SignatureShareCardSheet": "Common/SignatureShareCardSheet",
                     "AlbumsView": "Albums/AlbumsView", "OwnAlbumView": "Albums/OwnAlbumView",
                     "AlbumPhotosContent": "Albums/AlbumPhotosContent", "DailyQuizView": "Gallery/DailyQuizView",
                     "DraftsView": "Drafts/DraftsView", "CloseFriendsView": "Social/CloseFriendsView",
                     "StoryAudienceSheet": "Stories/StoryAudienceSheet", "PhotoEditView": "Upload/PhotoEditView",
                     "TripDraftReviewView": "Trips/TripDraftReviewView", "TripPostedView": "Trips/TripPostedView"]
        // ホームに直に並ぶ部品、読み込み中の骨組み、確認コードの欄（札 #1074）、写真の編集の部品。並びの名前は「型.部品」
        let homeParts = ["Gallery/DiscoverFeedView": ["HomeSideSwitch", "DiscoverFeedView"], "Gallery/HomeMosaic": ["HomeFeedTile", "HomeTileLikeButton"],
                         "Gallery/HomeNearbyWishCard": ["HomeNearbyWishCard"], "Gallery/HomePlanEntryCard": ["HomePlanEntryCard"],
                         "Gallery/HomeSignUpBenefitsView": ["HomeSignUpBenefitsView"], "Gallery/HomeSpotShelfView": ["HomeSpotShelfView"],
                         "Gallery/HomeSuggestedPeopleView": ["HomeSuggestedPeopleView"], "Gallery/HomeTodayStoryButton": ["HomeTodayStoryButton"],
                         "Gallery/HomeTopCardView": ["HomeTopCardView"], "Gallery/HomeTripDraftCard": ["HomeTripDraftCard"],
                         "Gallery/TopCardFace": ["TopCardFace"], "Gallery/TopCardSideRow": ["TopCardSideRow"], "Gallery/WeeklyThemeCard": ["WeeklyThemeCard"],
                         "Stories/StoriesRow": ["StoriesRow"], "Common/ErrorBanner": ["JPLoadingState", "JPStateBand"], "Common/PhotoGrid": ["PhotoTile"], "Common/PhotoRow": ["PhotoEvenGrid"],
                         "Common/RemoteImage": ["RemoteImage"], "Common/DownsampledRemoteImage": ["ImageRetryButton"],
                         "Auth/VerificationCodeField": ["VerificationCodeField"],
                         // 写真の編集（2026-12-29 に部品をファイルごとに分けた）
                         "Upload/PhotoEditPhotoArea": ["PhotoArea"], "Upload/PhotoCropOverlay": ["CropOverlay"],
                         "Upload/PhotoEditMiddleRow": ["MiddleRow", "ModeSwitch"], "Upload/PhotoEditFilmPanel": ["FilmPanel", "FilmTile"],
                         "Upload/PhotoEditPanels": ["ToolPanel", "MixerBoard", "SimpleLightPanel", "CropPanel"],
                         "Upload/PhotoCurveEditor": ["CurveEditor"], "Upload/PhotoGradingBoard": ["GradingBoard", "ColorWheel"],
                         "Upload/PhotoEditSliderRow": ["SliderRow"], "Upload/PhotoEditMorePanel": ["MorePanel"]]
        let partNames = (GalleryView.typeSegments() + SignInView.typeSegments() + PhotoEditView.typeSegments()).map { $0.name.split(separator: ".").map(String.init) }
        var targets = homeParts.map { path, types in
            (name: path, path: path, listed: Set(partNames.filter { $0.count == 2 && types.contains($0[0]) }.map { $0[1] }))
        }
        for screen in screens {
            // 「探す」は拡張のファイルに分かれているので、全部つないで読む（下）
            let path = screen.name == "SearchView" ? "" : try XCTUnwrap(paths[screen.name], "\(screen.name) のソースの場所を足す")
            targets.append((name: screen.name, path: path, listed: Set(screen.segments.map { String($0.name.prefix { $0 != "(" }) })))
        }
        for target in targets {
            let source = target.path.isEmpty ? AppSources.droppingCommentLines(try AppSources.searchViewSources())
                                             : try AppSources.code("Sources/JourneyPhoto/Features/\(target.path).swift")
            let bounded = Self.boundedParts(in: source)
            // 部品の途中だけで切っている画面（場所の一覧）は 0 のことがあるので、読み取りの確かめは部品の多い画面で行う
            if target.name == "OfficialSpotView" { XCTAssertGreaterThan(bounded.count, 15, "切った部品を読み取れていない") }
            XCTAssertEqual(bounded.subtracting(target.listed).sorted(), [], "\(target.name): 切ったのに typeSegments に無い")
        }
    }

    /// 突き合わせの読み取り: 値、関数（後ろの閉包も）、改行をはさんだ書き方を拾い、切っていない部品は拾わない
    func testBoundedPartsReading() async {
        let source = """
            var a: some View { b.viewTypeBoundary() }
            private var b: some View { Text("") }
            private func c(_ s: String) -> some View { Text(s) }
            func d<T: View>(_ s: String,
                            @ViewBuilder _ t: () -> T) -> some View { t() }
            var e: some View { VStack { c("(") ; c("x")
                .viewTypeBoundary()
                d("y") { Text("}") }
                    .viewTypeBoundary()
                g } }
            var g: some View { Text("") }
        """
        XCTAssertEqual(Self.boundedParts(in: source), ["b", "c", "d"])
    }

    /// `some View` を返す部品のうち、呼んだ所で `.viewTypeBoundary()` を付けているもの
    static func boundedParts(in source: String) -> Set<String> {
        let text = Array(source)
        /// `i` の開きの括弧に対する閉じの次。文字列の中は数えない（埋め込みの `\\(…)` は中で釣り合うので、そのまま読み飛ばす）
        func skip(_ start: Int) -> Int {
            let open = text[start], close: Character = open == "(" ? ")" : "}"
            var depth = 0, i = start, quoted = false
            while i < text.count {
                let ch = text[i]
                if ch == "\\" { i += 2; continue }
                if ch == "\"" { quoted.toggle() }
                if !quoted {
                    if ch == open { depth += 1 }
                    if ch == close { depth -= 1; if depth == 0 { return i + 1 } }
                }
                i += 1
            }
            return i
        }
        func isWord(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" }
        var words: [(word: String, start: Int, end: Int)] = []
        var i = 0
        while i < text.count {
            guard isWord(text[i]) else { i += 1; continue }
            let start = i
            while i < text.count, isWord(text[i]) { i += 1 }
            words.append((String(text[start..<i]), start, i))
        }
        // 宣言: `var 名前: some View`・`func 名前(…) -> some View`
        var parts: Set<String> = []
        for (n, word) in words.enumerated() where n + 1 < words.count {
            let next = words[n + 1]
            if word.word == "var", String(text[next.end..<min(next.end + 11, text.count)]) == ": some View" {
                parts.insert(next.word)
            } else if word.word == "func", let open = text[next.end...].firstIndex(of: "(") {
                let end = skip(open)
                if String(text[end..<min(end + 13, text.count)]) == " -> some View" { parts.insert(next.word) }
            }
        }
        let mark = Array(".viewTypeBoundary()")
        var bounded: Set<String> = []
        for (n, word) in words.enumerated() where parts.contains(word.word) && !bounded.contains(word.word) {
            if n > 0, ["func", "var"].contains(words[n - 1].word) { continue }
            var end = word.end
            if end < text.count, text[end] == "(" { end = skip(end) }
            func blank(_ from: Int) -> Int {
                var j = from
                while j < text.count, text[j].isWhitespace { j += 1 }
                return j
            }
            while blank(end) < text.count, text[blank(end)] == "{" { end = skip(blank(end)) }
            let at = blank(end)
            if at + mark.count <= text.count, Array(text[at..<at + mark.count]) == mark { bounded.insert(word.word) }
        }
        return bounded
    }

    /// いちばん深い所までの型の名前を、外から順に並べる（上限を超えたとき、どこを切ればよいかを読むため）
    static func deepestPath(of name: String) -> String {
        var path: [String] = []
        var deepest: [String] = []
        var word = ""
        var previous: Character = " "
        for ch in name {
            if ch == "<" || ch == "(" {
                path.append(word.isEmpty ? String(ch) : word)
                word = ""
                if path.count > deepest.count { deepest = path }
            } else if (ch == ">" && previous != "-") || ch == ")" {
                if !path.isEmpty { path.removeLast() }
                word = ""
            } else if ch == "," || ch == " " {
                word = ""
            } else {
                word.append(ch)
            }
            previous = ch
        }
        return deepest.joined(separator: " > ")
    }

    func testDeepestPathNamesTheDeepPart() async {
        let name = "A.Mod<A.Stack<(A.Text, A.Button<A.Label<A.Text>>)>, A.Pad<A.Font>>"
        let path = Self.deepestPath(of: name)
        XCTAssertEqual(path, "A.Mod > A.Stack > ( > A.Button > A.Label")
        XCTAssertEqual(path.components(separatedBy: " > ").count, ViewTypeDepth.depth(of: name))
    }

    #if os(iOS)
    /// **どの段も上限以下**（起動の画面と同じ 24）。超えたら、その段の中に境目（`viewTypeBoundary`）を足す。
    /// 1か所を測るのに約 0.1 秒かかり、全画面を1つのテストで測ると 38 画面で 84 秒＝1つのテストの上限（60 秒）を超える
    /// （2026-12-25・#1078）。画面を順番に振り分けて測る。振り分けは余りで決まるので、画面を足しても漏れない
    private static let shares = 7

    private func measureShare(_ share: Int) {
        for (index, screen) in screens.enumerated() where index % Self.shares == share {
            for segment in screen.segments {
                let name = String(reflecting: segment.type)
                let depth = ViewTypeDepth.depth(of: name)
                print("measured screenTypeStack view=\(screen.name) part=\(segment.name) depth=\(depth) "
                      + "bytes=\(TypeStackProbe.decodeBytes(segment.type)) length=\(name.count)")
                XCTAssertLessThanOrEqual(depth, RootViewTypeStackTests.depthLimit,
                                         "\(screen.name).\(segment.name): \(Self.deepestPath(of: name))")
            }
        }
    }

    func testScreenSegmentsStayShallow1() async { measureShare(0) }
    func testScreenSegmentsStayShallow2() async { measureShare(1) }
    func testScreenSegmentsStayShallow3() async { measureShare(2) }
    func testScreenSegmentsStayShallow4() async { measureShare(3) }
    func testScreenSegmentsStayShallow5() async { measureShare(4) }
    func testScreenSegmentsStayShallow6() async { measureShare(5) }
    func testScreenSegmentsStayShallow7() async { measureShare(6) }
    #endif
}
