import SwiftUI

/// **ホームの「フォロー中」が空のときの「おすすめの人」**。並べる人は `SuggestedPeople.pick` が決める。
/// 押したらすぐフォローする（確かめは出さない）。1人でもフォローしたら、下に主ボタン「フォロー中の写真を見る」
struct HomeSuggestedPeopleView: View {
    let people: [SuggestedPeople.Person]
    /// 「フォロー中の写真を見る」。この場でフォローした人を渡す（呼ぶ側がフォロー中の一覧を読み直す）
    let onSeeFeed: (Set<String>) -> Void

    @EnvironmentObject private var environment: AppEnvironment
    /// この場でフォローした人（押し直しで外せる）
    @State private var followedHere: Set<String> = []
    /// 送っている最中の人（連打で2回送らない）
    @State private var busy: Set<String> = []
    /// フォローできなかった人と、その文（押したボタンの行のすぐ下に出す）
    @State private var failures: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.m) {
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                Text(SuggestedPeople.title)
                    .font(JPFont.stateTitle)
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                Text(SuggestedPeople.message)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(eyebrow: SuggestedPeople.eyebrow)
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
                .accessibilityAddTraits(.isHeader)
            ForEach(people) { person in
                personBlock(person).viewTypeBoundary()
            }
            if SuggestedPeople.showsSeeFeed(followedHere: followedHere) {
                Button { onSeeFeed(followedHere) } label: {
                    Text(SuggestedPeople.seeFeed)
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
                .webPrimaryButton()
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.suggested.seeFeed")
                .viewTypeBoundary()
                .padding(.top, JPSpace.xxs)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.suggested")
    }

    private func personBlock(_ person: SuggestedPeople.Person) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.s) {
                NavigationLink {
                    UserProfileView(userId: person.userId)
                } label: {
                    HStack(spacing: JPSpace.s) {
                        DMAvatar(userId: person.userId, name: person.name, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.name)
                                .font(JPFont.bodyEmphasis)
                                .foregroundStyle(WebTheme.text)
                                .lineLimit(1)
                            // 数と撮影地は中黒で区切らず、字の太さ・色と 8pt の間で分ける
                            HStack(spacing: 8) {
                                Text(SuggestedPeople.countLine(person))
                                    .font(JPFont.caption.weight(.semibold))
                                    .foregroundStyle(WebTheme.text2)
                                if let recent = SuggestedPeople.recentLine(person) {
                                    Text(recent)
                                        .font(JPFont.caption)
                                        .foregroundStyle(WebTheme.text3)
                                }
                            }
                            .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .viewTypeBoundary()
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(SuggestedPeople.spoken(person))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("home.suggested.person")
                followButton(person)
            }
            .viewTypeBoundary()
            .followFailure(failures[person.userId], identifier: "home.suggested.followError")
            photoRow(person)
        }
    }

    private func followButton(_ person: SuggestedPeople.Person) -> some View {
        let on = followedHere.contains(person.userId)
        return Button {
            Task { await toggle(person) }
        } label: {
            FollowPill(title: on ? SuggestedPeople.following : SuggestedPeople.follow, isFollowing: on)
                .frame(minWidth: 96)
        }
        .buttonStyle(.plain)
        .disabled(busy.contains(person.userId))
        .accessibilityLabel(on ? L("\(person.name)さんをフォロー中", "Following \(person.name)")
                               : L("\(person.name)さんをフォロー", "Follow \(person.name)"))
        .accessibilityIdentifier("home.suggested.follow")
    }

    /// 写真3枚（高さ 96・すき間 4）。押すとその写真の詳細（3枚を送れる）
    private func photoRow(_ person: SuggestedPeople.Person) -> some View {
        HStack(spacing: 4) {
            ForEach(person.photos) { photo in
                NavigationLink {
                    PhotoDetailView(photo: photo, context: person.photos)
                } label: {
                    WebTheme.card
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .frame(height: 96)
                .overlay(RemoteImage(url: photo.gridImageURL).allowsHitTesting(false))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityLabel(photo.title?.resolved() ?? L("写真", "Photo"))
            }
            // 3枚に満たない人も、1枚の幅を揃える
            ForEach(0..<max(0, SuggestedPeople.photosPerPerson - person.photos.count), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity).frame(height: 96)
            }
        }
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeSuggestedPeopleView
        typealias D = ViewTypeDepth
        return [
            ("HomeSuggestedPeopleView.body", V.Body.self),
            ("HomeSuggestedPeopleView.personBlock", D.type { (v: V, p: SuggestedPeople.Person) in v.personBlock(p) }),
            ("HomeSuggestedPeopleView.followButton", D.type { (v: V, p: SuggestedPeople.Person) in v.followButton(p) }),
            ("HomeSuggestedPeopleView.photoRow", D.type { (v: V, p: SuggestedPeople.Person) in v.photoRow(p) }),
        ]
    }

    /// フォローする・外す。失敗したら元のままにして、その人の行の下で知らせる（黙らない）
    private func toggle(_ person: SuggestedPeople.Person) async {
        let id = person.userId
        guard !busy.contains(id) else { return }
        busy.insert(id)
        defer { busy.remove(id) }
        failures[id] = nil
        let wants = !followedHere.contains(id)
        do {
            let result = wants
                ? try await environment.social.follow(userId: id)
                : try await environment.social.unfollow(userId: id)
            if result.following { followedHere.insert(id) } else { followedHere.remove(id) }
        } catch {
            failures[id] = FollowFailure.message(error, wanted: wants)
        }
    }
}
